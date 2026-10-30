from typing import Literal
import csv, io, secrets
from datetime import timedelta, timezone, datetime
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request, UploadFile, File, Form, Query
from openpyxl import load_workbook
from pydantic import ValidationError
from sqlalchemy import select, func
from ..core import db
from ..security import require
from ..models import Student, now
from ..operations import service as ops
from ..operations.models import CalendarEvent
from ..student360.placement_models import Application, Interview, InterviewRound, Attendance, JobRole, Drive
from .models import BulkOperation, InterviewScheduleEvent
from .schemas import BulkInput, ScheduleInput, AttendanceInput, EvaluationInput, OfferInput
from . import service as svc
from fastapi.responses import StreamingResponse

router=APIRouter(prefix='/api/v1/lifecycle',tags=['Transactional placement bulk operations'])

@router.get('/results/template')
async def result_template(round_id:UUID,format:Literal['csv','xlsx']='csv',page:int=Query(1,ge=1),actor=Depends(require('companies.write')),session=Depends(db)):
    round=await ops.get(session,InterviewRound,str(round_id),actor)
    candidates=(await session.scalars(select(Interview).where(Interview.round_id==round.id,Interview.institution_id==actor.institution_id).order_by(Interview.id).offset((page-1)*2000).limit(2000))).all()
    competencies=[item['name']for item in round.rubric or []]or['Overall']
    from ..import_templates import template_response
    columns=['interview_id','expected_version','recommendation','factual_notes','confidential_comments',*['score:'+name for name in competencies]]
    rows=[[interview.id,interview.record_version or 1,'awaiting_evaluation','','',*[''for _ in competencies]] for interview in candidates]
    return template_response('round-results-template',columns,format,sheet_name='Round results',rows=rows,guide=[[key,'Required' if key in {'interview_id','expected_version','recommendation'} or key.startswith('score:') else 'Optional','Number' if key.startswith('score:') else 'Text','Keep supplied interview IDs and versions. Fill scores before uploading; round limits are checked on preview.'] for key in columns],notes=['This template contains only interviews for the selected round/page. Select the matching drive when uploading. Maximum 2000 rows and 5 MB.'])

async def drive_application(session,actor,id,drive_id):
    row=await ops.get(session,Application,str(id),actor,True)
    role=await ops.get(session,JobRole,row.job_role_id,actor)
    if role.drive_id!=drive_id:raise HTTPException(422,'Selected application is outside this drive')
    return row

async def drive_interview(session,actor,id,drive_id):
    row=await ops.get(session,Interview,str(id),actor,True)
    await drive_application(session,actor,row.application_id,drive_id)
    return row

async def reschedule(session,actor,payload,drive_id,request):
    await ops.lock_calendar(session,actor)
    row=await drive_interview(session,actor,payload['interview_id'],drive_id)
    if row.status!='scheduled':raise HTTPException(409,'Only pending scheduled interviews can be rescheduled')
    start=datetime.fromisoformat(payload['starts_at']);end=start+(row.ends_at-row.scheduled_at)
    collisions=(await session.scalars(select(Interview).where(Interview.id!=row.id,Interview.institution_id==actor.institution_id,Interview.status.not_in(['cancelled','rescheduled']),Interview.scheduled_at<end,Interview.ends_at>start))).all()
    for other in collisions:
        if other.student_id==row.student_id or (row.interviewer_id and other.interviewer_id==row.interviewer_id) or (row.interviewer_name and other.interviewer_name==row.interviewer_name) or (row.venue and other.venue==row.venue) or set(row.resource_ids or [])&set(other.resource_ids or []):raise HTTPException(409,'Reschedule conflicts with a student, interviewer, venue or resource')
    events=await svc.calendar_conflicts(session,actor,row.student_id,start,end,row.resource_ids or [],row.interviewer_id,row.calendar_event_id)
    if events:raise HTTPException(409,'Calendar student/resource/interviewer conflict')
    await ops.version(session,row,payload['expected_version'])
    before={'starts_at':row.scheduled_at,'ends_at':row.ends_at};row.scheduled_at,row.ends_at=start,end
    session.add(InterviewScheduleEvent(institution_id=actor.institution_id,interview_id=row.id,actor_id=actor.id,before_values=ops.jsonable(before),after_values={'starts_at':start.isoformat(),'ends_at':end.isoformat()}))
    if row.calendar_event_id:
        event=await ops.get(session,CalendarEvent,row.calendar_event_id,actor,True)
        event.starts_at,event.ends_at=start,end;event.record_version+=1
    ops.audit(session,request,actor,'interview.reschedule',row,{'before':before,'after':{'starts_at':start}})
    svc.notify(session,actor,'interview.rescheduled',row,{'student_id':row.student_id,'starts_at':start})
    return {'interview_id':row.id,'student_id':row.student_id,'before':ops.jsonable(before),'starts_at':start.isoformat(),'ends_at':end.isoformat(),'interviewer':row.interviewer_name,'venue':row.venue}

