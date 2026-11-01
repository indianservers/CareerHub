"""Reviewed drive templates and registration-window changes."""
from uuid import UUID, uuid4
from datetime import datetime, timedelta, timezone
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import Field
from sqlalchemy import select, update
from ..core import db
from ..models import now
from ..security import require
from ..student360.schemas import Strict
from ..student360 import service as students
from ..student360.placement_models import InterviewRound
from .models import Drive, DriveEvent, DriveStatusEvent, JobRole, JobOpening, RuleSet, CalendarEvent
from .schemas import DriveInput, JobInput
from . import service as svc

router=APIRouter(prefix='/api/v1/operations',tags=['Reviewed drive lifecycle'])

class CloneInput(Strict):
    expected_version:int=Field(ge=1)
    reason:str=Field(min_length=3,max_length=2000)
    drive:DriveInput

@router.post('/drives/{id}/clone',status_code=201)
async def clone_drive(id:UUID,data:CloneInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    source=await svc.get(session,Drive,str(id),actor,True)
    if (source.record_version or 1)!=data.expected_version:raise HTTPException(409,'Template changed; reload before duplicating')
    values=svc.values(data.drive.model_dump())
    if data.drive.application_end<=now() or data.drive.scheduled_at<=now():raise HTTPException(422,'New drive registration and schedule must be in the future')
    await svc.links(session,actor,values,values['company_id'])
    company=await svc.get(session,svc.Company,values['company_id'],actor)
    if company.status=='archived':raise HTTPException(409,'Archived companies cannot recruit')
    roles=(await session.scalars(select(JobRole).where(JobRole.drive_id==source.id,JobRole.institution_id==actor.institution_id))).all()
    if not roles:raise HTTPException(422,'Template has no roles')
    row=Drive(institution_id=actor.institution_id,created_by=actor.id,updated_by=actor.id,status='draft',record_version=1,**values)
    session.add(row);await session.flush()
    from .router import save_job
    for old_role in roles:
        opening=await svc.get(session,JobOpening,old_role.job_opening_id,actor)
        rule=await svc.latest_rule(session,actor,old_role.id)
        job_values={**svc.raw(opening),**(opening.requirements or {}),'company_id':row.company_id,
            'job_code':opening.job_code[:42]+'-T-'+uuid4().hex[:8], 'status':'draft','application_deadline':data.drive.application_end,
            'hr_contact_ids':[row.hr_contact_id] if row.hr_contact_id else []}
        from .models import JobLocation
        job_values['locations']=list((await session.scalars(select(JobLocation.city).where(JobLocation.job_opening_id==opening.id,JobLocation.institution_id==actor.institution_id))).all())
        job=await save_job(session,actor,JobInput.model_validate({k:v for k,v in job_values.items() if k in JobInput.model_fields}),request)
        role=JobRole(institution_id=actor.institution_id,drive_id=row.id,job_opening_id=job.id,title=old_role.title,annual_ctc=job.fixed_compensation+job.variable_compensation,location=old_role.location)
        session.add(role);await session.flush()
        ruleset=RuleSet(institution_id=actor.institution_id,name=role.title+' criteria',company_id=row.company_id,job_role_id=role.id,created_by=actor.id)
        session.add(ruleset);await session.flush();await svc.save_rule(session,actor,ruleset,rule.expression)
        rounds=(await session.scalars(select(InterviewRound).where(InterviewRound.job_role_id==old_role.id,InterviewRound.institution_id==actor.institution_id))).all()
        for old in rounds:
            copied={column.key:getattr(old,column.key) for column in InterviewRound.__table__.columns if column.key not in {'id','institution_id','job_role_id','created_at','updated_at'}}
            session.add(InterviewRound(institution_id=actor.institution_id,job_role_id=role.id,**copied))
    session.add(DriveEvent(institution_id=actor.institution_id,drive_id=row.id,actor_id=actor.id,event_type='template_cloned',detail={'source_drive_id':source.id,'source_version':source.record_version,'reason':data.reason,'roles':len(roles)}))
    svc.audit(session,request,actor,'drive.clone',row,{'source':source.id,'reason':data.reason})
    await session.commit();return svc.raw(row)

class WindowInput(Strict):
    expected_version:int=Field(ge=1)
    application_end:datetime
    reason:str=Field(min_length=3,max_length=2000)

@router.post('/drives/{id}/registration-window')
async def registration_window(id:UUID,data:WindowInput,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    row=await svc.get(session,Drive,str(id),actor,True)
    if row.status not in {'draft','scheduled','approved','published','applications_open','applications_closed','postponed'}:raise HTTPException(409,'This drive registration window cannot change')
    if data.application_end.tzinfo is None or data.application_end<=now() or data.application_end<=row.application_start.replace(tzinfo=timezone.utc):raise HTTPException(422,'Choose a future deadline after registration starts')
    if data.application_end>row.scheduled_at.replace(tzinfo=timezone.utc):raise HTTPException(422,'Registration must end before the drive begins; reschedule the drive first')
    await svc.version(session,row,data.expected_version)
    old=row.application_end;row.application_end=data.application_end
    roles=(await session.scalars(select(JobRole).where(JobRole.drive_id==row.id,JobRole.institution_id==actor.institution_id))).all()
    for role in roles:
        job=await svc.get(session,JobOpening,role.job_opening_id,actor,True)
        # An opening shared with another drive must be reviewed there rather than silently changed.
        shared=await session.scalar(select(JobRole.id).where(JobRole.job_opening_id==job.id,JobRole.drive_id!=row.id).limit(1))
        if shared and job.application_deadline.replace(tzinfo=timezone.utc)<data.application_end:raise HTTPException(409,'A shared job deadline must be updated through a new job version')
        if not shared:job.application_deadline=data.application_end;job.record_version+=1
    await session.execute(update(CalendarEvent).where(CalendarEvent.institution_id==actor.institution_id,CalendarEvent.drive_id==row.id,CalendarEvent.event_type=='application_deadline').values(starts_at=data.application_end,ends_at=data.application_end+timedelta(minutes=1)))
    session.add(DriveEvent(institution_id=actor.institution_id,drive_id=row.id,actor_id=actor.id,event_type='registration_window_changed',detail={'previous':old.isoformat(),'current':data.application_end.isoformat(),'reason':data.reason}))
    from ..lifecycle.service import notify
    notify(session,actor,'drive.deadline_changed',row,{'drive_id':row.id,'audience':'eligible_and_applicants','reason':data.reason,'application_end':data.application_end.isoformat()})
    svc.audit(session,request,actor,'drive.registration_window',row,{'reason':data.reason})
    await session.commit();return svc.raw(row)
