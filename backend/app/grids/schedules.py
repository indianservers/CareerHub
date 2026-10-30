"""Private scheduled reports with permission rechecks and durable execution claims."""
import asyncio,uuid
from datetime import timedelta,datetime,timezone
from fastapi import APIRouter,Depends,HTTPException,Request
from fastapi.responses import FileResponse
from pydantic import BaseModel,Field
from sqlalchemy import String,JSON,DateTime,ForeignKey,select
from sqlalchemy.orm import Mapped,mapped_column
from ..core import Base,db
from ..models import Scoped,User,now
from ..security import require,permissions
from ..private_files import private_path
from ..operations import service as ops
from .reports import ReportInput,materialize,make_file

class ReportSchedule(Scoped,Base):
    __tablename__='report_schedules'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'),index=True)
    name:Mapped[str]=mapped_column(String(100))
    report:Mapped[dict]=mapped_column(JSON)
    interval_minutes:Mapped[int]
    next_run:Mapped[datetime]=mapped_column(DateTime(timezone=True),index=True)
    enabled:Mapped[bool]=mapped_column(default=True)
    email_owner:Mapped[bool]=mapped_column(default=False)
    record_version:Mapped[int]=mapped_column(default=1)
class ReportRun(Scoped,Base):
    __tablename__='report_runs'
    schedule_id:Mapped[str]=mapped_column(ForeignKey('report_schedules.id'),index=True)
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    status:Mapped[str]=mapped_column(String(40),default='generating')
    error:Mapped[str|None]=mapped_column(String(100))
    file_key:Mapped[str|None]=mapped_column(String(200))
    format:Mapped[str]=mapped_column(String(10))
    report:Mapped[dict]=mapped_column(JSON)
    expires:Mapped[datetime]=mapped_column(DateTime(timezone=True))
router=APIRouter(prefix='/api/v1/report-schedules',tags=['Scheduled reports'])
class ScheduleInput(BaseModel):
    name:str=Field(min_length=1,max_length=100)
    report:ReportInput
    interval_minutes:int=Field(ge=60,le=525600)
    next_run:datetime
    email_owner:bool=False

@router.get('')
async def schedules(actor=Depends(require('reports.read')),session=Depends(db)):
    rows=(await session.scalars(select(ReportSchedule).where(ReportSchedule.institution_id==actor.institution_id,ReportSchedule.user_id==actor.id).order_by(ReportSchedule.next_run))).all()
    runs=(await session.scalars(select(ReportRun).where(ReportRun.institution_id==actor.institution_id,ReportRun.user_id==actor.id).order_by(ReportRun.created_at.desc()).limit(100))).all()
    return {'items':[ops.raw(r) for r in rows],'runs':[{k:v for k,v in ops.raw(r).items() if k!='file_key'} for r in runs]}

@router.post('',status_code=201)
async def create(data:ScheduleInput,request:Request,actor=Depends(require('reports.read')),session=Depends(db)):
    if data.next_run.tzinfo is None:raise HTTPException(422,'Use a timezone-aware first run time')
    if data.next_run<now():raise HTTPException(422,'Choose a future first run time')
    if data.report.format=='preview':raise HTTPException(422,'Choose CSV, XLSX or PDF')
    from ..core import settings
    if data.email_owner and not (settings().external_delivery_enabled and settings().smtp_host and settings().smtp_sender):raise HTTPException(409,'Email delivery is not configured; choose workspace downloads')
    await materialize(session,actor,data.report)
    if await session.scalar(select(ReportSchedule.id).where(ReportSchedule.user_id==actor.id,ReportSchedule.enabled.is_(True)).limit(100).offset(99)):raise HTTPException(422,'At most 100 active schedules per user')
    row=ReportSchedule(institution_id=actor.institution_id,user_id=actor.id,name=data.name,report=data.report.model_dump(mode='json'),interval_minutes=data.interval_minutes,next_run=data.next_run,email_owner=data.email_owner)
    session.add(row);await session.flush();ops.audit(session,request,actor,'report.schedule',row);await session.commit();return ops.raw(row)

@router.post('/{id}/disable')
async def disable(id:uuid.UUID,request:Request,actor=Depends(require('reports.read')),session=Depends(db)):
    row=await ops.get(session,ReportSchedule,str(id),actor,True)
    if row.user_id!=actor.id:raise HTTPException(404,'Schedule unavailable')
    row.enabled=False;row.record_version+=1;ops.audit(session,request,actor,'report.schedule.disable',row);await session.commit();return {'disabled':True}