async def execute(session,actor,kind,drive_id,payload,request):
    drive=await ops.get(session,Drive,drive_id,actor)
    if drive.status in {'cancelled','archived'}:raise HTTPException(409,'Drive is inactive')
    preview=[]
    if kind=='schedule':
        data=ScheduleInput.model_validate(payload)
        for id in data.application_ids:await drive_application(session,actor,id,drive_id)
        return await svc.schedule(session,actor,data,request)
    if kind=='reschedule':return [await reschedule(session,actor,payload,drive_id,request)]
    rows=payload.get('rows',[]) if kind in {'attendance','results','offers'}else [{'application_id':id}for id in payload.get('application_ids',[])]
    if not isinstance(rows,list)or not 1<=len(rows)<=2000:raise HTTPException(422,'Choose 1–2000 records')
    identities=[str(row.get('interview_id')or row.get('application_id'))for row in rows]
    if len(set(identities))!=len(identities):raise HTTPException(422,'Duplicate rows in bulk selection')
    if kind=='attendance':
        parsed={str(values['interview_id']):AttendanceInput.model_validate({key:value for key,value in values.items()if key!='interview_id'})for values in rows}
        selected=(await session.execute(select(Interview,Attendance).join(Application,Application.id==Interview.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Attendance,Attendance.interview_id==Interview.id).where(Interview.id.in_(parsed),Interview.institution_id==actor.institution_id,Attendance.institution_id==actor.institution_id,JobRole.drive_id==drive_id).order_by(Interview.id).with_for_update())).all()
        if len(selected)!=len(parsed):raise HTTPException(422,'Some attendance rows are outside the selected drive')
        from .models import AttendanceEvent
        for interview,attendance in selected:
            data=parsed[interview.id]
            if interview.status in {'cancelled','rescheduled'}or(attendance.record_version or 1)!=data.expected_version:raise HTTPException(409,'Attendance or appointment changed after selection')
            previous=attendance.status;attendance.status=data.status;attendance.record_version=(attendance.record_version or 1)+1;attendance.recorded_at=now();attendance.recorded_by=actor.id
            session.add(AttendanceEvent(institution_id=actor.institution_id,interview_id=interview.id,actor_id=actor.id,previous_status=previous,status=data.status,reason=data.reason))
            ops.audit(session,request,actor,'attendance.mark',attendance,{'from':previous,'to':data.status})
            preview.append({'interview_id':interview.id,'student_id':interview.student_id,'attendance':data.status})
        await session.flush();return preview
    for values in rows:
        if kind=='application_status':
            application=await drive_application(session,actor,values['application_id'],drive_id)
            previous=application.status
            await svc.application_state(session,actor,application,payload.get('status'),request)
            preview.append({'application_id':application.id,'student_id':application.student_id,'before':previous,'after':application.status})
        elif kind=='attendance':
            interview=await drive_interview(session,actor,values['interview_id'],drive_id)
            data=AttendanceInput.model_validate({key:value for key,value in values.items()if key!='interview_id'})
            row=await svc.mark_attendance(session,actor,interview,data.status,data.expected_version,data.reason,request)
            preview.append({'interview_id':interview.id,'student_id':interview.student_id,'attendance':row.status})
        elif kind=='results':
            interview=await drive_interview(session,actor,values['interview_id'],drive_id)
            data=EvaluationInput.model_validate({key:value for key,value in values.items()if key!='interview_id'})
            row=await svc.evaluate_interview(session,actor,interview,data,request)
            preview.append({'interview_id':interview.id,'student_id':interview.student_id,'score':str(row.total_score),'recommendation':row.recommendation})
        elif kind=='offers':
            data=OfferInput.model_validate(values)
            await drive_application(session,actor,data.application_id,drive_id)
            row=await svc.prepare_offer(session,actor,data,request)
            preview.append({'application_id':row.application_id,'student_id':row.student_id,'annual_ctc':str(row.annual_ctc),'status':'draft'})
        else:raise HTTPException(422,'Unsupported bulk action')
    return preview

