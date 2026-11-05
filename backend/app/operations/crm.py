from ..storage.service import generated as storage_generated
"""College-scoped company and HR workspaces backed by the existing CRM entities."""
import asyncio, csv, hashlib, io, json, logging
from datetime import datetime, timedelta, timezone, time
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError
from uuid import UUID
from typing import Literal
from fastapi import APIRouter, Depends, HTTPException, Request, Query, File, UploadFile, Form
from fastapi.responses import Response
from pydantic import Field, model_validator
from sqlalchemy import select, func, or_, and_, update, literal_column, Interval
from sqlalchemy.exc import IntegrityError
from ..core import db, WorkerSession as Session
from ..models import Company, User, Institution, now
from ..security import require, permissions
from ..student360.schemas import Strict
from ..student360.placement_models import Drive
from ..grids.models import GridView, GridToken
from .models import HR, RelationshipEvent as Event, CRMFollowUp as FollowUp, JobOpening, JobRole
from .schemas import CompanyInput, HRInput
from . import service as svc
router=APIRouter(prefix='/api/v1/crm',tags=['Company and HR workspaces'])

class CRMQuery(Strict):
    q:str=Field(default='',max_length=200)
    company_id:UUID|None=None
    industry:str=''
    location:str=''
    stage:str=''
    hiring_status:str=''
    owner_id:UUID|None=None
    designation:str=''
    contact_status:str='active'
    verified_only:bool=False
    follow_status:Literal['','today','upcoming','overdue','completed']=''
    sort:Literal['name','-name','last_activity','-last_activity','next_follow_up','-next_follow_up','contacts','-contacts']='name'
    page:int=Field(default=1,ge=1,le=100000)
    size:int=Field(default=6,ge=1,le=100)
    view:Literal['list','cards']='list'
    columns:list[str]=Field(default_factory=lambda:['name','company','last_activity','next_follow_up'],max_length=20)

async def local_day(session,actor):
    key=('crm_timezone',actor.institution_id)
    if key not in session.info:
        institution=await session.get(Institution,actor.institution_id)
        session.info[key]=(institution.config or {}).get('timezone','Asia/Kolkata')
    label=session.info[key]
    try:zone=ZoneInfo(label)
    except ZoneInfoNotFoundError:raise HTTPException(422,'College timezone configuration is invalid')
    day=now().astimezone(zone).date()
    return datetime.combine(day,time.min,zone).astimezone(timezone.utc),datetime.combine(day+timedelta(days=1),time.min,zone).astimezone(timezone.utc),label

async def present(session,actor,value):
    _,_,label=await local_day(session,actor);zone=ZoneInfo(label)
    if isinstance(value,list):return [await present(session,actor,v) for v in value]
    if not isinstance(value,dict):return value
    result={key:await present(session,actor,item) if isinstance(item,(dict,list)) else item for key,item in value.items()}
    aware=lambda item:item if item.tzinfo else item.replace(tzinfo=timezone.utc)
    timestamps={key:item for key,item in value.items() if isinstance(item,datetime)}
    if timestamps:
        result['display_times']={key:aware(item).astimezone(zone).strftime('%d %b %Y, %I:%M %p') for key,item in timestamps.items()}
        result['local_times']={key:aware(item).astimezone(zone).strftime('%Y-%m-%dT%H:%M') for key,item in timestamps.items()}
    return result

@router.get('/time/resolve')
async def resolve_time(local:str,actor=Depends(require('companies.read')),session=Depends(db)):
    _,_,label=await local_day(session,actor);zone=ZoneInfo(label)
    try:
        naive=datetime.fromisoformat(local)
        if naive.tzinfo:raise ValueError()
        aware=naive.replace(tzinfo=zone)
        if aware.astimezone(timezone.utc).astimezone(zone).replace(tzinfo=None)!=naive:raise ValueError()
        if naive.replace(tzinfo=zone,fold=0).utcoffset()!=naive.replace(tzinfo=zone,fold=1).utcoffset():raise ValueError()
    except ValueError:raise HTTPException(422,'Choose an unambiguous valid local time in '+label)
    return {'utc':aware.astimezone(timezone.utc),'timezone':label}

async def staff(session,actor,id):
    row=await svc.get(session,User,str(id),actor)
    if not row.active or not (await permissions(session,row)) & {'companies.write'}:raise HTTPException(422,'Assign an active placement staff member')
    return row

def scope(model,actor):return model.institution_id==actor.institution_id
def event_time():return func.coalesce(Event.occurred_at,Event.created_at)
def follow_condition(status,start,end):
    if status=='completed':return FollowUp.status=='completed'
    return and_(FollowUp.status=='pending', {'today':and_(FollowUp.due_at>=start,FollowUp.due_at<end),'upcoming':FollowUp.due_at>=end,'overdue':FollowUp.due_at<now()}.get(status,FollowUp.id.is_not(None)))

