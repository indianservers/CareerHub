"""Reviewed company consolidation and history-preserving HR associations."""
import hashlib
import json
from datetime import timedelta
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import Field
from sqlalchemy import select, or_, func, update
from sqlalchemy.exc import IntegrityError
from ..core import Base, db
from ..models import Company, now
from ..security import require
from ..student360.schemas import Strict
from ..grids.models import GridToken
from .models import HR
from . import crm, service as svc
from ..outreach.schemas import MeetingInput
from .models import CalendarEvent, CalendarResource, JobOpening

router=APIRouter(prefix='/api/v1/crm',tags=['CRM relationship lifecycle'])

class EngagementInput(MeetingInput):
    event_type: str='company_meeting'
    resource_ids: list[UUID]=Field(default_factory=list,max_length=30)
    job_ids: list[UUID]=Field(default_factory=list,max_length=50)
    follow_up: crm.FollowInput|None=None

@router.get('/companies/{id}/engagements')
async def engagements(id:UUID,actor=Depends(require('companies.read')),session=Depends(db)):
    await svc.get(session,Company,str(id),actor)
    rows=(await session.scalars(select(CalendarEvent).where(crm.scope(CalendarEvent,actor),CalendarEvent.company_id==str(id),CalendarEvent.event_type.in_(['company_meeting','campus_visit'])).order_by(CalendarEvent.starts_at.desc()).limit(100))).all()
    return {'items':[svc.raw(row) for row in rows]}

async def save_engagement(company_id,data,request,actor,session,row=None):
    company=await crm.check_company_contact(session,actor,company_id,None)
    if data.event_type not in {'company_meeting','campus_visit'}:raise HTTPException(422,'Choose a meeting or campus visit')
    if data.status=='completed' and (not data.outcome.strip() or data.starts_at>now()):raise HTTPException(422,'Record an outcome after the meeting or visit has started')
    if not data.user_ids:raise HTTPException(422,'Assign at least one internal participant')
    for contact in data.contact_ids:await crm.check_company_contact(session,actor,company.id,contact)
    for user in data.user_ids:await crm.staff(session,actor,str(user))
    for resource in data.resource_ids:await svc.get(session,CalendarResource,str(resource),actor)
    for job in data.job_ids:
        opening=await svc.get(session,JobOpening,str(job),actor)
        if opening.company_id!=company.id:raise HTTPException(422,'Hiring opportunities must belong to this company')
    if data.follow_up and str(data.follow_up.company_id)!=company.id:raise HTTPException(422,'Follow-up belongs to another company')
    fingerprint=hashlib.sha256(json.dumps(data.model_dump(mode='json',exclude={'expected_version'}),sort_keys=True).encode()).hexdigest()
    await svc.lock_calendar(session,actor)
    if row is None:
        previous=await session.scalar(select(CalendarEvent).where(crm.scope(CalendarEvent,actor),CalendarEvent.request_key==data.request_key))
        if previous:
            if previous.company_id==company.id and (previous.participants or {}).get('request_fingerprint')==fingerprint:return svc.raw(previous)
            raise HTTPException(409,'Request already used for different engagement details')
    if data.status in {'draft','scheduled'}:
        candidates=(await session.scalars(select(CalendarEvent).where(crm.scope(CalendarEvent,actor),CalendarEvent.status.not_in(['cancelled','completed']),CalendarEvent.starts_at<data.ends_at,CalendarEvent.ends_at>data.starts_at,
            *([CalendarEvent.id!=row.id] if row else [])))).all()
        participants=set(map(str,data.user_ids));resources=set(map(str,data.resource_ids))
        for candidate in candidates:
            users=set((candidate.participants or {}).get('user_ids',[]))|{candidate.coordinator_id}
            if participants&users or resources&set(candidate.resource_ids or []):raise HTTPException(409,'An internal participant or facility is already booked at this time')
    if row:await svc.version(session,row,data.expected_version)
    else:
        row=CalendarEvent(institution_id=actor.institution_id,company_id=company.id,drive_id=None,record_version=1,department_ids=[],request_key=data.request_key)
        session.add(row)
    for field in ['title','event_type','starts_at','ends_at','timezone','location','notes','outcome','status']:setattr(row,field,getattr(data,field))
    row.coordinator_id=str(data.user_ids[0]);row.hr_contact_id=str(data.contact_ids[0]) if data.contact_ids else None
    row.resource_ids=list(map(str,data.resource_ids));row.invitation_state='internal_only'
    row.participants={'user_ids':list(map(str,data.user_ids)),'contact_ids':list(map(str,data.contact_ids)),'job_ids':list(map(str,data.job_ids)),'request_fingerprint':fingerprint}
    await session.flush()
    event=crm.add_event(session,actor,company.id,row.hr_contact_id,data.event_type,data.outcome or data.notes or data.title,{'engagement_id':row.id,'status':data.status,'user_ids':row.participants['user_ids'],'resource_ids':row.resource_ids,'job_ids':row.participants['job_ids']})
    await session.flush()
    if data.follow_up:await crm.make_followup(session,actor,data.follow_up,event)
    svc.audit(session,request,actor,'crm.engagement.save',row)
    await session.commit();return svc.raw(row)