async def snapshots(session,actor,kind,drive_id,payload):
    rows=[]
    if kind=='attendance':
        ids=[str(row.get('interview_id'))for row in payload.get('rows',[])]
        if not 1<=len(ids)<=2000:raise HTTPException(422,'Choose 1–2000 attendance records')
        selected=(await session.execute(select(Interview,Attendance).join(Application,Application.id==Interview.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Attendance,Attendance.interview_id==Interview.id).where(Interview.id.in_(ids),Interview.institution_id==actor.institution_id,Attendance.institution_id==actor.institution_id,JobRole.drive_id==drive_id).order_by(Interview.id).with_for_update())).all()
        if len(selected)!=len(set(ids)):raise HTTPException(422,'Attendance selection includes records outside the selected drive')
        return [snapshot for interview,attendance in selected for snapshot in [{'model':'interview','id':interview.id,'version':interview.record_version or 1},{'model':'attendance','id':attendance.id,'version':attendance.record_version or 1}]]
    if kind in {'application_status','schedule','offers'}:
        ids=payload.get('application_ids',[])if kind!='offers'else [row.get('application_id')for row in payload.get('rows',[])]
        for id in ids:
            row=await drive_application(session,actor,id,drive_id);rows.append({'model':'application','id':row.id,'version':row.record_version or 1})
    else:
        ids=[payload.get('interview_id')]if kind=='reschedule'else [row.get('interview_id')for row in payload.get('rows',[])]
        for id in ids:
            row=await drive_interview(session,actor,id,drive_id);rows.append({'model':'interview','id':row.id,'version':row.record_version or 1})
            if kind=='attendance':
                attendance=await session.scalar(select(Attendance).where(Attendance.interview_id==row.id));rows.append({'model':'attendance','id':attendance.id,'version':attendance.record_version or 1})
    return rows

async def make_preview(session,actor,kind,drive_id,payload,key,request):
    await ops.lock_calendar(session,actor)
    old=await session.scalar(select(BulkOperation).where(BulkOperation.institution_id==actor.institution_id,BulkOperation.actor_id==actor.id,BulkOperation.idempotency_key==key))
    if old:
        if old.kind!=kind or old.drive_id!=drive_id or old.payload.get('input')!=ops.jsonable(payload):raise HTTPException(409,'Idempotency key was used for another operation')
        return ops.raw(old)
    versions=await snapshots(session,actor,kind,drive_id,payload)
    savepoint=await session.begin_nested()
    try:
        changes=ops.jsonable(await execute(session,actor,kind,drive_id,payload,request))
    except (ValidationError,KeyError,TypeError,ValueError)as error:
        raise HTTPException(422,'Invalid bulk payload: '+str(error)[:300])
    finally:await savepoint.rollback()
    student_ids={row.get('student_id')for row in changes}
    students={row.id:row for row in(await session.scalars(select(Student).where(Student.id.in_(student_ids),Student.institution_id==actor.institution_id))).all()}
    for row in changes:
        student=students.get(row.get('student_id'));row['student_name']=student.full_name if student else '';row['roll_number']=student.roll_number if student else ''
    operation=BulkOperation(institution_id=actor.institution_id,actor_id=actor.id,kind=kind,drive_id=drive_id,payload={'input':ops.jsonable(payload),'versions':versions},preview=changes,expires_at=now()+timedelta(minutes=5),idempotency_key=key)
    session.add(operation);await session.flush();ops.audit(session,request,actor,'bulk.preview',operation,{'count':len(changes),'kind':kind});await session.commit();return ops.raw(operation)

