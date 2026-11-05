from ..storage.service import generated as storage_generated
from typing import Literal
"""Reviewed, tenant-owned structured catalogs for assisted student entry."""
import csv
import io
import json
import hashlib
from datetime import timedelta
from uuid import UUID, uuid4
from decimal import Decimal, InvalidOperation
from fastapi import APIRouter, Depends, HTTPException, Request, UploadFile, File
from fastapi.responses import Response
from pydantic import Field
from sqlalchemy import select, func, or_, and_
from ..core import db
from ..models import Institution, Audit, now, Course
from ..security import require
from ..grids.models import GridToken
from .models import SkillCatalog
from .schemas import Strict, REGISTRY
from . import service as svc

router=APIRouter(prefix='/api/v1/master-hub',tags=['Structured entry catalogs'])
# The metadata also drives Settings editors and import templates.
SPECS={
 'skills':{'name':'text','category':'text','aliases':'list','branches':'list'},
 'certifications':{'name':'text','issuer':'text','aliases':'list'},
 'institutions':{'name':'text','university':'text','programme':'text','branches':'list'},
 'universities':{'name':'text'},
 'subjects':{'name':'text','code':'text','course_id':'course','branch':'text','regulation':'text','semester':'semester','credits':'positive','maximum_internal_marks':'number','maximum_external_marks':'number'},
 'locations':{'name':'text','country':'text','state':'text','district':'text'},
 'hostels':{'name':'text','block':'text','room':'text'},
 'transport':{'name':'text','boarding_point':'text'},
 'roles':{'name':'text','industry':'text'},
 'training':{'name':'text','provider':'text'},
}
LABELS={'skills':'Skills & aliases','certifications':'Certifications & issuers','institutions':'Colleges & programmes','universities':'Universities','subjects':'Curriculum subjects','locations':'Districts & cities','hostels':'Hostels / blocks / rooms','transport':'Routes & boarding points','roles':'Placement roles & industries','training':'Training courses & providers'}
STARTERS=[{'name':n,'category':c,'aliases':a,'branches':[]} for n,c,a in [
 ('Python','Programming',[]),('Java','Programming',[]),('JavaScript','Programming',['JS']),('C','Programming',[]),('C++','Programming',['CPP']),('SQL','Databases',[]),('React','Web development',['ReactJS','React.js']),('HTML','Web development',[]),('CSS','Web development',[]),('Git','Development tools',[]),('Microsoft Excel','Office tools',['MS Excel','Excel']),('AutoCAD','Design',[]),('SolidWorks','Design',[]),('Communication','Professional skills',[]),('Problem solving','Professional skills',[])]]

def skill_match(model,record):
    names=[str(name).casefold() for name in [record['name'],*record.get('aliases',[])]]
    return or_(model.skill_catalog_id==record['id'],and_(model.skill_catalog_id.is_(None),func.lower(model.name).in_(names)))

async def catalogs(session,actor,config=None):
    if config is None:config=(await session.get(Institution,actor.institution_id)).config or {}
    result={kind:[dict(r) for r in config.get('entry_catalogs',{}).get(kind,[])] for kind in SPECS}
    # Existing skill references remain authoritative and are visible in the new hub.
    known={r['id'] for r in result['skills']}
    for row in (await session.scalars(select(SkillCatalog).where(SkillCatalog.institution_id==actor.institution_id))).all():
        if row.id not in known:result['skills'].append({'id':row.id,'name':row.name,'category':row.category,'aliases':[],'branches':[],'active':True})
    return {'records':result,'specs':SPECS,'labels':LABELS,'record_version':config.get('entry_catalogs_version',0)}

@router.get('')
async def read(actor=Depends(require('students.read')),session=Depends(db)):
    return await catalogs(session,actor)

class Edit(Strict):
    expected_version:int=Field(ge=0)
    records:list[dict]=Field(min_length=1,max_length=500)