@router.post('/companies/{id}/engagements',status_code=201)
async def create_engagement(id:UUID,data:EngagementInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    return await save_engagement(str(id),data,request,actor,session)

@router.put('/engagements/{id}')
async def update_engagement(id:UUID,data:EngagementInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.get(session,CalendarEvent,str(id),actor,True)
    if row.event_type not in {'company_meeting','campus_visit'}:raise HTTPException(422,'Use the original scheduling workspace for this event')
    return await save_engagement(row.company_id,data,request,actor,session,row)

class AssociationInput(Strict):
    company_id: UUID
    expected_version: int=Field(ge=1)
    reason: str=Field(min_length=3,max_length=2000)
    designation: str=Field(default='',max_length=120)
    responsibilities: str=Field(default='',max_length=5000)
    business_unit: str=Field(default='',max_length=120)
    official_email: str|None=Field(default=None,max_length=254)
    business_phone: str|None=Field(default=None,max_length=30)
    move: bool=False

@router.post('/contacts/{id}/associations',status_code=201)
async def associate(id:UUID,data:AssociationInput,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    source=await svc.get(session,HR,str(id),actor,True)
    if source.archived_at:raise HTTPException(409,'Restore this contact before mapping another company')
    company=await crm.check_company_contact(session,actor,data.company_id,None)
    if company.id==source.company_id:raise HTTPException(422,'This company is already mapped')
    root=source.person_id or source.id
    # Lock the canonical identity as well, serializing mappings made from different associations.
    await svc.get(session,HR,root,actor,True)
    existing=await session.scalar(select(HR).where(crm.scope(HR,actor),or_(HR.id==root,HR.person_id==root),HR.company_id==company.id,HR.contact_status=='active',HR.archived_at.is_(None)))
    if existing:raise HTTPException(409,'An active association with this company already exists')
    if data.move and source.contact_status!='active':raise HTTPException(409,'Only an active association can be transferred')
    # New work contact details are deliberate; old-company email is never carried to a new employer.
    validated=crm.ContactSave(company_id=data.company_id,full_name=source.full_name,
        designation=data.designation or source.designation,official_email=data.official_email,
        business_phone=data.business_phone,preferred_channel=source.preferred_channel or 'email')
    if validated.official_email and ('@' not in validated.official_email or any(c.isspace() for c in validated.official_email)):
        raise HTTPException(422,'Enter a valid work email')
    await svc.version(session,source,data.expected_version)
    row=HR(institution_id=actor.institution_id,company_id=company.id,person_id=root,
        full_name=source.full_name,designation=validated.designation,official_email=validated.official_email,
        business_phone=validated.business_phone,preferred_channel=validated.preferred_channel,
        contact_status='active',is_primary=False,record_version=1,responsibilities=data.responsibilities,department=data.business_unit)
    session.add(row);await session.flush()
    if data.move:
        source.contact_status='inactive';source.association_ended_at=now();source.is_primary=False
    details={'person_id':root,'previous_association_id':source.id,'new_association_id':row.id,'reason':data.reason,'transfer':data.move}
    crm.add_event(session,actor,source.company_id,source.id,'employment_changed' if data.move else 'association_added',data.reason,details)
    crm.add_event(session,actor,row.company_id,row.id,'association_created',data.reason,details)
    svc.audit(session,request,actor,'crm.association',row,details)
    await session.commit();return svc.raw(row)

class AssociationAction(Strict):
    action: str
    expected_version: int=Field(ge=1)
    reason: str=Field(min_length=3,max_length=2000)
    replacement_id: UUID|None=None

@router.post('/contacts/{id}/relationship-action')
async def relationship_action(id:UUID,data:AssociationAction,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    row=await svc.get(session,HR,str(id),actor,True)
    if row.archived_at:raise HTTPException(409,'Contact is archived')
    if data.action not in {'verify','deactivate','primary'}:raise HTTPException(422,'Choose verify, deactivate or primary')
    if row.contact_status!='active':raise HTTPException(409,'This association is inactive')
    if data.action=='verify' and not (row.official_email or row.business_phone):raise HTTPException(422,'Record a work email or phone before verification')
    replacement=None
    if data.replacement_id:
        if str(data.replacement_id)==row.id:raise HTTPException(422,'Choose a different replacement')
        replacement=await svc.get(session,HR,str(data.replacement_id),actor,True)
        if replacement.company_id!=row.company_id or replacement.contact_status!='active' or replacement.archived_at:
            raise HTTPException(422,'Choose an active replacement at the same company')
    if data.action=='deactivate' and row.is_primary and not replacement:raise HTTPException(422,'Nominate a replacement for the primary contact')
    await svc.version(session,row,data.expected_version)
    if data.action=='verify':row.verified_at=now();row.verified_by=actor.id
    if data.action=='primary':
        await session.execute(update(HR).where(crm.scope(HR,actor),HR.company_id==row.company_id).values(is_primary=False))
        row.is_primary=True
    if data.action=='deactivate':
        was_primary=row.is_primary;row.contact_status='inactive';row.association_ended_at=now();row.is_primary=False
        if replacement:
            replacement.record_version=(replacement.record_version or 1)+1
            if was_primary:replacement.is_primary=True
    crm.add_event(session,actor,row.company_id,row.id,'relationship_'+data.action,data.reason,{'replacement_id':str(data.replacement_id) if data.replacement_id else None})
    svc.audit(session,request,actor,'crm.relationship.'+data.action,row,{'reason':data.reason})
    await session.commit();return svc.raw(row)

class MergeInput(Strict):
    target_id: UUID
    reason: str=Field(min_length=3,max_length=2000)

def company_references():
    for table in Base.metadata.sorted_tables:
        if 'institution_id' not in table.c:continue
        for column in table.c:
            if any(fk.target_fullname=='companies.id' for fk in column.foreign_keys):yield table,column

async def merge_state(session,actor,source,target):
    counts={}
    for table,column in company_references():
        count=await session.scalar(select(func.count()).select_from(table).where(table.c.institution_id==actor.institution_id,column==source.id))
        if count:counts[table.name+'.'+column.name]=count
    jobs=svc.JobOpening
    codes=select(jobs.job_code).where(jobs.institution_id==actor.institution_id,jobs.company_id==target.id)
    conflicts=list((await session.scalars(select(jobs.job_code).where(jobs.institution_id==actor.institution_id,jobs.company_id==source.id,jobs.job_code.in_(codes)))).all())
    state={'source_id':source.id,'target_id':target.id,'source_version':source.record_version or 1,'target_version':target.record_version or 1,'references':counts,'conflicting_job_codes':conflicts}
    return state,hashlib.sha256(json.dumps(state,sort_keys=True).encode()).hexdigest()

@router.post('/companies/{id}/merge/preview')
async def merge_preview(id:UUID,data:MergeInput,actor=Depends(require('admin.write')),session=Depends(db)):
    if str(id)==str(data.target_id):raise HTTPException(422,'Choose two different companies')
    source=await svc.get(session,Company,str(id),actor);target=await svc.get(session,Company,str(data.target_id),actor)
    if source.archived_at or target.archived_at or source.status=='archived' or target.status=='archived':raise HTTPException(409,'Choose two active directory records')
    state,digest=await merge_state(session,actor,source,target)
    if state['conflicting_job_codes']:raise HTTPException(409,{'message':'Resolve duplicate job codes before merging','job_codes':state['conflicting_job_codes']})
    token=GridToken(institution_id=actor.institution_id,user_id=actor.id,module='crm',kind='company_merge',payload={**state,'reason':data.reason},fingerprint=digest,expires_at=now()+timedelta(minutes=10),used=False)
    session.add(token);await session.commit()
    return {**state,'token':token.id,'source_name':source.name,'target_name':target.name,'reason':data.reason,'notice':'All linked records move to the target. Source remains archived with its original details. Target business details are retained; review source details before confirming.'}

@router.post('/company-merges/{id}/confirm')
async def merge_confirm(id:UUID,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    token=await session.scalar(select(GridToken).where(GridToken.id==str(id),GridToken.institution_id==actor.institution_id,GridToken.user_id==actor.id,GridToken.kind=='company_merge').with_for_update())
    if not token:raise HTTPException(404,'Merge review unavailable')
    if token.used:return {'merged':True,'target_id':token.payload['target_id'],'replayed':True}
    if token.expires_at.replace(tzinfo=now().tzinfo)<now():raise HTTPException(409,'Merge review expired')
    locked={}
    for key in sorted([token.payload['source_id'],token.payload['target_id']]):locked[key]=await svc.get(session,Company,key,actor,True)
    source=locked[token.payload['source_id']];target=locked[token.payload['target_id']]
    _,digest=await merge_state(session,actor,source,target)
    if digest!=token.fingerprint or source.archived_at or target.archived_at:raise HTTPException(409,'Company or linked records changed; preview again')
    try:
        # A single primary remains; individual contacts and all drive contact IDs survive.
        if await session.scalar(select(HR.id).where(crm.scope(HR,actor),HR.company_id==target.id,HR.is_primary.is_(True)).limit(1)):
            await session.execute(update(HR).where(crm.scope(HR,actor),HR.company_id==source.id).values(is_primary=False))
        for table,column in company_references():
            await session.execute(update(table).where(table.c.institution_id==actor.institution_id,column==source.id).values({column.name:target.id}))
        source.status='archived';source.archived_at=now();source.record_version=(source.record_version or 1)+1
        source.details={**(source.details or {}),'merged_into':target.id,'merge_reason':token.payload['reason']}
        target.record_version=(target.record_version or 1)+1
        crm.add_event(session,actor,target.id,None,'companies_merged',token.payload['reason'],token.payload)
        svc.audit(session,request,actor,'crm.company.merge',target,token.payload);token.used=True
        await session.commit()
    except IntegrityError:
        await session.rollback();raise HTTPException(409,'Related records conflict. No records were merged; reconcile duplicates and preview again.')
    return {'merged':True,'target_id':target.id,'replayed':False}