@router.post('/bulk/preview')
async def preview(data:BulkInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    return await make_preview(session,actor,data.kind,str(data.drive_id),data.payload,data.idempotency_key,request)

@router.post('/bulk/{id}/confirm')
async def confirm(id:UUID,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    await ops.lock_calendar(session,actor)
    operation=await ops.get(session,BulkOperation,str(id),actor,True)
    if operation.actor_id!=actor.id:raise HTTPException(404,'Bulk preview not found')
    if operation.status=='completed':return ops.raw(operation)
    if operation.expires_at.replace(tzinfo=timezone.utc)<=now():raise HTTPException(409,'Preview expired; review a new preview')
    groups={}
    for snapshot in operation.payload['versions']:groups.setdefault(snapshot['model'],{})[snapshot['id']]=snapshot['version']
    for name,versions in groups.items():
        model={'application':Application,'interview':Interview,'attendance':Attendance}[name]
        selected=(await session.scalars(select(model).where(model.id.in_(versions),model.institution_id==actor.institution_id).order_by(model.id).with_for_update())).all()
        if len(selected)!=len(versions)or any((row.record_version or 1)!=versions[row.id]for row in selected):raise HTTPException(409,'A selected record changed after preview; review again')
    try:changes=await execute(session,actor,operation.kind,operation.drive_id,operation.payload['input'],request)
    except (ValidationError,KeyError,TypeError,ValueError)as error:raise HTTPException(422,'Invalid bulk payload: '+str(error)[:300])
    operation.status='completed';operation.result={'successes':len(changes),'failures':0,'items':ops.jsonable(changes)}
    ops.audit(session,request,actor,'bulk.commit',operation,{'count':len(changes),'kind':operation.kind});await session.commit();return ops.raw(operation)

@router.get('/bulk')
async def history(page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(require('companies.write')),session=Depends(db)):
    query=select(BulkOperation).where(BulkOperation.institution_id==actor.institution_id,BulkOperation.actor_id==actor.id)
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    rows=(await session.scalars(query.order_by(BulkOperation.created_at.desc()).offset((page-1)*size).limit(size))).all()
    return {'items':[{key:value for key,value in ops.raw(row).items()if key not in {'payload','preview'}}for row in rows],'total':total}

@router.post('/results/import-preview')
async def import_results(request:Request,drive_id:str=Form(...),file:UploadFile=File(...),actor=Depends(require('companies.write')),session=Depends(db)):
    content=await file.read(5_000_001)
    if len(content)>5_000_000:raise HTTPException(413,'Result import limit is 5 MB')
    try:
        if(file.filename or '').lower().endswith('.xlsx'):
            from ..private_files import check_workbook_archive
            check_workbook_archive(content)
            from zipfile import ZipFile
            with ZipFile(io.BytesIO(content))as archive:
                if sum(info.file_size for info in archive.infolist())>20_000_000:raise ValueError('Workbook too large')
            book=load_workbook(io.BytesIO(content),read_only=True,data_only=False);iterator=book.active.iter_rows(values_only=True);headers=next(iterator);source=[dict(zip(headers,row))for row in iterator];book.close()
        elif(file.filename or '').lower().endswith('.csv'):
            reader=csv.DictReader(io.StringIO(content.decode('utf-8-sig')));headers=reader.fieldnames or [];source=list(reader)
        else:raise ValueError('Choose CSV or XLSX')
        if len(set(headers))!=len(headers)or not 1<=len(source)<=2000:raise ValueError('Duplicate headers or invalid row count')
        rows=[]
        for row in source:
            scores={str(key)[6:]:value for key,value in row.items()if str(key).startswith('score:')and value is not None}
            rows.append({'interview_id':row['interview_id'],'expected_version':int(row['expected_version']),'scores':scores,'recommendation':row['recommendation'],'factual_notes':row.get('factual_notes')or'','confidential_comments':row.get('confidential_comments')or''})
    except Exception:raise HTTPException(422,'Invalid result file; check workbook structure, columns and values')
    return await make_preview(session,actor,'results',ops.student_svc.valid_id(drive_id),{'rows':rows},secrets.token_hex(16),request)