def validate(kind,values):
    if set(values)-set(SPECS[kind])-{'id','active'}:raise HTTPException(422,'Unknown catalog fields')
    result={'id':str(UUID(str(values['id']))) if values.get('id') else str(uuid4()),'active':True}
    if 'active' in values:
        active=values['active']
        if active not in (True,False,'true','false'):raise HTTPException(422,'active must be true or false')
        result['active']=active is True or active=='true'
    for field,type in SPECS[kind].items():
        value=values.get(field)
        if type=='list':
            if isinstance(value,str):value=[v.strip() for v in value.split(';') if v.strip()]
            if value is None:value=[]
            if not isinstance(value,list) or len(value)>100 or any(not isinstance(v,str) or not v.strip() or len(v)>120 for v in value):raise HTTPException(422,f'Invalid {field}; use semicolon-separated names')
            result[field]=list(dict.fromkeys(v.strip() for v in value))
        elif type in {'number','positive','semester'}:
            try:
                number=Decimal(str(value))
                if not number.is_finite() or number<0 or number>10000 or (type=='positive' and number<=0) or (type=='semester' and (number!=int(number) or not 1<=number<=20)):raise ValueError()
                if type!='semester' and number.as_tuple().exponent < -2:raise ValueError()
                result[field]=int(number) if type=='semester' else str(number)
            except (ValueError,InvalidOperation,TypeError):raise HTTPException(422,f'Enter a valid {field}')
        elif type=='course':
            result[field]=str(value or '').strip()
            if not result[field] or len(result[field])>180:raise HTTPException(422,'Choose a course')
        else:
            maximum=50 if field=='code' else 60 if field=='block' else 40 if field=='room' else 80 if kind=='skills' and field=='category' else 120 if kind=='skills' else 100 if kind=='locations' else 180
            text=str(value or '').strip()
            if not text or len(text)>maximum:raise HTTPException(422,f'{field} is required, at most {maximum} characters')
            result[field]=text
    return result

def identity(kind,row):
    fields={'subjects':['course_id','branch','regulation','semester','code'],'institutions':['name','university','programme'],'locations':['country','state','district','name'],'hostels':['name','block','room'],'transport':['name','boarding_point']}.get(kind,['name'])
    return tuple(str(row.get(f,'')).casefold().strip() for f in fields)

async def prepare(session,actor,kind,data,existing,allow_new_ids=False):
    by_id={r['id']:r for r in existing}
    edits=[]
    for values in data:
        try:row=validate(kind,values)
        except (ValueError,TypeError):raise HTTPException(422,'Invalid catalog identifier')
        if values.get('id') and row['id'] not in by_id and not allow_new_ids:raise HTTPException(404,'Catalog record unavailable')
        if kind=='subjects':
            try:row['course_id']=str(UUID(row['course_id']))
            except ValueError:
                matches=(await session.scalars(select(Course.id).where(Course.institution_id==actor.institution_id,func.lower(Course.name)==row['course_id'].lower()).limit(2))).all()
                if len(matches)!=1:raise HTTPException(422,'course_id must match one course ID or exact course name')
                row['course_id']=matches[0]
            course=await svc.get(session,Course,row['course_id'],actor)
            if row['semester']>course.semesters:raise HTTPException(422,'Subject semester exceeds the configured course duration')
        if kind=='locations' and row['active']:
            from .entry_catalog import entry_catalog
            choices=entry_catalog((await session.get(Institution,actor.institution_id)).config)
            if row['country'] not in choices['lists']['country'] or row['state'] not in choices['states_by_country'].get(row['country'],[]):raise HTTPException(422,'Configure this country and state in Student dropdown master data before adding its cities')
        by_id[row['id']]=row;edits.append(row)
    if len(by_id)>1000:raise HTTPException(422,'Up to 1,000 entries per catalog')
    seen={}
    storage_keys=set()
    for row in by_id.values():
        if kind=='skills':
            pair=(row['name'],row['category'])
            if pair in storage_keys:raise HTTPException(409,'An existing skill already has this name and category; edit or reactivate it')
            storage_keys.add(pair)
        if not row.get('active',True):continue
        keys=[identity(kind,row)]
        if 'aliases' in SPECS[kind]:keys.extend((alias.casefold(),) for alias in row.get('aliases',[]))
        for key in set(keys):
            if key in seen:raise HTTPException(409,f'Duplicate name or alias: {key}. Edit the existing entry or use Merge.')
            seen[key]=row['id']
    return edits

