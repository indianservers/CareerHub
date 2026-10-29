"""Actual Phase 2.A service timings on the isolated SYNTH-BENCH-20K fixture."""
import asyncio,json,sys,time,secrets
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid5,NAMESPACE_DNS
from datetime import timedelta
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from fastapi import BackgroundTasks
from sqlalchemy import select,func
from backend.app.core import Session,engine
from backend.app.models import User,Student,now
from backend.app.operations.models import RuleSet,EligibilityRule,JobRole,Drive,JobOpening,ExportJob
from backend.app.operations import router as ops
from backend.app.operations.schemas import ShortlistInput
from backend.app.operations.exports import create_export,run_export
from backend.app.operations.service import run_evaluation,save_rule
INST=str(uuid5(NAMESPACE_DNS,'placement.synthetic.benchmark.20000'))
request=SimpleNamespace(state=SimpleNamespace(correlation_id='phase2a-benchmark'))
async def run():
 result={'scope':'Direct async service/database timings, excludes HTTP/auth; isolated synthetic institution only','students':20000}
 async with Session()as session:
  assert await session.scalar(select(func.count()).select_from(Student).where(Student.institution_id==INST))>=20000
  actor=await session.scalar(select(User).where(User.institution_id==INST,User.email=='benchmark.synthetic@campus.local'))
  if not actor:actor=await session.scalar(select(User).where(User.institution_id==INST).order_by(User.created_at))
  rule=await session.scalar(select(EligibilityRule).where(EligibilityRule.institution_id==INST).order_by(EligibilityRule.created_at).limit(1))
  role=await session.get(JobRole,rule.job_role_id)
  start=time.perf_counter();rows=await run_evaluation(session,actor,rule,persist=False)
  result['eligibility_20000']={'seconds':round(time.perf_counter()-start,3),'counts':{key:sum(r['outcome']==key for r in rows)for key in ['eligible','ineligible','pending']}}
  for label,query,expression,page in [('search','SYNTH', '',1),('advanced_filter','',json.dumps({'field':'degree_cgpa','operator':'gte','value':8}),1),('pagination','', '',100)]:
   start=time.perf_counter();data=await ops.evaluated_students(id=rule.id,outcome='eligible',q=query,department='',batch='',sort='-degree_cgpa,name',filter=expression,page=page,size=20,actor=actor,session=session)
   result[label]={'seconds':round(time.perf_counter()-start,3),'total':data['total'],'rows':len(data['items'])}
  start=time.perf_counter();shortlist=await ops.create_shortlist(ShortlistInput(name='SYNTHETIC Phase2A benchmark '+secrets.token_hex(3),job_role_id=role.id,rule_version_id=rule.id,finalized=True),request,actor,session)
  result['bulk_shortlist']={'seconds':round(time.perf_counter()-start,3),'members':shortlist['member_count']}
  for fmt in ['csv','xlsx']:
   start=time.perf_counter();job=await create_export({'shortlist_id':shortlist['id'],'format':fmt,'fields':['name','roll_number','department','graduation_year','class10_percentage','class12_percentage','degree_cgpa','active_backlogs']},request,BackgroundTasks(),actor,session)
   # The worker correctly refuses disabled accounts. Enable this isolated synthetic
   # runner only for its worker invocation, then disable it even on failure.
   actor.active=True;await session.commit()
   try:
    await run_export(job['id'],engine)
    async with Session()as check:
     stored=await check.get(ExportJob,job['id'])
     assert stored.status=='ready'and stored.row_count==job['row_count'],stored.error
   finally:
    actor.active=False;await session.commit()
   result[fmt+'_export']={'seconds':round(time.perf_counter()-start,3),'rows':job['row_count']}
  # New synthetic role; all accounts remain inactive and are used only by direct service calls.
  opening=await session.get(JobOpening,role.job_opening_id)
  drive=Drive(institution_id=INST,company_id=opening.company_id,title='SYNTHETIC concurrency benchmark',status='published',record_version=1,application_start=now()-timedelta(days=1),application_end=now()+timedelta(days=10),scheduled_at=now()+timedelta(days=12))
  session.add(drive);await session.flush()
  concurrent_role=JobRole(institution_id=INST,drive_id=drive.id,job_opening_id=opening.id,title='SYNTHETIC concurrent applications',annual_ctc=0)
  session.add(concurrent_role);await session.flush()
  rules=RuleSet(institution_id=INST,name='SYNTHETIC concurrent rule',company_id=opening.company_id,job_role_id=concurrent_role.id,created_by=actor.id)
  session.add(rules);await session.flush();await save_rule(session,actor,rules,{'field':'graduation_year','operator':'exists'})
  candidates=(await session.scalars(select(Student).where(Student.institution_id==INST).order_by(Student.id).limit(16))).all();users=[]
  for index,student in enumerate(candidates):
   if student.user_id:user=await session.get(User,student.user_id)
   else:
    user=User(institution_id=INST,email='phase2a-benchmark-'+secrets.token_hex(8)+'@synthetic.invalid',name='SYNTHETIC inactive candidate',password_hash='!disabled-benchmark',active=False)
    session.add(user);await session.flush();student.user_id=user.id
   users.append(user.id)
  target=concurrent_role.id;await session.commit()
 async def submit(user_id):
  async with Session()as session:
   user=await session.get(User,user_id)
   return await ops.apply(target,request,{'idempotency_key':'bench-'+secrets.token_hex(12)},user,session)
 start=time.perf_counter();outcomes=await asyncio.gather(*(submit(uid)for uid in users),return_exceptions=True)
 result['concurrent_applications_16']={'seconds':round(time.perf_counter()-start,3),'successes':sum(isinstance(r,dict)for r in outcomes),'failures':[str(r)for r in outcomes if not isinstance(r,dict)]}
 Path('.runtime/phase2a-benchmark.json').write_text(json.dumps(result,indent=2),encoding='utf-8');print(json.dumps(result),flush=True)
 await engine.dispose()
asyncio.run(run())
