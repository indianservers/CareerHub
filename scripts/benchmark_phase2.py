"""Measure SQL aggregation, paged application search and 2000-row bulk attendance.

Only the existing isolated SYNTH-BENCH-20K institution is used. Service timings
exclude HTTP authentication/network and do not create an interactive account.
"""
import asyncio, json, secrets, sys, time
from datetime import timedelta
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid5, NAMESPACE_DNS, UUID
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from sqlalchemy import select, event
from sqlalchemy.dialects.postgresql import insert
from backend.app.core import Session, engine
from backend.app.models import Student, User, UserRole, Role, now
from backend.app.student360.placement_models import Application, Interview, InterviewRound, Attendance, Drive
from backend.app.operations.models import RuleSet, EligibilityRule, JobRole
from backend.app.lifecycle.bulk import make_preview, confirm
from backend.app.lifecycle.router import applications
from backend.app.lifecycle.reports import dashboard
INSTITUTION=str(uuid5(NAMESPACE_DNS,'placement.synthetic.benchmark.20000'))

def ident(value):return str(uuid5(NAMESPACE_DNS,'placement.phase2.benchmark.'+value))

async def run():
    async with Session()as session:
        students=(await session.scalars(select(Student).where(Student.institution_id==INSTITUTION).order_by(Student.id))).all()
        if len(students)<20000:raise RuntimeError('Run scripts/benchmark_eligibility.py and scripts/benchmark_persisted_evaluations.py first')
        user=await session.scalar(select(User).where(User.institution_id==INSTITUTION))
        role=await session.scalar(select(JobRole).where(JobRole.institution_id==INSTITUTION))
        if not user or not role:raise RuntimeError('Persisted eligibility benchmark setup is required')
        officer=await session.scalar(select(Role).where(Role.name=='officer'))
        if not await session.scalar(select(UserRole.user_id).where(UserRole.user_id==user.id,UserRole.role_id==officer.id)):session.add(UserRole(user_id=user.id,role_id=officer.id))
        drive=await session.get(Drive,role.drive_id);drive.status='in_progress'
        round=await session.get(InterviewRound,ident('round'))
        if not round:
            round=InterviewRound(id=ident('round'),institution_id=INSTITUTION,job_role_id=role.id,name='SYNTHETIC benchmark attendance round',sequence=1,assessment_type='aptitude_test',duration_minutes=30,maximum_score=100,passing_score=60,rubric=[],record_version=1,status='planned')
            session.add(round);await session.flush()
        stamp=now();apps=[]
        for student in students:apps.append({'id':ident('application.'+student.id),'institution_id':INSTITUTION,'student_id':student.id,'job_role_id':role.id,'status':'shortlisted','applied_at':stamp,'record_version':1,'created_at':stamp,'updated_at':stamp})
        for offset in range(0,len(apps),1000):await session.execute(insert(Application).values(apps[offset:offset+1000]).on_conflict_do_nothing())
        interviews=[];attendance=[]
        for index,student in enumerate(students[:2000]):
            start=stamp+timedelta(days=90,minutes=index*30)
            id=ident('interview.'+student.id)
            interviews.append({'id':id,'institution_id':INSTITUTION,'student_id':student.id,'application_id':ident('application.'+student.id),'round_id':round.id,'scheduled_at':start,'ends_at':start+timedelta(minutes=30),'venue':'SYNTHETIC benchmark hall','resource_ids':[],'status':'scheduled','record_version':1,'created_at':stamp,'updated_at':stamp})
            attendance.append({'id':ident('attendance.'+student.id),'institution_id':INSTITUTION,'interview_id':id,'status':'not_marked','recorded_at':stamp,'record_version':1,'recorded_by':user.id,'created_at':stamp,'updated_at':stamp})
        for model,values in[(Interview,interviews),(Attendance,attendance)]:
            for offset in range(0,len(values),500):await session.execute(insert(model).values(values[offset:offset+500]).on_conflict_do_nothing())
        await session.commit()
        results={'institution_id':INSTITUTION,'students':len(students),'applications':len(apps),'attendance_rows':len(attendance),'scope':'Direct async service/database timings; excludes HTTP transport and authentication. Synthetic benchmark account remains inactive.'}
        counter=[0]
        def count(*args):counter[0]+=1
        event.listen(engine.sync_engine,'before_cursor_execute',count)
        try:
            start=time.perf_counter();page=await applications(drive_id=UUID(drive.id),job_role_id=None,company_id=None,status='',q='SYNTHETIC',page=1,size=20,actor=user,session=session)
            results['application_search_page_20']={'seconds':round_number(time.perf_counter()-start),'queries':counter[0],'rows':len(page['items']),'total':page['total']}
            counter[0]=0;start=time.perf_counter();summary=await dashboard(actor=user,session=session)
            results['dashboard_aggregation']={'seconds':round_number(time.perf_counter()-start),'queries':counter[0],'total_students':summary['metrics']['total_students']}
            versions=(await session.execute(select(Attendance.interview_id,Attendance.record_version).where(Attendance.institution_id==INSTITUTION,Attendance.interview_id.in_([row['id']for row in interviews])))).all()
            payload={'rows':[{'interview_id':id,'expected_version':version,'status':'present','reason':'Synthetic performance measurement'}for id,version in versions]}
            request=SimpleNamespace(state=SimpleNamespace(correlation_id=secrets.token_hex(16)))
            counter[0]=0;start=time.perf_counter();preview=await make_preview(session,user,'attendance',drive.id,payload,secrets.token_hex(16),request)
            results['attendance_preview_2000']={'seconds':round_number(time.perf_counter()-start),'queries':counter[0],'rows':len(preview['preview'])}
            counter[0]=0;start=time.perf_counter();committed=await confirm(UUID(preview['id']),request,user,session)
            results['attendance_commit_2000']={'seconds':round_number(time.perf_counter()-start),'queries':counter[0],'successes':committed['result']['successes'],'failures':committed['result']['failures']}
        finally:event.remove(engine.sync_engine,'before_cursor_execute',count)
        Path('.runtime/phase2-benchmark.json').write_text(json.dumps(results,indent=2));print(json.dumps(results,indent=2))
    await engine.dispose()

def round_number(value):return float(f'{value:.3f}')

asyncio.run(run())