async def make_preview(session,actor,kind,data,version,merge=None):
    current=await catalogs(session,actor)
    if current['record_version']!=version:raise HTTPException(409,'Catalog changed. Reload Settings.')
    edits=await prepare(session,actor,kind,data,current['records'][kind])
    payload={'kind':kind,'edits':edits,'version':version,'merge':merge}
    token=GridToken(institution_id=actor.institution_id,user_id=actor.id,module='master-hub',kind='edit',payload=payload,fingerprint=hashlib.sha256(json.dumps(payload,sort_keys=True).encode()).hexdigest(),expires_at=now()+timedelta(minutes=15),used=False)
    session.add(token);await session.commit()
    return {'token':token.id,'changes':edits,'count':len(edits),'merge':merge}

@router.post('/{kind}/preview')
async def preview(kind:str,data:Edit,actor=Depends(require('admin.write')),session=Depends(db)):
    if kind not in SPECS:raise HTTPException(404,'Unknown catalog')
    return await make_preview(session,actor,kind,data.records,data.expected_version)

class Merge(Strict):
    expected_version:int=Field(ge=0)
    source_id:UUID
    target_id:UUID

@router.post('/skills/merge')
async def merge(data:Merge,actor=Depends(require('admin.write')),session=Depends(db)):
    current=await catalogs(session,actor);rows={r['id']:r for r in current['records']['skills']}
    source=rows.get(str(data.source_id));target=rows.get(str(data.target_id))
    if not source or not target or source==target or not source.get('active',True) or not target.get('active',True):raise HTTPException(422,'Choose two different active skills')
    skill=REGISTRY['skills']
    members=(await session.scalars(select(skill).where(skill.institution_id==actor.institution_id,skill_match(skill,source),skill.archived_at.is_(None)).order_by(skill.id).limit(501))).all()
    if len(members)>500:raise HTTPException(422,'Merge affects over 500 student skills; use a controlled migration')
    if len(members)!=len({r.student_id for r in members}):raise HTTPException(409,'Some students have duplicate source skill entries. Resolve those records before merging.')
    source_students=select(skill.student_id).where(skill.institution_id==actor.institution_id,skill_match(skill,source),skill.archived_at.is_(None))
    collisions=await session.scalar(select(func.count()).select_from(skill).where(skill.institution_id==actor.institution_id,skill_match(skill,target),skill.archived_at.is_(None),skill.student_id.in_(source_students)))
    if collisions:raise HTTPException(409,f'{collisions} students already have both skills. Resolve those duplicate student entries before merging.')
    source={**source,'active':False}
    target={**target,'aliases':list(dict.fromkeys([*target.get('aliases',[]),source['name'],*source.get('aliases',[])]))}
    return await make_preview(session,actor,'skills',[source,target],data.expected_version,{'source':source['id'],'target':target['id'],'source_record':{**source,'active':True},'affected_students':len({r.student_id for r in members}),'members':[[r.id,r.record_version or 1] for r in members]})

@router.post('/skills/starters')
async def starters(data:dict,actor=Depends(require('admin.write')),session=Depends(db)):
    current=await catalogs(session,actor)
    existing={r['name'].casefold() for r in current['records']['skills']}
    rows=[r for r in STARTERS if r['name'].casefold() not in existing]
    if not rows:raise HTTPException(409,'Starter skills already exist')
    return await make_preview(session,actor,'skills',rows,data.get('expected_version',-1))

