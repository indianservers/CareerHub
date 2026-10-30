"""Institution entry choices and reviewed, versioned bulk master edits."""
import hashlib
import json
from datetime import timedelta
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import Field, model_validator
from sqlalchemy import select
from ..core import db
from ..models import Institution, Student, Audit, now
from ..security import require
from ..grids.models import GridToken
from .schemas import Strict
from .directory import Selection, resolve
from . import service as svc
from .entry_catalog import entry_catalog, DEFAULTS

router = APIRouter(prefix='/api/v1/data-entry', tags=['Student data entry'])

class ChoiceList(Strict):
    expected_version: int = Field(ge=0)
    key: str
    country: str | None = Field(default=None,max_length=100)
    values: list[str] = Field(min_length=1,max_length=300)

    @model_validator(mode='after')
    def clean(self):
        if self.key not in {*DEFAULTS,'state'}:raise ValueError('Unsupported choice list')
        self.values=[value.strip() for value in self.values]
        maximum={'medium':80,'blood_group':8,'nationality':80,'mother_tongue':80,'language':80,'occupation':120,'admission_category':80,'programme':120,'degree_name':120,'board_or_university':180}.get(self.key,100)
        if any(not value or len(value)>maximum or '\n' in value or '\r' in value for value in self.values):raise ValueError(f'Values must be nonempty and at most {maximum} characters')
        if len({value.casefold() for value in self.values})!=len(self.values):raise ValueError('Remove duplicate values')
        if self.key=='blood_group' and set(self.values)-{'A+','A-','B+','B-','AB+','AB-','O+','O-'}:raise ValueError('Choose valid ABO/Rh blood groups')
        if (self.key=='state')!=bool(self.country):raise ValueError('Choose a country only for state lists')
        return self

@router.put('/choices')
async def save_choices(data:ChoiceList,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    row=await session.scalar(select(Institution).where(Institution.id==actor.institution_id).with_for_update())
    config=dict(row.config or {})
    current=entry_catalog(config)
    if current['record_version']!=data.expected_version:raise HTTPException(409,'Master data changed. Reload Settings before saving.')
    if data.key=='state':
        if data.country not in current['lists']['country']:raise HTTPException(422,'Add this country to the country list first')
        states=dict(config.get('student_country_states',{}));states[data.country]=data.values;config['student_country_states']=states
    else:
        lists=dict(config.get('student_entry_lists',{}));lists[data.key]=data.values;config['student_entry_lists']=lists
    config['entry_lists_version']=data.expected_version+1
    row.config=config
    session.add(Audit(institution_id=actor.institution_id,actor_id=actor.id,action='settings.student_choices',entity='institutions',entity_id=row.id,correlation_id=request.state.correlation_id,summary={'list':data.key,'country':data.country,'count':len(data.values)}))
    await session.commit()
    return entry_catalog(config)

class Branches(Strict):
    expected_version: int = Field(ge=0)
    branches: list[str] = Field(max_length=200)

    @model_validator(mode='after')
    def clean(self):
        self.branches = [x.strip().upper() for x in self.branches]
        if any(not x or len(x)>120 for x in self.branches) or len(set(self.branches))!=len(self.branches):
            raise ValueError('Branch names must be unique, nonempty and at most 120 characters')
        return self

@router.put('/branches')
async def branches(data: Branches, request: Request, actor=Depends(require('admin.write')), session=Depends(db)):
    row=await session.scalar(select(Institution).where(Institution.id==actor.institution_id).with_for_update())
    config=dict(row.config or {})
    if config.get('branches_version',0)!=data.expected_version:
        raise HTTPException(409,'Branch settings changed. Reload Settings before saving.')
    config.update(student_branches=data.branches,branches_version=data.expected_version+1)
    row.config=config
    session.add(Audit(institution_id=actor.institution_id,actor_id=actor.id,action='settings.branches',entity='institutions',entity_id=row.id,correlation_id=request.state.correlation_id,summary={'branches':data.branches}))
    await session.commit()
    return {'branches':data.branches,'record_version':data.expected_version+1}

BULK_FIELDS={'department_id','course_id','academic_batch_id','branch','current_year','current_semester','admission_year','expected_graduation_year','accommodation_type','nationality','mother_tongue','academic_regulation'}

class BulkInput(Strict):
    selection: Selection
    values: dict = Field(min_length=1,max_length=12)
    only_empty: bool = True

async def proposal(session,actor,row,values,only_empty):
    before=svc.schema_values('master',row)
    changes={k:v for k,v in values.items() if before.get(k)!=v and (not only_empty or before.get(k) in (None,''))}
    if changes:
        await svc.check_edit(session,actor,'master',changes)
        parsed=svc.validate('master',changes,True,before)
        await svc.check_links(session,parsed,actor,row.id)
        await svc.validate_academic_links(session,'master',{**before,**parsed},actor,row.id)
    return changes,{k:before.get(k) for k in changes}

@router.post('/bulk/preview')
async def preview(data:BulkInput,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    if set(data.values)-BULK_FIELDS or any(v is None or v=='' for v in data.values.values()):
        raise HTTPException(422,'Choose supported fields and enter values; bulk clearing is not supported')
    ids=await resolve(session,actor,data.selection,500)
    rows=(await session.scalars(select(Student).where(Student.id.in_(ids),Student.institution_id==actor.institution_id).order_by(Student.id))).all()
    edits=[]
    for row in rows:
        changes,before=await proposal(session,actor,row,data.values,data.only_empty)
        if changes:edits.append({'id':row.id,'name':row.full_name,'expected_version':row.record_version or 1,'before':before,'values':changes})
    payload={'edits':edits,'selected':len(ids),'skipped':len(ids)-len(edits)}
    token=GridToken(institution_id=actor.institution_id,user_id=actor.id,module='student-entry',kind='bulk',payload=payload,fingerprint=hashlib.sha256(json.dumps(payload,default=str).encode()).hexdigest(),expires_at=now()+timedelta(minutes=15),used=False)
    session.add(token);await session.commit()
    return {**payload,'token':token.id,'expires_at':token.expires_at}

@router.post('/bulk/{id}/confirm')
async def confirm(id:UUID,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    token=await session.scalar(select(GridToken).where(GridToken.id==str(id),GridToken.institution_id==actor.institution_id,GridToken.user_id==actor.id,GridToken.module=='student-entry',GridToken.kind=='bulk',GridToken.expires_at>now()).with_for_update())
    if not token:raise HTTPException(404,'Preview expired or unavailable. Preview the edits again.')
    if token.used:return {'updated':len(token.payload['edits']),'replayed':True}
    # Validate every member before mutating; one stale row rejects the entire transaction.
    rows=[]
    for edit in token.payload['edits']:
        row=await svc.student(session,edit['id'],actor,lock=True)
        if row.archived_at or (row.record_version or 1)!=edit['expected_version']:raise HTTPException(409,'A selected student changed. Preview the edits again.')
        await proposal(session,actor,row,edit['values'],False)
        rows.append((row,edit))
    for row,edit in rows:
        await svc.master_patch(session,actor,row,edit['values'],edit['expected_version'],request)
    token.used=True
    await session.commit()
    return {'updated':len(rows),'replayed':False}