async def directory_query(session,actor,data,kind):
    start,end,_=await local_day(session,actor)
    model=Company if kind=='companies' else HR
    company=Company if kind=='companies' else HR.company_id
    count=select(func.count(HR.id)).where(scope(HR,actor),HR.company_id==Company.id,HR.archived_at.is_(None)).correlate(Company).scalar_subquery()
    last=select(func.max(event_time())).where(scope(Event,actor),Event.company_id==Company.id) if kind=='companies' else select(func.max(event_time())).where(scope(Event,actor),Event.contact_id==HR.id)
    pending=select(func.min(FollowUp.due_at)).where(scope(FollowUp,actor),FollowUp.status=='pending',FollowUp.company_id==Company.id) if kind=='companies' else select(func.min(FollowUp.due_at)).where(scope(FollowUp,actor),FollowUp.status=='pending',FollowUp.contact_id==HR.id)
    last=last.correlate(model).scalar_subquery();pending=pending.correlate(model).scalar_subquery()
    query=select(model,last.label('last_activity'),pending.label('next_follow_up'))
    if kind=='companies':query=query.add_columns(count.label('contacts'))
    else:query=query.add_columns(Company.name.label('company_name')).outerjoin(Company,and_(Company.id==HR.company_id,scope(Company,actor)))
    query=query.where(scope(model,actor),model.archived_at.is_(None))
    if kind=='contacts' and data.verified_only:query=query.where(HR.verified_at.is_not(None),HR.contact_status=='active')
    if kind=='companies':query=query.where(Company.status!='archived')
    if kind!='companies':query=query.where(or_(HR.company_id.is_(None),and_(scope(Company,actor),Company.status!='archived')))
    if data.q:
        fields=[Company.name,Company.industry,Company.headquarters] if kind=='companies' else [HR.full_name,HR.official_email,HR.alternate_email,HR.business_phone,HR.office_phone,Company.name]
        conditions=[field.ilike('%'+data.q+'%') for field in fields]
        if kind=='companies':conditions.append(select(HR.id).where(scope(HR,actor),HR.company_id==Company.id,HR.archived_at.is_(None),HR.full_name.ilike('%'+data.q+'%')).exists())
        query=query.where(or_(*conditions))
    if data.company_id:query=query.where((Company.id if kind=='companies' else HR.company_id)==str(data.company_id))
    for value,col in [(data.industry,Company.industry),(data.stage,Company.status),(data.hiring_status,Company.hiring_status),(data.location,Company.headquarters if kind=='companies' else HR.office_location),(data.designation,HR.designation if kind!='companies' else None),(data.contact_status if kind!='companies' else '',HR.contact_status)]:
        if value and col is not None:query=query.where(col==value)
    if data.owner_id:query=query.where((Company.relationship_owner_id if kind=='companies' else HR.assigned_owner_id)==str(data.owner_id))
    if data.follow_status:
        query=query.where(select(FollowUp.id).where(scope(FollowUp,actor),FollowUp.company_id==Company.id if kind=='companies' else FollowUp.contact_id==HR.id,follow_condition(data.follow_status,start,end)).exists())
    sorting={'name':model.name if kind=='companies' else HR.full_name,'contacts':count if kind=='companies' else HR.full_name,'last_activity':last,'next_follow_up':pending}
    col=sorting[data.sort.lstrip('-')]
    return query, (col.desc() if data.sort.startswith('-') else col.asc()).nulls_last()

@router.post('/{kind}/query')
async def query(kind:Literal['companies','contacts'],data:CRMQuery,actor=Depends(require('companies.read')),session=Depends(db)):
    statement,sort=await directory_query(session,actor,data,kind)
    total=await session.scalar(select(func.count()).select_from(statement.subquery()))
    rows=(await session.execute(statement.order_by(sort,(Company.id if kind=='companies' else HR.id)).offset((data.page-1)*data.size).limit(data.size))).all()
    items=[{**svc.raw(row[0]),'last_activity':row[1],'next_follow_up':row[2],('contacts' if kind=='companies' else 'company_name'):row[3]} for row in rows]
    if kind == 'companies' and items:
        ids=[item['id'] for item in items]
        contacts=(await session.scalars(select(HR).where(scope(HR,actor),HR.company_id.in_(ids),HR.archived_at.is_(None)).order_by(HR.is_primary.desc().nulls_last(),HR.updated_at.desc(),HR.id))).all()
        primary={}
        for contact in contacts:
            primary.setdefault(contact.company_id,contact)
        for item in items:
            contact=primary.get(item['id'])
            item.update(primary_hr=contact.full_name if contact else None,
                        primary_hr_email=contact.official_email if contact else None,
                        primary_hr_phone=contact.business_phone if contact else None)
    return {'items':await present(session,actor,items),'total':total,'page':data.page,'size':data.size}

@router.get('/summary')
async def summary(actor=Depends(require('companies.read')),session=Depends(db)):
    start,end,zone=await local_day(session,actor)
    async def count(model,*conditions):return await session.scalar(select(func.count()).select_from(model).where(scope(model,actor),*conditions))
    return {'companies':await count(Company,Company.archived_at.is_(None),Company.status!='archived'),
        'partners':await count(Company,Company.archived_at.is_(None),Company.status.in_(['active','confirmed'])),
        'drives':await count(Drive,Drive.scheduled_at>=now(),Drive.scheduled_at<now()+timedelta(days=90),Drive.status.not_in(['cancelled','completed','draft'])),
        'due':await count(FollowUp,FollowUp.status=='pending',FollowUp.due_at<end),
        'contacts':await count(HR,HR.archived_at.is_(None)),
        'calls':await count(Event,Event.event_type=='call',Event.created_at>=start,Event.created_at<end),
        'today':await count(FollowUp,FollowUp.status=='pending',FollowUp.due_at>=start,FollowUp.due_at<end),
        'overdue':await count(FollowUp,FollowUp.status=='pending',FollowUp.due_at<now()),'timezone':zone,'local_now':now().astimezone(ZoneInfo(zone)).strftime('%Y-%m-%dT%H:%M'),'day_start':start,'day_end':end}

@router.get('/catalog')
async def catalog(actor=Depends(require('companies.read')),session=Depends(db)):
    companies=(await session.scalars(select(Company).where(scope(Company,actor),Company.status!='archived').order_by(Company.name).limit(1000))).all()
    from ..models import UserRole,RolePermission,Permission
    allowed=select(UserRole.user_id).join(RolePermission,RolePermission.role_id==UserRole.role_id).join(Permission,Permission.id==RolePermission.permission_id).where(Permission.name=='companies.write')
    users=(await session.scalars(select(User).where(scope(User,actor),User.active.is_(True),User.id.in_(allowed)).order_by(User.name).limit(1000))).all()
    users=[{'id':u.id,'name':u.name} for u in users]
    async def options(model,column):return list((await session.scalars(select(column).where(scope(model,actor),column.is_not(None),column!='').distinct().order_by(column).limit(500))).all())
    return {'companies':[{'id':c.id,'name':c.name} for c in companies],'users':users,'industries':await options(Company,Company.industry),
        'locations':await options(Company,Company.headquarters),'contact_locations':await options(HR,HR.office_location),'designations':await options(HR,HR.designation)}

async def timeline(session,actor,company_id=None,contact_id=None,notes=False):
    statement=select(Event,User.name).join(User,User.id==Event.actor_id).where(scope(Event,actor),scope(User,actor))
    if company_id:statement=statement.where(Event.company_id==company_id)
    if contact_id:statement=statement.where(Event.contact_id==contact_id)
    if notes:statement=statement.where(Event.event_type=='note')
    rows=(await session.execute(statement.order_by(event_time().desc(),Event.id).limit(200))).all()
    return await present(session,actor,[{**svc.raw(row),'actor_name':name} for row,name in rows])

