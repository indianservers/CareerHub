"""Measure a full persisted 20k evaluation, separately from the read-only benchmark."""
import asyncio,json,secrets,sys,time
from pathlib import Path
from types import SimpleNamespace
from datetime import timedelta
from uuid import uuid5,NAMESPACE_DNS
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from sqlalchemy import select,event,func
from backend.app.core import Session,engine
from backend.app.models import User,Company,now
from backend.app.operations.models import JobOpening,Drive,JobRole,RuleSet,EligibilityRule,Evaluation
from backend.app.operations.service import save_rule,run_evaluation
from backend.app.security import hasher

INSTITUTION=str(uuid5(NAMESPACE_DNS,'placement.synthetic.benchmark.20000'))
EXPRESSION={'op':'and','children':[{'field':'department','operator':'in','value':['CSE','IT']},{'field':'class10_percentage','operator':'gte','value':70},{'field':'class12_percentage','operator':'gte','value':70},{'field':'degree_cgpa','operator':'gte','value':'7'},{'field':'active_backlogs','operator':'eq','value':0},{'field':'graduation_year','operator':'eq','value':2026}]}


async def run():
    async with Session()as session:
        user=await session.scalar(select(User).where(User.email=='benchmark.synthetic@campus.local'))
        if not user:
            user=User(institution_id=INSTITUTION,email='benchmark.synthetic@campus.local',name='SYNTHETIC Benchmark Runner',password_hash=hasher.hash(secrets.token_urlsafe(30)),active=False)
            session.add(user);await session.flush()
        rule_set=await session.scalar(select(RuleSet).where(RuleSet.institution_id==INSTITUTION))
        if not rule_set:
            company=Company(institution_id=INSTITUTION,name='SYNTHETIC Benchmark Company',normalized_name='syntheticbenchmark',record_version=1)
            session.add(company);await session.flush()
            opening=JobOpening(institution_id=INSTITUTION,company_id=company.id,job_title='SYNTHETIC Benchmark Engineer',job_code='BENCH',description='Synthetic benchmark role',vacancies=10000,application_deadline=now()+timedelta(days=30))
            session.add(opening);await session.flush()
            drive=Drive(institution_id=INSTITUTION,company_id=company.id,title='SYNTHETIC Benchmark Drive',record_version=1)
            session.add(drive);await session.flush()
            role=JobRole(institution_id=INSTITUTION,drive_id=drive.id,job_opening_id=opening.id,title=opening.job_title)
            session.add(role);await session.flush()
            rule_set=RuleSet(institution_id=INSTITUTION,name='SYNTHETIC benchmark six conditions',company_id=company.id,job_role_id=role.id,created_by=user.id)
            session.add(rule_set);await session.flush()
            rule=await save_rule(session,user,rule_set,EXPRESSION)
        else:rule=await session.scalar(select(EligibilityRule).where(EligibilityRule.rule_set_id==rule_set.id).order_by(EligibilityRule.version.desc()).limit(1))
        await session.commit()
        counter=[0]
        def count(*args):counter[0]+=1
        event.listen(engine.sync_engine,'before_cursor_execute',count)
        start=time.perf_counter()
        try:
            rows=await run_evaluation(session,user,rule);await session.commit()
        finally:event.remove(engine.sync_engine,'before_cursor_execute',count)
        result={'students':len(rows),'seconds':round(time.perf_counter()-start,3),'queries':counter[0],'scope':'Fact retrieval, six-condition evaluation, 20000 evaluation snapshots, 120000 explanation details, and database commit','rule_version_id':rule.id}
        ranked=select(Evaluation.id.label('id'),func.row_number().over(partition_by=Evaluation.student_id,order_by=Evaluation.evaluated_at.desc()).label('rank')).where(Evaluation.rule_id==rule.id,Evaluation.institution_id==INSTITUTION).subquery()
        started=time.perf_counter();page=(await session.scalars(select(Evaluation).join(ranked,Evaluation.id==ranked.c.id).where(ranked.c.rank==1,Evaluation.outcome=='eligible').order_by(Evaluation.facts['name'].as_string()).limit(20))).all()
        result['server_page_20_seconds']=round(time.perf_counter()-started,3);result['page_rows']=len(page)
        Path('.runtime/persisted-eligibility-benchmark.json').write_text(json.dumps(result,indent=2));print(json.dumps(result),flush=True)
    await engine.dispose()
asyncio.run(run())
