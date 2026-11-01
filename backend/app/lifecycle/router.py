from ..student360.contact_summary import enrich as enrich_student_contacts
import hashlib, secrets
from datetime import timedelta, timezone
from pathlib import Path
from uuid import UUID
import jwt
from fastapi import APIRouter, Depends, HTTPException, Request, Query, UploadFile, File, Form
from fastapi.responses import FileResponse
from sqlalchemy import select, func, or_
from ..core import db, settings
from ..security import current, require, permissions
from ..models import Student, Company, now
from ..operations import service as ops
from ..operations.models import JobOpening, CalendarEvent, CalendarResource, DriveEvent
from ..student360.placement_models import Application, ApplicationStatusEvent, InterviewRound, Interview, Attendance, Offer, OfferDecision, JobRole, Drive
from ..student360.documents import store
from .models import *
from .schemas import *
from . import service as svc

router=APIRouter(prefix='/api/v1/lifecycle',tags=['Recruitment lifecycle'])

async def page_rows(session,query,page,size):
    total=await session.scalar(select(func.count()).select_from(query.order_by(None).subquery()))
    return (await session.execute(query.offset((page-1)*size).limit(size))).all(),total

@router.get('/catalog')
async def catalog(actor=Depends(current),session=Depends(db)):
    staff='companies.read' in await permissions(session,actor)
    if not staff: return {'staff':False,'officer':False,'drives':[],'rounds':[],'applications':[]}
    drives=(await session.scalars(select(Drive).where(Drive.institution_id==actor.institution_id,Drive.status.not_in(['archived','cancelled'])).order_by(Drive.created_at.desc()).limit(200))).all()
    rounds=(await session.execute(select(InterviewRound,JobRole.drive_id).join(JobRole,JobRole.id==InterviewRound.job_role_id).where(InterviewRound.institution_id==actor.institution_id).order_by(InterviewRound.sequence).limit(1000))).all()
    roles=(await session.execute(select(JobRole,Drive.title).join(Drive,Drive.id==JobRole.drive_id).where(JobRole.institution_id==actor.institution_id,Drive.status.not_in(['cancelled','archived'])).limit(1000))).all()
    return {'staff':True,'officer':'admin.write' in await permissions(session,actor),'drives':[ops.raw(row)for row in drives],'rounds':[{**ops.raw(row),'drive_id':drive_id}for row,drive_id in rounds],'job_roles':[{**ops.raw(row),'drive_title':title}for row,title in roles],'application_states':svc.APPLICATION_TRANSITIONS,'attendance_states':['present','absent','late','rescheduled','excused','not_marked']}

