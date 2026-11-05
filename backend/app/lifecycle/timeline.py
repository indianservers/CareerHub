from datetime import datetime, timezone
from pathlib import Path
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request, Query, File, UploadFile, Form
from sqlalchemy import select, func
from ..core import db
from ..security import current, require, permissions
from ..models import Student, Company
from ..operations import service as ops
from ..student360 import service as students
from ..student360.documents import store
from ..student360.placement_models import Application, ApplicationStatusEvent, JobRole, Drive, Interview, InterviewRound, Attendance, Offer, Evaluation, EligibilityRule
from .models import DriveAttachment, OfferEvent, InterviewEvaluation, AttendanceEvent, InterviewScheduleEvent
from .service import ASSESSMENT_TYPES

router=APIRouter(prefix='/api/v1/lifecycle',tags=['Student placement timeline and drive documents'])

@router.get('/students/{id}/timeline')
async def timeline(id:UUID,company_id:UUID|None=None,drive_id:UUID|None=None,status:str='',date_from:datetime|None=None,date_to:datetime|None=None,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(current),session=Depends(db)):
    await students.student(session,str(id),actor)
    staff='companies.read'in await permissions(session,actor)
    query=select(Application,JobRole,Drive,Company).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).where(Application.student_id==str(id),Application.institution_id==actor.institution_id)
    if company_id:query=query.where(Company.id==str(company_id))
    if drive_id:query=query.where(Drive.id==str(drive_id))
    rows=(await session.execute(query)).all();contexts={app.id:{'company_id':company.id,'company_name':company.name,'drive_id':drive.id,'drive_title':drive.title,'job_title':role.title}for app,role,drive,company in rows}
    app_ids=list(contexts);events=[]
    def append(kind,row,timestamp,application_id,state,detail):
        if status and status!=state:return
        timestamp=timestamp.replace(tzinfo=timezone.utc)if timestamp.tzinfo is None else timestamp
        if(date_from and timestamp<date_from)or(date_to and timestamp>date_to):return
        events.append({'id':row.id,'kind':kind,'at':timestamp,'status':state,'detail':detail,**contexts.get(application_id,{})})
    for app,role,drive,company in rows:append('application',app,app.applied_at,app.id,app.status,'Application submitted')
    for row in(await session.scalars(select(ApplicationStatusEvent).where(ApplicationStatusEvent.application_id.in_(app_ids),ApplicationStatusEvent.institution_id==actor.institution_id))).all():append('application_status',row,row.created_at,row.application_id,row.status,'Application status changed')
    interviews=(await session.execute(select(Interview,InterviewRound,Attendance).join(InterviewRound,InterviewRound.id==Interview.round_id).outerjoin(Attendance,Attendance.interview_id==Interview.id).where(Interview.application_id.in_(app_ids),Interview.institution_id==actor.institution_id))).all()
    tests_attended,interviews_attended,companies_attended=set(),set(),set()
    for row,round,attendance in interviews:
        append('round',row,row.scheduled_at,row.application_id,row.result or row.status or 'scheduled',round.name)
        if attendance and attendance.status in {'present','late','attended'}:
            (tests_attended if round.assessment_type in ASSESSMENT_TYPES else interviews_attended).add(row.id)
            companies_attended.add(contexts[row.application_id]['company_id'])
    offers=(await session.scalars(select(Offer).where(Offer.application_id.in_(app_ids),Offer.institution_id==actor.institution_id))).all()
    visible=[row for row in offers if staff or(row.released_by and row.status not in {'draft','approved',None})]
    by_offer={row.id:row for row in visible}
    for row in visible:append('offer',row,row.created_at,row.application_id,row.status or 'draft',f'{row.currency} {row.annual_ctc}')
    for event in(await session.scalars(select(OfferEvent).where(OfferEvent.offer_id.in_(by_offer),OfferEvent.institution_id==actor.institution_id))).all():append('offer_status',event,event.created_at,by_offer[event.offer_id].application_id,event.status,'Offer lifecycle update')
    latest=select(Evaluation.student_id,Evaluation.outcome,Drive.company_id,func.row_number().over(partition_by=Evaluation.rule_id,order_by=Evaluation.evaluated_at.desc()).label('rank')).join(EligibilityRule,EligibilityRule.id==Evaluation.rule_id).join(JobRole,JobRole.id==EligibilityRule.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(Evaluation.student_id==str(id),Evaluation.institution_id==actor.institution_id)
    if company_id:latest=latest.where(Drive.company_id==str(company_id))
    if drive_id:latest=latest.where(Drive.id==str(drive_id))
    latest=latest.subquery();eligible=await session.scalar(select(func.count(func.distinct(latest.c.company_id))).where(latest.c.rank==1,latest.c.outcome=='eligible'))or 0
    metrics={'companies_eligible_for':eligible,'companies_applied_to':len({company.id for app,role,drive,company in rows}),'unique_companies_attended':len(companies_attended),'drives_participated_in':len({contexts[row.application_id]['drive_id']for row,round,attendance in interviews if attendance and attendance.status in {'present','late','attended'}}),'applications_withdrawn':sum(app.status=='withdrawn'for app,*_ in rows),'tests_attended':len(tests_attended),'interviews_attended':len(interviews_attended),'rounds_cleared':sum(row.result=='cleared'for row,*_ in interviews),'rounds_failed':sum(row.result=='rejected'for row,*_ in interviews),'rejections':sum(app.status=='rejected'for app,*_ in rows),'offers_received':sum(row.status in {'released','viewed','accepted','joined','declined','expired','withdrawn'}for row in visible),'offers_accepted':sum(row.status in {'accepted','joined'}for row in visible),'joined_companies':len({contexts[row.application_id]['company_id']for row in visible if row.status=='joined'})}
    events.sort(key=lambda item:(item['at'],item['id']),reverse=True)
    return {'metrics':metrics,'items':events[(page-1)*size:page*size],'total':len(events),'page':page,'companies':[{'id':company,'name':next(value['company_name']for value in contexts.values()if value['company_id']==company)}for company in sorted({value['company_id']for value in contexts.values()})]}

@router.post('/drives/{id}/attachments',status_code=201)
async def attach(id:UUID,request:Request,file:UploadFile=File(...),shared_with_students:bool=Form(False),actor=Depends(require('companies.write')),session=Depends(db)):
    await ops.get(session,Drive,str(id),actor)
    key,size,checksum,scan=await store(file, actor.institution_id, module='drives', record_type='drive', record_id=str(id), uploaded_by=actor.id)
    try:
        row=DriveAttachment(institution_id=actor.institution_id,drive_id=str(id),filename=Path(file.filename or 'drive.pdf').name[:200],storage_key=key,checksum=checksum,shared_with_students=shared_with_students,uploaded_by=actor.id)
        session.add(row);await session.flush();ops.audit(session,request,actor,'drive.attachment',row,{'shared':shared_with_students,'scan_status':scan});await session.commit()
    except Exception:
        from ..storage.service import remove
        await remove(key, actor.institution_id);raise
    return {key:value for key,value in ops.raw(row).items()if key!='storage_key'}

@router.get('/drives/{id}/attachments')
async def attachments(id:UUID,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(current),session=Depends(db)):
    drive=await ops.get(session,Drive,str(id),actor);staff='companies.read'in await permissions(session,actor)
    query=select(DriveAttachment).where(DriveAttachment.drive_id==drive.id,DriveAttachment.institution_id==actor.institution_id)
    if not staff:
        if drive.status in {'draft','scheduled','approved'}:raise HTTPException(404,'Drive not published')
        query=query.where(DriveAttachment.shared_with_students==True)
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    rows=(await session.scalars(query.order_by(DriveAttachment.created_at.desc()).offset((page-1)*size).limit(size))).all()
    return {'items':[{key:value for key,value in ops.raw(row).items()if key not in {'storage_key','uploaded_by'}}for row in rows],'total':total}

@router.get('/drive-attachments/{id}')
async def attachment_file(id:UUID,request:Request,actor=Depends(current),session=Depends(db)):
    row=await ops.get(session,DriveAttachment,str(id),actor);drive=await ops.get(session,Drive,row.drive_id,actor)
    if 'companies.read'not in await permissions(session,actor)and(not row.shared_with_students or drive.status in {'draft','approved','scheduled'}):raise HTTPException(404,'Attachment unavailable')
    from ..database_security import commit_access_audit
    ops.audit(session,request,actor,'drive.attachment_download',row);await commit_access_audit(session)
    from ..storage.service import file_response
    return await file_response(row.storage_key, actor.institution_id, row.filename)
