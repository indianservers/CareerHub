from datetime import datetime,timedelta,timezone
from uuid import UUID
from fastapi import APIRouter,Depends,HTTPException,Request,Query
from sqlalchemy import select,func
from ..core import db
from ..models import now
from ..security import require
from .models import CalendarEvent,CalendarResource,RescheduleProposal,DriveEvent,Drive,HR
from .schemas import CalendarInput
from . import service as svc
from ..student360.placement_models import Interview,Offer,Application,JobRole
from ..models import Student

router=APIRouter(prefix='/api/v1/operations',tags=['Recruitment calendar'])


@router.post('/calendar/resources',status_code=201)
async def resource(data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    if not data.get('name')or set(data)-{'name','kind','capacity'}:raise HTTPException(422,'Resource name, kind and optional capacity expected')
    if data.get('capacity')is not None and (not isinstance(data['capacity'],int)or data['capacity']<1):raise HTTPException(422,'Resource capacity must be positive')
    row=CalendarResource(institution_id=actor.institution_id,**data);session.add(row);await session.flush();svc.audit(session,request,actor,'calendar.resource',row);await session.commit();return svc.raw(row)


@router.get('/calendar')
async def events(date_from:datetime|None=None,date_to:datetime|None=None,company_id:str|None=None,department_id:str|None=None,student_id:str|None=None,status:str='',event_type:str='',hr_contact_id:str|None=None,q:str=Query('',max_length=200),page:int=Query(1,ge=1),size:int=Query(1000,ge=1,le=1000),actor=Depends(require('companies.read')),session=Depends(db)):
    if date_from and not date_from.tzinfo or date_to and not date_to.tzinfo:raise HTTPException(422,'Calendar filters require timezone offsets')
    query=select(CalendarEvent).outerjoin(Drive,Drive.id==CalendarEvent.drive_id).where(CalendarEvent.institution_id==actor.institution_id)
    if date_from:query=query.where(CalendarEvent.ends_at>date_from)
    if date_to:query=query.where(CalendarEvent.starts_at<date_to)
    if company_id:query=query.where(func.coalesce(CalendarEvent.company_id,Drive.company_id)==svc.student_svc.valid_id(company_id))
    if status:query=query.where(CalendarEvent.status==status)
    if event_type:query=query.where(CalendarEvent.event_type==event_type)
    if q:query=query.where(CalendarEvent.title.ilike('%'+q+'%'))
    if hr_contact_id:query=query.where(CalendarEvent.hr_contact_id==svc.student_svc.valid_id(hr_contact_id))
    if student_id:query=query.where(select(Interview.id).where(Interview.calendar_event_id==CalendarEvent.id,Interview.student_id==svc.student_svc.valid_id(student_id),Interview.institution_id==actor.institution_id).exists())
    rows=(await session.scalars(query.order_by(CalendarEvent.starts_at))).all()
    if department_id:rows=[row for row in rows if department_id in row.department_ids]
    items=[svc.raw(row)for row in rows]
    drive_ids={row.drive_id for row in rows if row.drive_id}
    drives={row.id:row for row in(await session.scalars(select(Drive).where(Drive.institution_id==actor.institution_id,Drive.id.in_(drive_ids)))).all()}
    for item in items:
        drive=drives.get(item.get('drive_id'))
        if drive:
            item['company_id']=item.get('company_id') or drive.company_id
            item['hr_contact_id']=item.get('hr_contact_id') or drive.hr_contact_id
    # Milestones derive from authoritative records and are edited through their source workflow.
    for event_kind,column in [('application_deadline',Drive.application_end),('offer_deadline',Offer.acceptance_deadline),('joining_date',Offer.joining_date)]:
        if event_type and event_type!=event_kind:continue
        if event_kind=='application_deadline':
            source=select(Drive.id,Drive.id.label('drive_id'),Drive.title,column.label('stamp'),Drive.status).where(Drive.institution_id==actor.institution_id,Drive.status.not_in(['draft','cancelled','archived']),column.is_not(None))
            if company_id:source=source.where(Drive.company_id==company_id)
            if hr_contact_id:source=source.where(Drive.hr_contact_id==hr_contact_id)
            if student_id or department_id:
                students=select(Student.id).where(Student.institution_id==actor.institution_id)
                if student_id:students=students.where(Student.id==student_id)
                if department_id:students=students.where(Student.department_id==department_id)
                source=source.where(Drive.id.in_(select(JobRole.drive_id).join(Application,Application.job_role_id==JobRole.id).where(Application.student_id.in_(students),Application.institution_id==actor.institution_id)))
        else:
            source=select(Offer.id,Drive.id.label('drive_id'),Drive.title,column.label('stamp'),Offer.status).join(Application,Application.id==Offer.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Student,Student.id==Offer.student_id).where(Offer.institution_id==actor.institution_id,Offer.status.in_(['released','viewed','accepted','joined']),column.is_not(None))
            if event_kind=='joining_date':source=source.where(Offer.status.in_(['accepted','joined']))
            if company_id:source=source.where(Drive.company_id==company_id)
            if hr_contact_id:source=source.where(Drive.hr_contact_id==hr_contact_id)
            if student_id:source=source.where(Offer.student_id==student_id)
            if department_id:source=source.where(Student.department_id==department_id)
        if q:source=source.where(Drive.title.ilike('%'+q+'%'))
        if date_from:source=source.where(func.date(column)>=date_from.date())
        if date_to:source=source.where(func.date(column)<=date_to.date())
        if status:source=source.where((Drive.status if event_kind=='application_deadline'else Offer.status)==status)
        for row in(await session.execute(source.order_by(column))).mappings():
            stamp=row['stamp']
            if not isinstance(stamp,datetime):stamp=datetime.combine(stamp,datetime.min.time(),tzinfo=timezone.utc)
            elif stamp.tzinfo is None:stamp=stamp.replace(tzinfo=timezone.utc)
            items.append({'id':event_kind+':'+row['id'],'drive_id':row['drive_id'],'title':row['title']+' · '+event_kind.replace('_',' '),'event_type':event_kind,'starts_at':stamp,'ends_at':stamp+timedelta(minutes=1),'status':row['status'],'read_only':True,'source_id':row['id']})
    # Apply exact half-open overlap to derived milestones too.
    for item in items:
        for key in ['starts_at', 'ends_at']:
            stamp = item[key]
            item[key] = stamp.replace(tzinfo=timezone.utc) if stamp.tzinfo is None else stamp.astimezone(timezone.utc)
    items = [item for item in items if (not date_from or item['ends_at'] > date_from) and (not date_to or item['starts_at'] < date_to)]
    from .calendar_workspace import CalendarDetail
    details = (await session.scalars(select(CalendarDetail).where(CalendarDetail.institution_id == actor.institution_id, CalendarDetail.event_id.in_([item['id'] for item in items if not item.get('read_only')])))).all()
    detail_map = {row.event_id: {**row.data, 'detail_version': row.record_version} for row in details}
    for item in items:
        item['planning'] = detail_map.get(item['id'], {})
    items.sort(key=lambda item:(item['starts_at'].astimezone(timezone.utc),item['id']))
    return {'items':items[(page-1)*size:page*size],'total':len(items),'page':page,'truncated':len(items)>page*size,'limit_notice':'Narrow the calendar date range if more records remain.'}


@router.post('/calendar',status_code=201)
async def create_event(data:CalendarInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    values=svc.values(data.model_dump());drive=await svc.get(session,Drive,values['drive_id'],actor)
    await svc.lock_calendar(session,actor);await svc.validate_event(session,actor,values,drive)
    collisions=await svc.conflicts(session,actor,values['starts_at'],values['ends_at'],values['resource_ids'],values.get('coordinator_id'),drive_id=drive.id,hr_contact_id=values.get('hr_contact_id'))
    from .calendar_workspace import planning_conflicts
    collisions = [svc.raw(row) for row in collisions] + await planning_conflicts(session,actor,values['starts_at'],values['ends_at'],values['resource_ids'],values.get('coordinator_id'),values.get('department_ids'))
    if collisions:raise HTTPException(409,{'message':'Venue, resource or coordinator conflict','conflicts':collisions})
    expected=values.pop('expected_attendees',0)
    row=CalendarEvent(institution_id=actor.institution_id,participants={'expected_attendees':expected},**values);session.add(row);await session.flush()
    session.add(DriveEvent(institution_id=actor.institution_id,drive_id=drive.id,actor_id=actor.id,event_type='calendar_created',detail={'event_id':row.id,'starts_at':row.starts_at.isoformat()}))
    svc.audit(session,request,actor,'calendar.create',row);await session.commit();return svc.raw(row)


@router.post('/calendar/{id}/reschedule-preview')
async def reschedule_preview(id:UUID,data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.get(session,CalendarEvent,str(id),actor)
    if row.opportunity_id:raise HTTPException(409,'Reschedule internal outreach meetings from their opportunity workspace')
    try:
        starts=datetime.fromisoformat(data['starts_at'].replace('Z','+00:00'));ends=datetime.fromisoformat(data['ends_at'].replace('Z','+00:00'))
        if starts.tzinfo is None or ends.tzinfo is None or ends<=starts:raise ValueError()
    except(KeyError,ValueError,TypeError):raise HTTPException(422,'Provide ordered ISO timestamps with offsets')
    collisions=await svc.conflicts(session,actor,starts,ends,row.resource_ids,row.coordinator_id,row.id,row.drive_id)
    linked=await session.scalar(select(Interview).where(Interview.calendar_event_id==row.id,Interview.institution_id==actor.institution_id))
    linked_student=None
    if linked:
        from ..lifecycle.bulk import reschedule as move_interview
        if ends-starts!=linked.ends_at-linked.scheduled_at:raise HTTPException(422,'Interview duration is defined by its round')
        linked_student=linked.student_id
        savepoint=await session.begin_nested()
        try:await move_interview(session,actor,{'interview_id':linked.id,'starts_at':starts.isoformat(),'expected_version':linked.record_version},row.drive_id,request)
        finally:await savepoint.rollback()
        await session.refresh(row);collisions=[]
    from .calendar_workspace import planning_conflicts
    planning = await planning_conflicts(session,actor,starts,ends,row.resource_ids,row.coordinator_id,row.department_ids,row.id)
    drive=await svc.get(session,Drive,row.drive_id,actor)
    proposal=RescheduleProposal(institution_id=actor.institution_id,event_id=row.id,actor_id=actor.id,expected_version=row.record_version,starts_at=starts,ends_at=ends,expires_at=now()+timedelta(minutes=5))
    session.add(proposal);await session.flush()
    contact_id=row.hr_contact_id or drive.hr_contact_id
    contact=await svc.get(session,HR,contact_id,actor)if contact_id else None
    result={'proposal_id':proposal.id,'expected_version':row.record_version,'starts_at':starts,'ends_at':ends,'conflicts':[svc.raw(item)for item in collisions] + planning,
        'affected_students':[student for student in await svc.affected(session,actor,row.drive_id)if not linked_student or student['id']==linked_student],'hr_contacts':[{'name':contact.full_name,'email':contact.official_email}]if contact else [],'notifications_sent':False,'expires_at':proposal.expires_at}
    await session.commit();return result


@router.post('/calendar/{id}/reschedule')
async def reschedule(id:UUID,data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    await svc.lock_calendar(session,actor)
    proposal=await svc.get(session,RescheduleProposal,data.get('proposal_id'),actor,True)
    if proposal.actor_id!=actor.id or proposal.event_id!=str(id):raise HTTPException(404,'Reschedule proposal not found')
    if proposal.used or proposal.expires_at.replace(tzinfo=timezone.utc)<now():raise HTTPException(409,'Proposal expired or already used; preview again')
    row=await svc.get(session,CalendarEvent,str(id),actor)
    if row.opportunity_id:raise HTTPException(409,'Reschedule internal outreach meetings from their opportunity workspace')
    from .calendar_workspace import planning_conflicts
    planning = await planning_conflicts(session,actor,proposal.starts_at,proposal.ends_at,row.resource_ids,row.coordinator_id,row.department_ids,row.id)
    if planning:raise HTTPException(409,{'message':'Planning constraints changed; preview again','conflicts':planning})
    linked=await session.scalar(select(Interview).where(Interview.calendar_event_id==row.id,Interview.institution_id==actor.institution_id))
    if linked:
        from ..lifecycle.bulk import reschedule as move_interview
        if row.record_version!=proposal.expected_version:raise HTTPException(409,'Calendar changed after preview')
        await move_interview(session,actor,{'interview_id':linked.id,'starts_at':proposal.starts_at.isoformat(),'expected_version':linked.record_version},row.drive_id,request)
        proposal.used=True;await session.commit();return {**svc.raw(row),'notifications_sent':False}
    drive=await svc.get(session,Drive,row.drive_id,actor)
    await svc.validate_event(session,actor,{'resource_ids':row.resource_ids,'department_ids':row.department_ids},drive)
    collisions=await svc.conflicts(session,actor,proposal.starts_at,proposal.ends_at,row.resource_ids,row.coordinator_id,row.id,row.drive_id)
    if collisions:raise HTTPException(409,{'message':'Schedule conflict; preview again','conflicts':[svc.raw(item)for item in collisions]})
    before={'starts_at':row.starts_at.isoformat(),'ends_at':row.ends_at.isoformat()}
    await svc.version(session,row,proposal.expected_version)
    row.starts_at,row.ends_at=proposal.starts_at,proposal.ends_at;proposal.used=True
    from ..lifecycle.service import notify
    notify(session,actor,'calendar.rescheduled',row,{'drive_id':row.drive_id,'audience':'applicants'})
    session.add(DriveEvent(institution_id=actor.institution_id,drive_id=row.drive_id,actor_id=actor.id,event_type='rescheduled',detail={'before':before,'after':{'starts_at':row.starts_at.isoformat(),'ends_at':row.ends_at.isoformat()},'event_id':row.id}))
    svc.audit(session,request,actor,'calendar.reschedule',row,{'before':before,'notifications_sent':False});await session.commit();return {**svc.raw(row),'notifications_sent':False}