@router.get('/rounds')
async def rounds(drive_id:UUID|None=None,job_role_id:UUID|None=None,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.read')),session=Depends(db)):
    query=select(InterviewRound,JobRole.title,Drive.title).join(JobRole,JobRole.id==InterviewRound.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(InterviewRound.institution_id==actor.institution_id)
    if drive_id:query=query.where(Drive.id==str(drive_id))
    if job_role_id:query=query.where(JobRole.id==str(job_role_id))
    rows,total=await page_rows(session,query.order_by(Drive.created_at.desc(),InterviewRound.sequence),page,size)
    return {'items':[{**ops.raw(row),'job_title':role,'drive_title':drive}for row,role,drive in rows],'total':total,'page':page}

@router.post('/rounds',status_code=201)
async def create_round(data:RoundInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    role=await ops.get(session,JobRole,str(data.job_role_id),actor)
    drive=await ops.get(session,Drive,role.drive_id,actor)
    if drive.status in {'completed','cancelled','archived'}:raise HTTPException(409,'Drive selection is closed')
    values=ops.values(data.model_dump());values['rubric']=ops.jsonable(values['rubric'])
    row=InterviewRound(institution_id=actor.institution_id,record_version=1,status='planned',**values)
    session.add(row);await session.flush();ops.audit(session,request,actor,'round.create',row);await session.commit();return ops.raw(row)

@router.patch('/rounds/{id}')
async def edit_round(id:UUID,data:RoundInput,request:Request,expected_version:int=Query(...,ge=1),actor=Depends(require('companies.write')),session=Depends(db)):
    row=await ops.get(session,InterviewRound,str(id),actor,True)
    if str(data.job_role_id)!=row.job_role_id:raise HTTPException(422,'Round cannot move to another role')
    if await session.scalar(select(Interview.id).where(Interview.round_id==row.id).limit(1)):raise HTTPException(409,'A scheduled round is immutable; add a new round')
    await ops.version(session,row,expected_version)
    for key,value in ops.values(data.model_dump()).items():setattr(row,key,ops.jsonable(value)if key=='rubric'else value)
    ops.audit(session,request,actor,'round.edit',row);await session.commit();return ops.raw(row)

@router.get('/applications')
async def applications(drive_id:UUID|None=None,job_role_id:UUID|None=None,company_id:UUID|None=None,status:str='',q:str=Query('',max_length=200),page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(current),session=Depends(db)):
    staff='companies.read' in await permissions(session,actor)
    query=select(Application,Student.full_name,Student.roll_number,JobRole.title,Company.name,Drive.id).join(Student,Student.id==Application.student_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).where(Application.institution_id==actor.institution_id)
    if not staff:query=query.where(Application.student_id==(await svc.owner(session,actor)).id)
    if drive_id:query=query.where(Drive.id==str(drive_id))
    if job_role_id:query=query.where(JobRole.id==str(job_role_id))
    if company_id:query=query.where(Company.id==str(company_id))
    if status:query=query.where(Application.status==status)
    if q:query=query.where(or_(Student.full_name.ilike('%'+q+'%'),Student.roll_number.ilike('%'+q+'%'),Company.name.ilike('%'+q+'%'),JobRole.title.ilike('%'+q+'%'),Drive.title.ilike('%'+q+'%')))
    rows,total=await page_rows(session,query.order_by(Application.applied_at.desc(),Application.id),page,size)
    return {'items':await enrich_student_contacts(session,actor,[{**ops.raw(row),'student_name':name,'roll_number':roll,'job_title':title,'company_name':company,'drive_id':drive}for row,name,roll,title,company,drive in rows]),'total':total,'page':page,'staff':staff}

@router.get('/applications/{id}')
async def application_detail(id:UUID,actor=Depends(current),session=Depends(db)):
    row=await svc.access(session,actor,Application,str(id))
    history=(await session.scalars(select(ApplicationStatusEvent).where(ApplicationStatusEvent.application_id==row.id,ApplicationStatusEvent.institution_id==actor.institution_id).order_by(ApplicationStatusEvent.created_at))).all()
    withdrawal=await session.scalar(select(DriveEvent).where(DriveEvent.institution_id==actor.institution_id,DriveEvent.event_type=='application_withdrawn',DriveEvent.detail['application_id'].as_string()==row.id).order_by(DriveEvent.created_at.desc()).limit(1))
    return {**ops.raw(row),'history':[{**{key:value for key,value in ops.raw(event).items()if key!='actor_id'},'reason':withdrawal.detail.get('reason') if withdrawal and event.status=='withdrawn' else None}for event in history],'allowed_transitions':sorted(svc.APPLICATION_TRANSITIONS.get(row.status,set()))}

@router.post('/applications/{id}/status')
async def application_status(id:UUID,data:StateInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await ops.get(session,Application,str(id),actor,True)
    await svc.application_state(session,actor,row,data.status,request,data.expected_version)
    await session.commit();return ops.raw(row)

@router.post('/applications/{id}/withdraw')
async def withdraw(id:UUID,data:StateInput,request:Request,actor=Depends(current),session=Depends(db)):
    row=await svc.access(session,actor,Application,str(id),True)
    student=await svc.owner(session,actor)
    if row.student_id!=student.id:raise HTTPException(404,'Application not found')
    await svc.application_state(session,actor,row,'withdrawn',request,data.expected_version)
    role=await ops.get(session,JobRole,row.job_role_id,actor)
    drive=await ops.get(session,Drive,role.drive_id,actor)
    reason=data.reason.strip() or 'Student initiated withdrawal; reason not provided'
    session.add(DriveEvent(institution_id=actor.institution_id,drive_id=drive.id,actor_id=actor.id,event_type='application_withdrawn',detail={'application_id':row.id,'student_id':student.id,'reason':reason}))
    ops.audit(session,request,actor,'application.withdrawal_reason',row,{'reason':reason})
    if drive.coordinator_id:
        from ..models import User
        from ..communications.models import MessageDelivery
        coordinator=await session.scalar(select(User).where(User.id==drive.coordinator_id,User.institution_id==actor.institution_id,User.active.is_(True)))
        if coordinator:session.add(MessageDelivery(institution_id=actor.institution_id,student_id=student.id,user_id=coordinator.id,channel='in_app',subject='Drive application withdrawn',body=f'{student.full_name} withdrew from {drive.title}. Reason: {reason}',category='application.withdrawn.coordinator',status='available'))
    appointments=(await session.scalars(select(Interview).where(Interview.application_id==row.id,Interview.status=='scheduled'))).all()
    for appointment in appointments:
        appointment.status='cancelled'
        if appointment.calendar_event_id:
            event=await ops.get(session,CalendarEvent,appointment.calendar_event_id,actor);event.status='cancelled'
    await session.commit();return ops.raw(row)

@router.get('/interviews')
async def interviews(drive_id:UUID|None=None,round_id:UUID|None=None,company_id:UUID|None=None,student_id:UUID|None=None,status:str='',attendance:str='',q:str=Query('',max_length=200),date_from:datetime|None=None,date_to:datetime|None=None,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(current),session=Depends(db)):
    staff='companies.read'in await permissions(session,actor)
    query=select(Interview,Student.full_name,Student.roll_number,InterviewRound.name,Company.name,Attendance,Drive.id,InterviewRound.rubric,InterviewRound.maximum_score).join(Student,Student.id==Interview.student_id).join(InterviewRound,InterviewRound.id==Interview.round_id).join(JobRole,JobRole.id==InterviewRound.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).outerjoin(Attendance,Attendance.interview_id==Interview.id).where(Interview.institution_id==actor.institution_id)
    if not staff:query=query.where(Interview.student_id==(await svc.owner(session,actor)).id)
    elif student_id:query=query.where(Interview.student_id==str(student_id))
    if drive_id:query=query.where(Drive.id==str(drive_id))
    if round_id:query=query.where(Interview.round_id==str(round_id))
    if company_id:query=query.where(Company.id==str(company_id))
    if status:query=query.where(Interview.status==status)
    if attendance:query=query.where(Attendance.status==attendance)
    if q:query=query.where(or_(Student.full_name.ilike('%'+q+'%'),Student.roll_number.ilike('%'+q+'%')))
    if date_from:query=query.where(Interview.scheduled_at>=date_from)
    if date_to:query=query.where(Interview.scheduled_at<=date_to)
    attendance_totals=dict((await session.execute(select(Attendance.status,func.count()).where(Attendance.interview_id.in_(query.with_only_columns(Interview.id).order_by(None))).group_by(Attendance.status))).all())
    rows,total=await page_rows(session,query.order_by(Interview.scheduled_at,Interview.id),page,size)
    items=[]
    for row,name,roll,round_name,company,attendance_row,drive,rubric,maximum in rows:
        values=ops.raw(row);values.pop('feedback',None)
        if not staff:values.pop('interviewer_id',None)
        items.append({**values,'student_name':name,'roll_number':roll,'round_name':round_name,'company_name':company,'drive_id':drive,'attendance':attendance_row.status if attendance_row else 'not_marked','attendance_version':attendance_row.record_version or 1 if attendance_row else 1,'rubric':rubric or [],'maximum_score':maximum})
    return {'items':await enrich_student_contacts(session,actor,items),'total':total,'page':page,'staff':staff,'attendance_totals':attendance_totals}

@router.post('/interviews/schedule',status_code=201)
async def schedule(data:ScheduleInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    rows=await svc.schedule(session,actor,data,request);await session.commit();return {'items':rows}

@router.get('/interviews/{id}')
async def interview_detail(id:UUID,actor=Depends(current),session=Depends(db)):
    row=await svc.access(session,actor,Interview,str(id));staff='companies.read'in await permissions(session,actor)
    evaluations=(await session.scalars(select(InterviewEvaluation).where(InterviewEvaluation.interview_id==row.id,InterviewEvaluation.institution_id==actor.institution_id).order_by(InterviewEvaluation.created_at.desc()))).all()
    attendance=(await session.scalars(select(AttendanceEvent).where(AttendanceEvent.interview_id==row.id).order_by(AttendanceEvent.created_at))).all()
    schedules=(await session.scalars(select(InterviewScheduleEvent).where(InterviewScheduleEvent.interview_id==row.id).order_by(InterviewScheduleEvent.created_at))).all()
    return {'interview':{key:value for key,value in ops.raw(row).items()if key!='feedback'},'evaluations':[{key:value for key,value in ops.raw(item).items()if key!='actor_id'and(staff or key!='confidential_comments'or item.comments_released)}for item in evaluations],'attendance_history':[{key:value for key,value in ops.raw(item).items()if staff or key not in {'actor_id','reason'}}for item in attendance],'schedule_history':[ops.raw(item)for item in schedules]if staff else []}

@router.post('/interviews/{id}/attendance')
async def attendance(id:UUID,data:AttendanceInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    interview=await ops.get(session,Interview,str(id),actor,True)
    row=await svc.mark_attendance(session,actor,interview,data.status,data.expected_version,data.reason,request)
    await session.commit();return ops.raw(row)

@router.post('/interviews/{id}/evaluation',status_code=201)
async def evaluation(id:UUID,data:EvaluationInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.evaluate_interview(session,actor,await ops.get(session,Interview,str(id),actor,True),data,request)
    await session.commit();return ops.raw(row)

@router.post('/evaluations/{id}/release-comments')
async def release_comments(id:UUID,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    row=await ops.get(session,InterviewEvaluation,str(id),actor,True);row.comments_released=True
    interview=await ops.get(session,Interview,row.interview_id,actor)
    svc.notify(session,actor,'result.published',interview,{'student_id':interview.student_id})
    ops.audit(session,request,actor,'evaluation.release_comments',row);await session.commit();return {'released':True}

@router.post('/interviews/{id}/progress')
async def progress(id:UUID,data:StateInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    interview=await ops.get(session,Interview,str(id),actor,True)
    if interview.record_version!=data.expected_version:raise HTTPException(409,'Reload changed interview')
    if data.status not in {'shortlisted','selected','rejected'}:raise HTTPException(422,'Choose next-round shortlist, final selection or rejection')
    if data.status in {'shortlisted','selected'}and interview.result!='cleared':raise HTTPException(409,'Only cleared candidates may progress')
    application=await ops.get(session,Application,interview.application_id,actor,True)
    await svc.application_state(session,actor,application,data.status,request)
    await session.commit();return ops.raw(application)

@router.post('/interviews/{id}/reschedule-preview')
async def preview_reschedule(id:UUID,data:RescheduleInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    from .bulk import make_preview
    interview=await ops.get(session,Interview,str(id),actor)
    round=await ops.get(session,InterviewRound,interview.round_id,actor);role=await ops.get(session,JobRole,round.job_role_id,actor)
    return await make_preview(session,actor,'reschedule',role.drive_id,{'interview_id':str(id),'starts_at':data.starts_at.isoformat(),'expected_version':data.expected_version},secrets.token_hex(16),request)

@router.post('/interviews/{id}/checkin-token')
async def checkin_token(id:UUID,actor=Depends(require('companies.write')),session=Depends(db)):
    interview=await ops.get(session,Interview,str(id),actor)
    if interview.status!='scheduled':raise HTTPException(409,'Interview is not scheduled')
    nonce=secrets.token_urlsafe(32);expiry=now()+timedelta(minutes=5)
    row=AttendanceToken(institution_id=actor.institution_id,interview_id=interview.id,student_id=interview.student_id,nonce_hash=hashlib.sha256(nonce.encode()).hexdigest(),expires_at=expiry)
    session.add(row);await session.commit()
    token=jwt.encode({'aud':'attendance','student_id':interview.student_id,'institution_id':actor.institution_id,'nonce':nonce,'exp':expiry},settings().jwt_secret,algorithm='HS256')
    return {'token':token,'expires_at':expiry,'single_use':True}

@router.post('/checkin')
async def checkin(data:dict,request:Request,actor=Depends(current),session=Depends(db)):
    try:claims=jwt.decode(data.get('token',''),settings().jwt_secret,algorithms=['HS256'],audience='attendance')
    except jwt.PyJWTError:raise HTTPException(422,'Invalid or expired attendance token')
    student=await svc.owner(session,actor)
    if claims.get('student_id')!=student.id or claims.get('institution_id')!=actor.institution_id:raise HTTPException(403,'Attendance token belongs to another student')
    row=await session.scalar(select(AttendanceToken).where(AttendanceToken.nonce_hash==hashlib.sha256(str(claims.get('nonce','')).encode()).hexdigest(),AttendanceToken.institution_id==actor.institution_id).with_for_update())
    if not row or row.used_at or row.expires_at.replace(tzinfo=timezone.utc)<=now():raise HTTPException(409,'Attendance token was used or expired')
    interview=await ops.get(session,Interview,row.interview_id,actor,True)
    if not interview.scheduled_at.replace(tzinfo=timezone.utc)-timedelta(minutes=30)<=now()<=interview.ends_at.replace(tzinfo=timezone.utc)+timedelta(minutes=30):raise HTTPException(409,'Check-in is outside the attendance window')
    attendance_row=await session.scalar(select(Attendance).where(Attendance.interview_id==interview.id))
    await svc.mark_attendance(session,actor,interview,'present',attendance_row.record_version or 1,'Signed self check-in',request)
    row.used_at=now();await session.commit();return {'status':'present'}

@router.get('/policies')
async def policies(page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.read')),session=Depends(db)):
    query=select(PlacementPolicy).where(PlacementPolicy.institution_id==actor.institution_id).order_by(PlacementPolicy.version.desc())
    rows,total=await page_rows(session,query,page,size)
    return {'items':[ops.raw(row[0])for row in rows],'total':total}

@router.post('/policies',status_code=201)
async def create_policy(data:PolicyInput,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    await ops.lock_calendar(session,actor)
    for company in data.rules.restricted_company_ids:await ops.get(session,Company,str(company),actor)
    number=(await session.scalar(select(func.max(PlacementPolicy.version)).where(PlacementPolicy.institution_id==actor.institution_id))or 0)+1
    row=PlacementPolicy(institution_id=actor.institution_id,version=number,name=data.name,rules=data.rules.model_dump(mode='json'),created_by=actor.id)
    session.add(row);await session.flush();ops.audit(session,request,actor,'policy.version',row);await session.commit();return ops.raw(row)

@router.get('/policy-exceptions')
async def policy_exceptions(student_id:UUID|None=None,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('admin.write')),session=Depends(db)):
    query=select(PolicyException).where(PolicyException.institution_id==actor.institution_id)
    if student_id:query=query.where(PolicyException.student_id==str(student_id))
    rows,total=await page_rows(session,query.order_by(PolicyException.created_at.desc()),page,size)
    return {'items':[ops.raw(row[0])for row in rows],'total':total}

@router.post('/policy-exceptions',status_code=201)
async def create_exception(data:ExceptionInput,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    await ops.get(session,PlacementPolicy,str(data.policy_id),actor);await ops.get(session,Student,str(data.student_id),actor)
    if data.job_role_id:await ops.get(session,JobRole,str(data.job_role_id),actor)
    if data.expires_at.tzinfo is None or data.expires_at<=now()or set(data.rule_keys)-set(PolicyRules.model_fields):raise HTTPException(422,'Choose valid rules and a future exception expiry')
    row=PolicyException(institution_id=actor.institution_id,approved_by=actor.id,**ops.values(data.model_dump()))
    session.add(row);await session.flush();ops.audit(session,request,actor,'policy.exception',row);await session.commit();return ops.raw(row)

@router.get('/communications')
async def communications(page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.write')),session=Depends(db)):
    query=select(CommunicationDraft).where(CommunicationDraft.institution_id==actor.institution_id).order_by(CommunicationDraft.created_at.desc())
    rows,total=await page_rows(session,query,page,size)
    return {'items':[{key:value for key,value in ops.raw(row[0]).items()if key!='student_ids'}|{'recipient_count':len(row[0].student_ids)}for row in rows],'total':total,'delivery_configured':False}

@router.post('/communications',status_code=201)
async def create_communication(data:CommunicationInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    await ops.get(session,Drive,str(data.drive_id),actor)
    if set(data.application_statuses)-set(svc.APPLICATION_TRANSITIONS):raise HTTPException(422,'Unknown application audience status')
    query=select(Application.student_id).join(JobRole,JobRole.id==Application.job_role_id).where(JobRole.drive_id==str(data.drive_id),Application.institution_id==actor.institution_id)
    if data.application_statuses:query=query.where(Application.status.in_(data.application_statuses))
    recipients=list((await session.scalars(query.distinct())).all())
    if not recipients:raise HTTPException(422,'No candidates match the selected drive audience')
    row=CommunicationDraft(institution_id=actor.institution_id,drive_id=str(data.drive_id),subject=data.subject,body=data.body,channel=data.channel,student_ids=recipients,status='draft',created_by=actor.id)
    session.add(row);await session.flush();ops.audit(session,request,actor,'communication.draft',row,{'recipient_count':len(recipients),'channel':row.channel});await session.commit()
    return {'id':row.id,'status':'draft','recipient_count':len(recipients),'delivered':False}

@router.post('/communications/{id}/prepare')
async def prepare_communication(id:UUID,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    row=await ops.get(session,CommunicationDraft,str(id),actor,True)
    if row.status=='draft':
        row.status='ready';row.approved_by=actor.id
        svc.notify(session,actor,'communication.prepared',row,{'communication_id':row.id,'recipient_count':len(row.student_ids)})
        ops.audit(session,request,actor,'communication.prepare',row)
    await session.commit();return {'id':row.id,'status':row.status,'delivered':False,'message':'Approved for local dispatch; no messages were sent.'}