@router.get('/companies/{id}')
async def company_detail(id:UUID,actor=Depends(require('companies.read')),session=Depends(db)):
    row=await svc.get(session,Company,str(id),actor)
    contacts=(await session.scalars(select(HR).where(scope(HR,actor),HR.company_id==row.id,HR.archived_at.is_(None)).order_by(HR.is_primary.desc(),HR.full_name))).all()
    active_role=select(JobRole.id).join(Drive,Drive.id==JobRole.drive_id).where(scope(JobRole,actor),scope(Drive,actor),JobRole.job_opening_id==JobOpening.id,Drive.company_id==row.id,Drive.status.in_(['published','applications_open','applications_closed','in_progress'])).exists()
    jobs=(await session.scalars(select(JobOpening).where(scope(JobOpening,actor),JobOpening.company_id==row.id,or_(JobOpening.status.in_(['open','published']),active_role),JobOpening.status.not_in(['closed','archived']),JobOpening.application_deadline>=now()).limit(50))).all()
    past_jobs=(await session.scalars(select(JobOpening).where(scope(JobOpening,actor),JobOpening.company_id==row.id,or_(JobOpening.status.in_(['closed','archived']),and_(JobOpening.status!='draft',JobOpening.application_deadline<now())),JobOpening.id.not_in([j.id for j in jobs])).order_by(JobOpening.application_deadline.desc()).limit(50))).all()
    drives=(await session.scalars(select(Drive).where(scope(Drive,actor),Drive.company_id==row.id,Drive.scheduled_at>=now(),Drive.status.not_in(['cancelled','draft','completed'])).limit(50))).all()
    upcoming=await session.scalar(select(FollowUp).where(scope(FollowUp,actor),FollowUp.company_id==row.id,FollowUp.status=='pending').order_by(FollowUp.due_at).limit(1))
    primary=next((c for c in contacts if c.is_primary and c.contact_status=='active'),None)
    next_follow={**svc.raw(upcoming),'company_name':row.name,'contact_name':next((c.full_name for c in contacts if c.id==upcoming.contact_id),None),
        'overdue':upcoming.due_at.replace(tzinfo=timezone.utc)<now()} if upcoming else None
    return await present(session,actor,{**svc.raw(row),'contacts':[svc.raw(c) for c in contacts],'primary_contact':svc.raw(primary) if primary else None,'jobs':[svc.raw(j) for j in jobs],
        'hiring_history':[svc.raw(j) for j in past_jobs],'drives':[svc.raw(d) for d in drives],'activity':await timeline(session,actor,company_id=row.id),'next_follow_up':next_follow})

@router.get('/contacts/{id}')
async def contact_detail(id:UUID,actor=Depends(require('companies.read')),session=Depends(db)):
    row=await svc.get(session,HR,str(id),actor)
    company=await svc.get(session,Company,row.company_id,actor) if row.company_id else None
    from ..recruiters.models import Prospect as RecruiterProspect
    prospects=(await session.scalars(select(RecruiterProspect.id).where(scope(RecruiterProspect,actor),RecruiterProspect.contact_id==row.id))).all()
    root=row.person_id or row.id
    relationships=(await session.execute(select(HR,Company.name).outerjoin(Company,and_(Company.id==HR.company_id,scope(Company,actor))).where(scope(HR,actor),or_(HR.id==root,HR.person_id==root)).order_by(HR.created_at))).all()
    contact_ids=[contact.id for contact,_ in relationships]
    history=(await session.execute(select(Event,User.name).join(User,User.id==Event.actor_id).where(scope(Event,actor),scope(User,actor),Event.contact_id.in_(contact_ids)).order_by(event_time().desc()).limit(200))).all()
    return await present(session,actor,{**svc.raw(row),'recruiter_prospects':list(prospects),'company':svc.raw(company) if company else None,
        'relationships':[{**svc.raw(contact),'company_name':name} for contact,name in relationships],
        'activity':[{**svc.raw(event),'actor_name':name} for event,name in history]})

class FollowInput(Strict):
    company_id:UUID
    contact_id:UUID|None=None
    drive_id:UUID|None=None
    title:str=Field(min_length=2,max_length=200)
    due_at:datetime
    assigned_to:UUID
    priority:Literal['low','normal','high']='normal'
    channel:Literal['phone','email','meeting','other']='phone'
    notes:str=Field(default='',max_length=5000)
    reminder_minutes:int|None=Field(default=30,ge=0,le=10080)
    @model_validator(mode='after')
    def aware(self):
        if self.due_at.tzinfo is None:raise ValueError('Due time requires a timezone offset')
        return self

class CallInput(Strict):
    company_id:UUID
    drive_id:UUID|None=None
    contact_id:UUID|None=None
    direction:Literal['inbound','outbound']='outbound'
    occurred_at:datetime
    duration_seconds:int=Field(ge=0,le=86400)
    outcome:Literal['connected','no_answer','busy','callback_requested','wrong_number','not_interested']
    notes:str=Field(default='',max_length=5000)
    request_key:str=Field(min_length=8,max_length=80)
    follow_up:FollowInput|None=None
    @model_validator(mode='after')
    def valid(self):
        if self.occurred_at.tzinfo is None:raise ValueError('Call time requires a timezone offset')
        if self.occurred_at>now()+timedelta(minutes=5):raise ValueError('A logged call cannot be in the future')
        if self.follow_up and (self.follow_up.company_id!=self.company_id or self.follow_up.contact_id!=self.contact_id):raise ValueError('Call and follow-up must link to the same company/contact')
        return self

async def check_company_contact(session,actor,company_id,contact_id):
    company=await svc.get(session,Company,str(company_id),actor,True)
    if company.status=='archived':raise HTTPException(409,'Company is archived')
    if contact_id:
        contact=await svc.get(session,HR,str(contact_id),actor)
        if contact.company_id!=str(company_id) or contact.archived_at or contact.contact_status!='active':raise HTTPException(422,'Choose an active contact from this company')
    return company

def add_event(session,actor,company_id,contact_id,type,notes,details=None):
    row=Event(institution_id=actor.institution_id,company_id=str(company_id) if company_id else None,contact_id=str(contact_id) if contact_id else None,
        actor_id=actor.id,event_type=type,notes=notes,details=details or {},occurred_at=now())
    session.add(row);return row