@router.get('/runs/{id}/download')
async def download(id:uuid.UUID,actor=Depends(require('reports.read')),session=Depends(db)):
    row=await ops.get(session,ReportRun,str(id),actor)
    if row.user_id!=actor.id or row.expires.replace(tzinfo=timezone.utc)<now() or not row.file_key:raise HTTPException(404,'Report unavailable')
    await materialize(session,actor,ReportInput.model_validate(row.report))
    path=private_path(row.file_key)
    if not path.is_file():raise HTTPException(404,'Report expired')
    return FileResponse(path,filename='placement-report.'+row.format,headers={'Cache-Control':'no-store'})

async def process_schedules(session,limit=10):
    # A crashed run is visible and is never blindly emailed again.
    stale=(await session.scalars(select(ReportRun).where(ReportRun.status.in_(['generating','email_submitting']),ReportRun.updated_at<now()-timedelta(minutes=10)).with_for_update(skip_locked=True))).all()
    for run in stale:run.status='interrupted';run.error='review_before_retry'
    await session.commit()
    count=0
    for _ in range(limit):
        schedule=await session.scalar(select(ReportSchedule).where(ReportSchedule.enabled.is_(True),ReportSchedule.next_run<=now()).order_by(ReportSchedule.next_run).limit(1).with_for_update(skip_locked=True))
        if not schedule:break
        # Coalesce missed intervals instead of flooding a restarted service.
        schedule.next_run=now()+timedelta(minutes=schedule.interval_minutes)
        run=ReportRun(institution_id=schedule.institution_id,user_id=schedule.user_id,schedule_id=schedule.id,format=schedule.report['format'],report=schedule.report,expires=now()+timedelta(days=7))
        session.add(run);await session.commit()
        try:
            actor=await session.get(User,schedule.user_id,populate_existing=True)
            session.info.pop(('permissions',schedule.user_id),None)
            if not actor or not actor.active or 'reports.read' not in await permissions(session,actor):raise ValueError('permission_revoked')
            report=ReportInput.model_validate(schedule.report)
            columns,rows,_=await materialize(session,actor,report)
            if report.format=='pdf' and (len(rows)>1000 or len(columns)>10):raise ValueError('pdf_limit_exceeded')
            content,mime=await asyncio.to_thread(make_file,columns,rows,report.format)
            key='scheduled-reports/'+run.id+'.'+report.format
            path=private_path(key);path.parent.mkdir(parents=True,exist_ok=True)
            await asyncio.to_thread(path.write_bytes,content)
            run.file_key=key;run.status='available';await session.commit()
            if schedule.email_owner:
                from ..communications.providers import SMTPAdapter
                session.info.pop(('permissions',actor.id),None)
                await session.refresh(actor,['active'])
                await materialize(session,actor,report)
                if not actor.active or 'reports.read' not in await permissions(session,actor):raise ValueError('permission_revoked')
                run.status='email_submitting';await session.commit()
                await SMTPAdapter().send(actor.email,'Scheduled report: '+schedule.name,'Your requested report is attached.',attachment=(content,mime,'placement-report.'+report.format),delivery_id=run.id)
                run.status='email_submitted'
        except Exception:
            await session.rollback()
            run=await session.get(ReportRun,run.id)
            run.error='generation_or_delivery_failed';run.status='reconciliation_required' if run.status=='email_submitting' else 'failed'
        await session.commit();count+=1
    expired=(await session.scalars(select(ReportRun).where(ReportRun.expires<now(),ReportRun.file_key.is_not(None)).limit(100))).all()
    for run in expired:
        try:private_path(run.file_key).unlink(missing_ok=True)
        except OSError:continue
        run.file_key=None
    await session.commit()
    return count


@router.get('/clock')
async def clock(actor=Depends(require('reports.read')),session=Depends(db)):
    from ..operations.crm import local_day
    _,_,zone=await local_day(session,actor)
    from zoneinfo import ZoneInfo
    return {'timezone':zone,'local_now':now().astimezone(ZoneInfo(zone)).replace(tzinfo=None).isoformat()}

class LocalTime(BaseModel):
    local:str=Field(max_length=30)

@router.post('/resolve-time')
async def resolve_time(data:LocalTime,actor=Depends(require('reports.read')),session=Depends(db)):
    from ..operations.crm import resolve_time as resolve
    return await resolve(data.local,actor,session)


async def run():
    from ..core import WorkerSession
    import logging
    while True:
        try:
            async with WorkerSession() as session:await process_schedules(session)
        except asyncio.CancelledError:raise
        except Exception:logging.getLogger('placement').error('Scheduled report worker failed; durable execution status retained')
        await asyncio.sleep(30)