@router.post('/confirm/{id}')
async def confirm(id:UUID,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    token=await session.scalar(select(GridToken).where(GridToken.id==str(id),GridToken.institution_id==actor.institution_id,GridToken.user_id==actor.id,GridToken.module=='master-hub',GridToken.expires_at>now()).with_for_update())
    if not token:raise HTTPException(404,'Preview expired or unavailable')
    if token.used:return {'updated':len(token.payload['edits']),'replayed':True}
    institution=await session.scalar(select(Institution).where(Institution.id==actor.institution_id).with_for_update())
    config=dict(institution.config or {});current=await catalogs(session,actor,config)
    payload=token.payload;kind=payload['kind']
    if current['record_version']!=payload['version']:raise HTTPException(409,'Catalog changed. Preview again.')
    await prepare(session,actor,kind,payload['edits'],current['records'][kind],allow_new_ids=True)
    entries={r['id']:r for r in current['records'][kind]}
    # IDs generated by preview are intentionally new; validation above already checked ownership.
    entries.update({r['id']:r for r in payload['edits']})
    if kind=='skills':
        for row in payload['edits']:
            existing=await session.scalar(select(SkillCatalog).where(SkillCatalog.id==row['id'],SkillCatalog.institution_id==actor.institution_id))
            if existing:existing.name=row['name'];existing.category=row['category']
            else:session.add(SkillCatalog(id=row['id'],institution_id=actor.institution_id,name=row['name'],category=row['category']))
        await session.flush()
        if payload.get('merge'):
            merge=payload['merge'];skill=REGISTRY['skills']
            rows=(await session.scalars(select(skill).where(skill.institution_id==actor.institution_id,skill_match(skill,merge['source_record']),skill.archived_at.is_(None)).with_for_update())).all()
            if sorted([[r.id,r.record_version or 1] for r in rows])!=sorted(merge['members']):raise HTTPException(409,'Student skill records changed; preview the merge again')
            target=entries[merge['target']]
            for row in rows:
                await svc.section_patch(session,actor,await svc.student(session,row.student_id,actor),'skills',row,{'skill_catalog_id':target['id'],'name':target['name'],'category':target['category']},row.record_version or 1,request)
    groups=dict(config.get('entry_catalogs',{}));groups[kind]=list(entries.values())
    config.update(entry_catalogs=groups,entry_catalogs_version=payload['version']+1)
    if len(json.dumps(config))>1500000:raise HTTPException(422,'Master catalog storage limit reached')
    institution.config=config;token.used=True
    session.add(Audit(institution_id=actor.institution_id,actor_id=actor.id,action='master_hub.update',entity='institutions',entity_id=institution.id,correlation_id=request.state.correlation_id,summary={'kind':kind,'count':len(payload['edits']),'merge':payload.get('merge')}))
    await session.commit();return {'updated':len(payload['edits']),'replayed':False}

@router.get('/{kind}/template')
async def template(kind:str,format:Literal['xlsx','csv']='xlsx',actor=Depends(require('admin.write'))):
    if kind not in SPECS:raise HTTPException(404,'Unknown catalog')
    from ..import_templates import template_response
    fields=['id',*SPECS[kind],'active']
    guide=[['id','Optional','Existing ID','Leave empty to add a new record. Use an existing catalog ID to update a record.']]
    guide.extend([key,'Optional' if value=='list' else 'Required',value,'Separate list entries with semicolons.' if value=='list' else 'Use the existing course ID.' if value=='course' else ''] for key,value in SPECS[kind].items())
    guide.append(['active','Optional','boolean','Use true or false; blank defaults to active.'])
    return template_response(kind+'-template',fields,format,sheet_name='Master data',guide=guide,notes=['Maximum 500 rows and 2 MB. Review the proposed catalog changes before saving.'])

@router.post('/{kind}/import')
async def import_file(kind:str,file:UploadFile=File(...),actor=Depends(require('admin.write')),session=Depends(db)):
    if kind not in SPECS:raise HTTPException(404,'Unknown catalog')
    from ..lifecycle.imports import read_rows
    rows=await read_rows(file);current=await catalogs(session,actor)
    return await make_preview(session,actor,kind,rows,current['record_version'])

@router.get('/{kind}/export')
async def export_catalog(kind:str,actor=Depends(require('admin.write')),session=Depends(db)):
    if kind not in SPECS:raise HTTPException(404,'Unknown catalog')
    from openpyxl import Workbook
    current=await catalogs(session,actor)
    fields=['id',*SPECS[kind],'active']
    book=Workbook();sheet=book.active;sheet.title='Master data';sheet.append(fields);sheet.freeze_panes='B2'
    for record in current['records'][kind]:
        values=[]
        for field in fields:
            value=record.get(field,'')
            if isinstance(value,list):value='; '.join(value)
            if isinstance(value,str) and value.lstrip().startswith(('=','+','-','@')):value="'"+value
            values.append(value)
        sheet.append(values)
    for column in sheet.columns:sheet.column_dimensions[column[0].column_letter].width=26
    out=io.BytesIO();book.save(out)
    return await storage_generated(Response(out.getvalue(),media_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',headers={'Content-Disposition':f'attachment; filename="{kind}-catalog.xlsx"'}), actor, 'exports')