async def make_followup(session,actor,data,event=None):
    await check_company_contact(session,actor,data.company_id,data.contact_id)
    await staff(session,actor,data.assigned_to)
    if str(data.assigned_to)!=actor.id and 'admin.write' not in await permissions(session,actor):raise HTTPException(403,'Assistants can schedule follow-ups assigned to themselves')
    if data.drive_id:
        drive=await svc.get(session,Drive,str(data.drive_id),actor)
        if drive.company_id!=str(data.company_id):raise HTTPException(422,'Drive belongs to a different company')
    row=FollowUp(institution_id=actor.institution_id,created_by=actor.id,source_event_id=event.id if event else None,**svc.values(data.model_dump()),
        reminder_state='disabled' if data.reminder_minutes is None else 'pending',status='pending',record_version=1)
    session.add(row);await session.flush()
    add_event(session,actor,row.company_id,row.contact_id,'follow_up_scheduled',row.title,{'follow_up_id':row.id,'due_at':row.due_at.isoformat()})
    return row

@router.post('/calls',status_code=201)
async def call(data:CallInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    # Company lock serializes retries before the unique request key is checked.
    await check_company_contact(session,actor,data.company_id,data.contact_id)
    if data.drive_id:
        drive=await svc.get(session,Drive,str(data.drive_id),actor)
        if drive.company_id!=str(data.company_id):raise HTTPException(422,'Drive belongs to another company')
    if data.follow_up and data.follow_up.drive_id!=data.drive_id:raise HTTPException(422,'Conversation and follow-up must use the same drive')
    fingerprint=hashlib.sha256(data.model_dump_json(exclude={'request_key'}).encode()).hexdigest()
    old=await session.scalar(select(Event).where(scope(Event,actor),Event.actor_id==actor.id,Event.request_key==data.request_key))
    if old:
        if (old.details or {}).get('fingerprint')!=fingerprint:raise HTTPException(409,'Request key already belongs to a different call')
        return {'event':svc.raw(old),'replayed':True}
    row=add_event(session,actor,data.company_id,data.contact_id,'call',data.notes,{'direction':data.direction,'duration_seconds':data.duration_seconds,'outcome':data.outcome,'drive_id':str(data.drive_id) if data.drive_id else None,'fingerprint':fingerprint})
    row.occurred_at=data.occurred_at;row.request_key=data.request_key
    await session.flush()
    follow=await make_followup(session,actor,data.follow_up,row) if data.follow_up else None
    svc.audit(session,request,actor,'crm.call',row,{'follow_up_id':follow.id if follow else None})
    await session.commit();return {'event':svc.raw(row),'follow_up':svc.raw(follow) if follow else None,'replayed':False}

@router.get('/calls')
async def calls(company_id:UUID|None=None,contact_id:UUID|None=None,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.read')),session=Depends(db)):
    statement=select(Event,User.name,Company.name,HR.full_name).join(User,User.id==Event.actor_id).join(Company,Company.id==Event.company_id).outerjoin(HR,HR.id==Event.contact_id).where(scope(Event,actor),scope(Company,actor),Event.event_type=='call')
    if company_id:statement=statement.where(Event.company_id==str(company_id))
    if contact_id:statement=statement.where(Event.contact_id==str(contact_id))
    total=await session.scalar(select(func.count()).select_from(statement.subquery()))
    values=(await session.execute(statement.order_by(event_time().desc()).offset((page-1)*size).limit(size))).all()
    return {'items':await present(session,actor,[{**svc.raw(row),'actor_name':user,'company_name':company,'contact_name':contact} for row,user,company,contact in values]),'total':total}

@router.post('/follow-ups',status_code=201)
async def followup(data:FollowInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await make_followup(session,actor,data);svc.audit(session,request,actor,'crm.followup.create',row)
    await session.commit();return svc.raw(row)

@router.get('/follow-ups')
async def followups(bucket:Literal['today','upcoming','completed','overdue','all']='today',mine:bool=True,company_id:UUID|None=None,contact_id:UUID|None=None,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.read')),session=Depends(db)):
    start,end,zone=await local_day(session,actor)
    statement=select(FollowUp,Company.name,HR.full_name,User.name).join(Company,Company.id==FollowUp.company_id).outerjoin(HR,HR.id==FollowUp.contact_id).join(User,User.id==FollowUp.assigned_to).where(scope(FollowUp,actor),scope(Company,actor))
    if mine:statement=statement.where(FollowUp.assigned_to==actor.id)
    if bucket!='all':statement=statement.where(follow_condition(bucket,start,end))
    if company_id:statement=statement.where(FollowUp.company_id==str(company_id))
    if contact_id:statement=statement.where(FollowUp.contact_id==str(contact_id))
    total=await session.scalar(select(func.count()).select_from(statement.subquery()))
    rows=(await session.execute(statement.order_by(FollowUp.due_at,FollowUp.id).offset((page-1)*size).limit(size))).all()
    return {'items':await present(session,actor,[{**svc.raw(row),'company_name':company,'contact_name':contact,'owner_name':user,
        'overdue':row.status=='pending' and row.due_at.replace(tzinfo=timezone.utc)<now()} for row,company,contact,user in rows]),'total':total,'timezone':zone}

class FollowChange(Strict):
    assigned_to:UUID|None=None
    priority:Literal['low','normal','high']|None=None
    channel:Literal['phone','email','meeting','other']|None=None
    reminder_minutes:int|None=Field(default=None,ge=0,le=10080)
    expected_version:int=Field(ge=1)
    action:Literal['complete','cancel','reschedule','edit']
    due_at:datetime|None=None
    title:str|None=Field(default=None,min_length=2,max_length=200)
    notes:str|None=Field(default=None,max_length=5000)
    @model_validator(mode='after')
    def date(self):
        if any(key in self.model_fields_set and getattr(self,key) is None for key in ['priority','channel']):raise ValueError('Priority and channel cannot be empty')
        if self.due_at and self.due_at.tzinfo is None:raise ValueError('Due time requires timezone')
        if self.action=='reschedule' and not self.due_at:raise ValueError('Choose a new due time')
        return self

@router.patch('/follow-ups/{id}')
async def change_followup(id:UUID,data:FollowChange,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.get(session,FollowUp,str(id),actor,True)
    if row.assigned_to!=actor.id and 'admin.write' not in await permissions(session,actor):raise HTTPException(403,'Only the assignee or an officer can change this follow-up')
    if data.action=='complete' and row.status=='completed':return svc.raw(row)
    if row.status!='pending':raise HTTPException(409,'This follow-up is already completed/cancelled')
    await svc.version(session,row,data.expected_version)
    before=row.due_at.isoformat()
    if data.action=='complete':row.status='completed';row.completed_at=now();row.completed_by=actor.id
    elif data.action=='cancel':row.status='cancelled'
    else:
        if data.assigned_to:
            await staff(session,actor,data.assigned_to)
            if str(data.assigned_to)!=row.assigned_to and 'admin.write' not in await permissions(session,actor):raise HTTPException(403,'Only officers can reassign follow-ups')
            row.assigned_to=str(data.assigned_to)
        for key in ['priority','channel','reminder_minutes']:
            if key in data.model_fields_set:setattr(row,key,getattr(data,key))
        if 'reminder_minutes' in data.model_fields_set:
            row.reminder_state='pending' if row.reminder_minutes is not None else 'disabled'
            row.reminder_delivered_at=None
        if data.due_at:row.due_at=data.due_at;row.reminder_delivered_at=None;row.reminder_state='pending' if row.reminder_minutes is not None else 'disabled'
        if data.title is not None:row.title=data.title
        if data.notes is not None:row.notes=data.notes
    if row.status!='pending':row.reminder_state='cancelled'
    add_event(session,actor,row.company_id,row.contact_id,'follow_up_'+data.action,row.title,{'follow_up_id':row.id,'previous_due_at':before,'due_at':row.due_at.isoformat()})
    svc.audit(session,request,actor,'crm.followup.'+data.action,row)
    await session.commit();return svc.raw(row)

@router.post('/notes',status_code=201)
async def note(data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    await check_company_contact(session,actor,data.get('company_id'),data.get('contact_id'))
    text=str(data.get('notes','')).strip()
    if not 1<=len(text)<=5000:raise HTTPException(422,'Enter notes up to 5000 characters')
    type=data.get('event_type','note')
    if type not in {'note','meeting'}:raise HTTPException(422,'Only notes and recorded meetings are supported here')
    row=add_event(session,actor,data['company_id'],data.get('contact_id'),type,text)
    await session.flush();svc.audit(session,request,actor,'crm.note',row);await session.commit();return svc.raw(row)

async def duplicate_contacts(session,actor,data,exclude=None):
    conditions=[]
    if data.official_email:conditions.append(func.lower(HR.official_email)==data.official_email.lower())
    if data.business_phone:
        # Canonical digits handle spaces and punctuation; shared office numbers remain permitted after review.
        number=''.join(c for c in data.business_phone if c.isdigit())
        column=HR.business_phone
        for token in [' ','-','(',')','+','.']:column=func.replace(column,token,'')
        if number:conditions.append(column==number)
    if not conditions:return []
    statement=select(HR).where(scope(HR,actor),HR.archived_at.is_(None),or_(*conditions))
    if exclude:statement=statement.where(HR.id!=exclude)
    return [{'id':r.id,'full_name':r.full_name,'company_id':r.company_id} for r in (await session.scalars(statement.limit(20))).all()]

class ContactSave(HRInput):
    company_id:UUID|None=None
    existing_person_id:UUID|None=None
    expected_version:int|None=Field(default=None,ge=1)
    acknowledge_duplicates:bool=False

async def save_contact(session,actor,request,data,row=None):
    if data.company_id: await check_company_contact(session,actor,data.company_id,None)
    if data.is_primary and not data.company_id: raise HTTPException(422,'Map a company before choosing its primary HR')
    if row and row.company_id!=(str(data.company_id) if data.company_id else None):raise HTTPException(422,'Move contacts through a reviewed company correction')
    identity=None
    if data.existing_person_id:
        if row:raise HTTPException(422,'Use the reviewed relationship workflow to change identity mappings')
        if 'admin.write' not in await permissions(session,actor):raise HTTPException(403,'Only officers link an existing person during import')
        person=await svc.get(session,HR,str(data.existing_person_id),actor,True)
        identity=person.person_id or person.id
        mapped=await session.scalar(select(HR.id).where(scope(HR,actor),or_(HR.id==identity,HR.person_id==identity),HR.company_id==str(data.company_id),HR.contact_status=='active',HR.archived_at.is_(None)).limit(1))
        if mapped:raise HTTPException(409,'This person already has an active association with this company')
    for email in [data.official_email,data.alternate_email]:
        if email and ('@' not in email or any(c.isspace() for c in email)):raise HTTPException(422,'Enter a valid work email')
    if data.linkedin_url and not data.linkedin_url.startswith('https://'):raise HTTPException(422,'LinkedIn URL must use HTTPS')
    if data.assigned_owner_id:
        await staff(session,actor,data.assigned_owner_id)
    if (row is None or 'assigned_owner_id' in data.model_fields_set) and str(data.assigned_owner_id or '')!=str(getattr(row,'assigned_owner_id',None) or '') and 'admin.write' not in await permissions(session,actor):
        if str(data.assigned_owner_id or actor.id)!=actor.id:raise HTTPException(403,'Only officers can assign another owner')
    changed=row is None or any(key in data.model_fields_set and str(getattr(data,key) or '').casefold()!=str(getattr(row,key) or '').casefold() for key in ['official_email','business_phone'])
    matches=await duplicate_contacts(session,actor,data,row.id if row else None) if changed else []
    if matches and not data.acknowledge_duplicates:raise HTTPException(409,{'message':'Likely duplicate email/mobile. Shared company numbers are allowed after review.','duplicates':matches})
    editing=row is not None
    previous={key:getattr(row,key,None) for key in ['designation','department','official_email','business_phone','reporting_to','contact_status']} if row else {}
    if row:await svc.version(session,row,data.expected_version)
    else:row=HR(institution_id=actor.institution_id,company_id=str(data.company_id) if data.company_id else None,record_version=1);session.add(row)
    if data.is_primary:await session.execute(update(HR).where(scope(HR,actor),HR.company_id==str(data.company_id)).values(is_primary=False))
    for key,value in svc.values(data.model_dump(exclude_unset=editing,exclude={'company_id','existing_person_id','expected_version','acknowledge_duplicates'})).items():setattr(row,key,value)
    if identity:row.person_id=identity
    if editing and any(key in data.model_fields_set and previous.get(key)!=getattr(row,key) for key in ['official_email','business_phone']):
        row.verified_at=None;row.verified_by=None
    if editing and row.contact_status=='inactive':row.is_primary=False
    await session.flush();add_event(session,actor,row.company_id,row.id,'contact_updated' if data.expected_version else 'contact_created','HR contact saved',{'previous':previous,'current':{key:getattr(row,key,None) for key in previous}})
    svc.audit(session,request,actor,'crm.contact.save',row);return row

@router.post('/contacts',status_code=201)
async def create_contact(data:ContactSave,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await save_contact(session,actor,request,data);await session.commit();return svc.raw(row)

@router.patch('/contacts/{id}')
async def patch_contact(id:UUID,data:ContactSave,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await save_contact(session,actor,request,data,await svc.get(session,HR,str(id),actor,True));await session.commit();return svc.raw(row)

@router.post('/{kind}/{id}/archive')
async def archive(kind:Literal['companies','contacts'],id:UUID,request:Request,expected_version:int=Query(...,ge=1),actor=Depends(require('admin.write')),session=Depends(db)):
    row=await svc.get(session,Company if kind=='companies' else HR,str(id),actor,True)
    await svc.version(session,row,expected_version);row.archived_at=now()
    if kind=='companies':row.status='archived'
    else:row.contact_status='inactive'
    add_event(session,actor,row.id if kind=='companies' else row.company_id,None if kind=='companies' else row.id,'archived','Record archived')
    svc.audit(session,request,actor,'crm.archive',row);await session.commit();return {'archived':True}

async def reminder_tick(session):
    due=(FollowUp.due_at-FollowUp.reminder_minutes*literal_column("INTERVAL '1 minute'",type_=Interval())<=now()) if session.bind.dialect.name=='postgresql' else func.julianday(FollowUp.due_at)-FollowUp.reminder_minutes/1440.0<=func.julianday(now())
    rows=(await session.scalars(select(FollowUp).where(FollowUp.status=='pending',FollowUp.reminder_state=='pending',FollowUp.reminder_minutes.is_not(None),due).order_by(FollowUp.due_at).limit(2000).with_for_update(skip_locked=True))).all()
    delivered=0
    for row in rows:
        if row.due_at.replace(tzinfo=timezone.utc)-timedelta(minutes=row.reminder_minutes)<=now():
            row.reminder_state='available_in_app';row.reminder_delivered_at=now();delivered+=1
    await session.commit()
    from ..outreach.watches import tick as outreach_tick
    await outreach_tick(session)
    return delivered

async def reminder_worker():
    while True:
        try:
            async with Session() as session:await reminder_tick(session)
        except asyncio.CancelledError:raise
        except Exception:logging.getLogger('placement').error('CRM reminder scheduler failed; persistent pending reminders will retry')
        await asyncio.sleep(30)

class ViewInput(Strict):
    name:str=Field(min_length=1,max_length=120)
    state:CRMQuery

@router.get('/views/{kind}')
async def views(kind:Literal['companies','contacts'],actor=Depends(require('companies.read')),session=Depends(db)):
    rows=(await session.scalars(select(GridView).where(scope(GridView,actor),GridView.user_id==actor.id,GridView.module=='crm-'+kind).order_by(GridView.name).limit(100))).all()
    return {'items':[{'id':r.id,'name':r.name,'state':r.layout} for r in rows]}

@router.post('/views/{kind}',status_code=201)
async def save_view(kind:Literal['companies','contacts'],data:ViewInput,actor=Depends(require('companies.read')),session=Depends(db)):
    count=await session.scalar(select(func.count()).select_from(GridView).where(scope(GridView,actor),GridView.user_id==actor.id,GridView.module=='crm-'+kind))
    if count>=100:raise HTTPException(422,'Keep up to 100 saved views')
    row=GridView(institution_id=actor.institution_id,user_id=actor.id,module='crm-'+kind,name=data.name,layout=data.state.model_dump(mode='json'),record_version=1)
    session.add(row)
    try:await session.commit()
    except IntegrityError:await session.rollback();raise HTTPException(409,'A view with this name already exists')
    return {'id':row.id,'name':row.name}

@router.patch('/views/{kind}/{id}')
async def rename_view(kind:Literal['companies','contacts'],id:UUID,data:dict,actor=Depends(require('companies.read')),session=Depends(db)):
    row=await svc.get(session,GridView,str(id),actor)
    if row.user_id!=actor.id or row.module!='crm-'+kind:raise HTTPException(404,'View unavailable')
    name=str(data.get('name','')).strip()
    if not 1<=len(name)<=120:raise HTTPException(422,'Enter a view name up to 120 characters')
    row.name=name
    try:await session.commit()
    except IntegrityError:await session.rollback();raise HTTPException(409,'View name already exists')
    return {'id':row.id,'name':row.name}

@router.delete('/views/{kind}/{id}')
async def delete_view(kind:Literal['companies','contacts'],id:UUID,actor=Depends(require('companies.read')),session=Depends(db)):
    row=await svc.get(session,GridView,str(id),actor)
    if row.user_id!=actor.id or row.module!='crm-'+kind:raise HTTPException(404,'View unavailable')
    await session.delete(row);await session.commit();return {'deleted':True}

class CRMExport(Strict):
    query:CRMQuery=Field(default_factory=CRMQuery)
    ids:list[UUID]|None=Field(default=None,max_length=5000)
    format:Literal['csv','xlsx']='xlsx'
    columns:list[str]|None=Field(default=None,min_length=1,max_length=20)

@router.post('/{kind}/export')
async def export(kind:Literal['companies','contacts'],data:CRMExport,request:Request,actor=Depends(require('reports.read')),session=Depends(db)):
    if 'companies.read' not in await permissions(session,actor):raise HTTPException(403,'Internal CRM access required')
    statement,sort=await directory_query(session,actor,data.query,kind)
    model=Company if kind=='companies' else HR
    if data.ids is not None:
        if not data.ids:raise HTTPException(422,'Select at least one record')
        statement,sort=await directory_query(session,actor,CRMQuery(contact_status='',verified_only=data.query.verified_only),kind)
        statement=statement.where(model.id.in_([str(id) for id in data.ids]))
    rows=(await session.execute(statement.order_by(sort).limit(10001))).all()
    if data.ids is not None and len(rows)!=len(set(map(str,data.ids))):raise HTTPException(404,'One or more selected records are unavailable in this college')
    if len(rows)>10000:raise HTTPException(422,'Export up to 10,000 records; refine filters')
    if kind=='contacts' and any((r[0].data or {}).get('discovery_provider')=='apollo' for r in rows):raise HTTPException(403,'Apollo-sourced contact export is disabled under the configured license policy')
    columns=['name','website','industry','headquarters','status','hiring_status','company_size','tags'] if kind=='companies' else ['full_name','company_name','designation','department','official_email','alternate_email','business_phone','office_phone','extension','office_location','contact_status','preferred_channel','tags']
    allowed=set(columns)|({'verified_at','person_id','responsibilities'} if kind=='contacts' else set())
    if data.columns is not None:
        if set(data.columns)-allowed or len(set(data.columns))!=len(data.columns):raise HTTPException(422,'Choose unique authorized export columns')
        columns=data.columns
    values=[]
    for row in rows:
        record=svc.raw(row[0])
        if kind=='contacts':record['company_name']=row[3]
        def safe(value):
            text='' if value is None else str(value)
            return "'"+text if text.lstrip().startswith(('=','+','-','@')) or text.startswith(('\t','\r')) else text
        values.append([safe(record.get(col)) for col in columns])
    if data.format=='csv':
        output=io.StringIO();writer=csv.writer(output);writer.writerows([columns,*values]);content=output.getvalue().encode('utf-8-sig');mime='text/csv'
    else:
        from openpyxl import Workbook
        book=Workbook();page=book.active;page.title=kind.title();page.append(columns)
        for row in values:page.append(row)
        page.freeze_panes='B2';page.auto_filter.ref=page.dimensions
        for col in page.columns:page.column_dimensions[col[0].column_letter].width=28
        output=io.BytesIO();book.save(output);content=output.getvalue();mime='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    from ..models import Audit
    session.add(Audit(institution_id=actor.institution_id,actor_id=actor.id,action='crm.export',entity=kind,entity_id=str(__import__('uuid').uuid4()),correlation_id=request.state.correlation_id,summary={'count':len(rows),'fields':columns,'verified_only':data.query.verified_only,'query':data.query.model_dump(mode='json')}))
    await session.commit();return await storage_generated(Response(content,media_type=mime,headers={'Content-Disposition':f'attachment; filename="career-hub-{kind}.{data.format}"'}), actor, 'crm')

@router.get('/{kind}/import/template')
async def import_template(kind:Literal['companies','contacts'],format:Literal['csv','xlsx']='csv',actor=Depends(require('companies.write'))):
    from ..import_templates import template_response,field_guide
    model=CompanyInput if kind=='companies' else HRInput
    fields=list(model.model_fields)
    if kind=='contacts':fields=['company_id','existing_person_id',*fields]
    guide=field_guide(model,fields)
    if kind=='contacts':guide[0]=['company_id','Optional','Company ID or exact name','Use an existing company ID or its unique exact company name.']
    return template_response(kind+'-template',fields,format,sheet_name=kind.title(),guide=guide,notes=['Maximum 500 rows and 2 MB. Download a new template when changing the import module.'])

async def apply_import(session,actor,request,kind,rows,ack=False):
    from .router import save_company
    errors=[];warnings=[];created=[]
    for number,values in enumerate(rows,2):
        try:
            async with session.begin_nested():
                if kind=='companies':
                    row=await save_company(session,actor,request,CompanyInput.model_validate(values))
                else:
                    values=dict(values)
                    company_value=str(values.get('company_id') or '')
                    if not company_value: values.pop('company_id',None)
                    try:UUID(company_value) if company_value else None
                    except ValueError:
                        matches=list((await session.scalars(select(Company.id).where(scope(Company,actor),func.lower(Company.name)==company_value.lower(),Company.status!='archived'))).all())
                        if len(matches)!=1:raise HTTPException(422,'company_id must match one company ID or exact company name')
                        values['company_id']=matches[0]
                    data=ContactSave.model_validate({**values,'acknowledge_duplicates':ack})
                    found=await duplicate_contacts(session,actor,data)
                    if found:warnings.append({'row':number,'matches':found,'message':'Likely duplicate email/mobile; confirm legitimate shared contact details'})
                    row=await save_contact(session,actor,request,data.model_copy(update={'acknowledge_duplicates':True}))
                created.append({'row':number,'name':getattr(row,'name',getattr(row,'full_name',''))})
        except (HTTPException,ValueError,IntegrityError) as error:
            errors.append({'row':number,'message':str(error.detail) if isinstance(error,HTTPException) else 'Invalid fields, duplicate identifiers or reference'})
    return {'errors':errors,'warnings':warnings,'preview':created,'created':len(created)}

def crm_column_contract(kind, source, mapping='{}'):
    from ..import_templates import column_contract
    aliases={'company_name':'name' if kind=='companies' else 'company_id','company':'company_id',
        'hr_name':'full_name','hr_contact_name':'full_name','name':'name' if kind=='companies' else 'full_name',
        'work_email':'official_email','email':'contact_email' if kind=='companies' else 'official_email',
        'mobile':'contact_phone' if kind=='companies' else 'business_phone','city':'city' if kind=='companies' else 'office_location'}
    return column_contract(source,CompanyInput if kind=='companies' else HRInput,
        extra=['company_id','existing_person_id'] if kind=='contacts' else [],aliases=aliases,mapping=mapping)


@router.post('/{kind}/import/columns')
async def import_columns(kind:Literal['companies','contacts'],file:UploadFile=File(...),actor=Depends(require('companies.write'))):
    from ..lifecycle.imports import read_rows
    return crm_column_contract(kind,await read_rows(file,keep_empty=True))


@router.post('/{kind}/import/preview')
async def import_preview(kind:Literal['companies','contacts'],request:Request,file:UploadFile=File(...),mapping:str=Form('{}'),actor=Depends(require('companies.write')),session=Depends(db)):
    from ..lifecycle.imports import read_rows
    from ..import_templates import mapped_rows
    source=await read_rows(file,keep_empty=True)
    contract=crm_column_contract(kind,source,mapping)
    rows=mapped_rows(source,contract)
    savepoint=await session.begin_nested()
    try:result=await apply_import(session,actor,request,kind,rows)
    finally:await savepoint.rollback()
    token=GridToken(institution_id=actor.institution_id,user_id=actor.id,module='crm-'+kind,kind='import',payload={'rows':rows},fingerprint=hashlib.sha256(json.dumps(rows,default=str,sort_keys=True).encode()).hexdigest(),expires_at=now()+timedelta(minutes=30))
    session.add(token);await session.commit();return {'id':token.id,**result,**contract,'expires_at':token.expires_at}

@router.post('/{kind}/import/confirm')
async def import_confirm(kind:Literal['companies','contacts'],data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    token=await svc.get(session,GridToken,data.get('id'),actor,True)
    if token.user_id!=actor.id or token.module!='crm-'+kind or token.kind!='import':raise HTTPException(404,'Import unavailable')
    if token.used:return {'status':'completed','created':len(token.payload['rows'])}
    if token.expires_at.replace(tzinfo=timezone.utc)<now():raise HTTPException(409,'Preview expired; upload again')
    savepoint=await session.begin_nested()
    result=await apply_import(session,actor,request,kind,token.payload['rows'],data.get('acknowledge_duplicates') is True)
    if result['errors'] or (result['warnings'] and data.get('acknowledge_duplicates') is not True):
        await savepoint.rollback();return {'status':'review_required',**result,'created':0}
    await savepoint.commit();token.used=True;await session.commit();return {'status':'completed',**result}


class OnboardingContact(HRInput):
    id: UUID | None = None
    expected_version: int | None = Field(default=None, ge=1)
    acknowledge_duplicates: bool = False

class OnboardingInput(Strict):
    company: CompanyInput
    company_id: UUID | None = None
    expected_version: int | None = Field(default=None, ge=1)
    contacts: list[OnboardingContact] = Field(default_factory=list, max_length=100)
    request_key: str = Field(min_length=8, max_length=100)

@router.post('/onboarding')
async def onboarding(data:OnboardingInput, request:Request, actor=Depends(require('companies.write')), session=Depends(db)):
    from .router import save_company
    # Serialize a user's retries before checking their durable request receipt.
    await session.execute(select(User.id).where(User.id==actor.id).with_for_update())
    digest=hashlib.sha256(data.model_dump_json().encode()).hexdigest()
    receipt=await session.scalar(select(GridToken).where(scope(GridToken,actor),GridToken.user_id==actor.id,GridToken.module=='crm-onboarding',GridToken.kind=='receipt',GridToken.payload['request_key'].as_string()==data.request_key))
    if receipt:
        if receipt.fingerprint!=digest:raise HTTPException(409,'This request key was already used for different onboarding details')
        return receipt.payload['result']
    if sum(c.is_primary for c in data.contacts)>1:raise HTTPException(422,'Choose only one primary HR contact')
    ids=[str(c.id) for c in data.contacts if c.id]
    if len(ids)!=len(set(ids)):raise HTTPException(422,'An HR contact can appear only once')
    row=await svc.get(session,Company,str(data.company_id),actor,True) if data.company_id else None
    try:
        company=await save_company(session,actor,request,data.company,row,data.expected_version)
        contacts=[]
        for index,contact in enumerate(data.contacts):
            existing=await svc.get(session,HR,str(contact.id),actor,True) if contact.id else None
            values=contact.model_dump(exclude_unset=True,exclude={'id'})
            values['company_id']=company.id
            try:
                saved=await save_contact(session,actor,request,ContactSave.model_validate(values),existing)
            except HTTPException as error:
                detail=error.detail if isinstance(error.detail,dict) else {'message':error.detail}
                raise HTTPException(error.status_code,{**detail,'contact_index':index}) from error
            contacts.append(svc.raw(saved))
        result=svc.jsonable({'company':svc.raw(company) if company else None,'contacts':contacts})
        session.add(GridToken(institution_id=actor.institution_id,user_id=actor.id,module='crm-onboarding',kind='receipt',payload={'request_key':data.request_key,'result':result},fingerprint=digest,expires_at=now()+timedelta(days=30)))
        await session.commit()
        return result
    except Exception:
        await session.rollback()
        raise

class OnboardingDraft(Strict):
    request_key: str | None = Field(default=None,min_length=8,max_length=100)
    company_version: int | None = Field(default=None,ge=1)
    company: dict = Field(default_factory=dict)
    contacts: list[dict] = Field(default_factory=list,max_length=100)
    expected_version: int | None = Field(default=None,ge=1)

@router.get('/onboarding/drafts/{key}')
async def onboarding_draft(key:str,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await session.scalar(select(GridView).where(scope(GridView,actor),GridView.user_id==actor.id,GridView.module=='crm-onboarding',GridView.name==key))
    return {'draft':row.layout if row else None,'record_version':row.record_version if row else None}

@router.put('/onboarding/drafts/{key}')
async def save_onboarding_draft(key:str,data:OnboardingDraft,actor=Depends(require('companies.write')),session=Depends(db)):
    if len(key)>100 or len(json.dumps(data.model_dump()))>200000:raise HTTPException(422,'Draft is too large')
    await session.execute(select(User.id).where(User.id==actor.id).with_for_update())
    row=await session.scalar(select(GridView).where(scope(GridView,actor),GridView.user_id==actor.id,GridView.module=='crm-onboarding',GridView.name==key).with_for_update())
    if row:await svc.version(session,row,data.expected_version)
    else:
        row=GridView(institution_id=actor.institution_id,user_id=actor.id,module='crm-onboarding',name=key,shared=False,record_version=1)
        session.add(row)
    row.layout=data.model_dump(exclude={'expected_version'})
    await session.commit()
    return {'record_version':row.record_version}

@router.delete('/onboarding/drafts/{key}')
async def delete_onboarding_draft(key:str,expected_version:int=Query(...,ge=1),actor=Depends(require('companies.write')),session=Depends(db)):
    row=await session.scalar(select(GridView).where(scope(GridView,actor),GridView.user_id==actor.id,GridView.module=='crm-onboarding',GridView.name==key))
    if row:
        if row.record_version!=expected_version:raise HTTPException(409,'Draft changed in another window; the newer draft was kept')
        await session.delete(row)
    await session.commit()
    return {'deleted':True}

@router.get('/company-options')
async def company_options(q:str=Query('',max_length=200),page:int=Query(1,ge=1),size:int=Query(30,ge=1,le=100),actor=Depends(require('companies.read')),session=Depends(db)):
    query=select(Company).where(scope(Company,actor),Company.archived_at.is_(None),Company.status!='archived')
    if q.strip():query=query.where(Company.name.ilike('%'+q.strip()+'%'))
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    rows=(await session.scalars(query.order_by(Company.name,Company.id).offset((page-1)*size).limit(size))).all()
    return {'items':[{'id':r.id,'name':r.name} for r in rows],'total':total,'page':page}
