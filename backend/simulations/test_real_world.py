"""Opt-in large simulation. Only scripts/validate_release.py supplies its DB.

Fixture writes and HTTP API calls are confined to the runner's disposable server.
"""
import asyncio
from collections import Counter,defaultdict
from decimal import Decimal,ROUND_HALF_EVEN
import hashlib
import io
import json
import math
import os
from pathlib import Path
import platform
import socket
import subprocess
import sys
import time
from datetime import timedelta

import httpx
import pytest
from fastapi import Response
from openpyxl import load_workbook
from sqlalchemy import select,text,func
from backend.tests.conftest import client,sign_in,ident
from backend.tests.test_student360 import OWN,PEER,BASE,post,semester,subject,attempt
from backend.tests.test_operations_1b import eligible_student,ROOT
from backend.tests.test_phase2 import LIFE,bulk,round_candidate,complete_round,released_offer
from backend.app.core import Session,settings
from backend.app.models import Student,User,UserRole,Role,now
from backend.app.security import issue,hasher
from backend.app.operations.eligibility import bulk_facts,evaluate
from scripts import benchmark_eligibility as fixture

pytestmark=pytest.mark.asyncio

def predicate(node,facts):
    """Independent three-valued oracle; does not call the production evaluator."""
    if 'op' in node:
        values=[predicate(n,facts) for n in node['children']]
        if node['op']=='and':return False if False in values else None if None in values else True
        return True if True in values else None if None in values else False
    value=facts.get(node['field']);wanted=node.get('value');op=node['operator']
    if value is None:return None
    if op=='exists':return True
    if op=='in':return value in wanted
    if op=='contains':return wanted in value
    left=Decimal(str(value));right=Decimal(str(wanted))
    return {'eq':left==right,'gte':left>=right,'gt':left>right,'lte':left<=right,'lt':left<right}[op]

def scenarios():
    def rule(field,op,value=None):return {'field':field,'operator':op,**({'value':value}if value is not None else{})}
    def both(*nodes):return {'op':'and','children':list(nodes)}
    return [
      ('No existing offers',rule('existing_offers','eq',0)),
      ('CSE/IT and CGPA 7.5',both(rule('department','in',['CSE','IT']),rule('degree_cgpa','gt',7.5))),
      ('Zero active backlogs',rule('active_backlogs','eq',0)),
      ('No historical backlogs',rule('historical_backlogs','eq',0)),
      ('School marks above 75',both(rule('class10_percentage','gt',75),rule('class12_percentage','gt',75))),
      ('Education gap at most one year',rule('education_gap_months','lte',12)),
      ('Diploma entry',rule('diploma_percentage','gte',70)),
      ('Python skill',rule('skills','contains','Python')),
      ('Selected graduation batches',rule('graduation_year','in',[2026,2027])),
      ('CGPA 8 or above',rule('degree_cgpa','gte',8)),
      ('Class 10 at least 80',rule('class10_percentage','gte',80)),
      ('Class 12 at least 80',rule('class12_percentage','gte',80)),
      ('Zero education gap',rule('education_gap_months','eq',0)),
      ('CSE/ECE branches',rule('department','in',['CSE','ECE'])),
      ('Known graduation year',rule('graduation_year','exists')),
      ('At most one backlog',rule('active_backlogs','lte',1)),
      ('CGPA and school performance',both(rule('degree_cgpa','gte',7),rule('class10_percentage','gte',70))),
      ('Backlogs and school performance',both(rule('active_backlogs','eq',0),rule('class12_percentage','gte',70))),
      ('Diploma or Class 12',{'op':'or','children':[rule('diploma_percentage','gte',70),rule('class12_percentage','gte',80)]}),
      ('Graduate academic readiness',both(rule('graduation_year','in',[2026,2027,2028]),rule('degree_cgpa','gte',7.5),rule('historical_backlogs','eq',0))),
    ]

async def concurrent_applications(c,role,result):
    student_tokens=[]
    async with Session() as session:
        role_id=await session.scalar(select(Role.id).where(Role.name=='student'))
        password_hash=hasher.hash('SyntheticConcurrentPassword123!')
        for i in range(1,201):
            user=User(institution_id=ident('campus-a'),name=f'SYNTHETIC Concurrent Student {i}',email=f'concurrent-{i}@synthetic.invalid',password_hash=password_hash)
            session.add(user);await session.flush();session.add(UserRole(user_id=user.id,role_id=role_id))
            sid=str(__import__('uuid').UUID(hashlib.md5(('bench-student-'+str(i)).encode()).hexdigest()))
            student=await session.get(Student,sid);student.user_id=user.id
            student_tokens.append((await issue(session,user,Response()))['access_token'])
        await session.commit()
    semaphore=asyncio.Semaphore(20)
    async def apply(token):
        async with semaphore:
            r=await c.post(ROOT+'/job-roles/'+role['id']+'/apply',json={'idempotency_key':'synthetic-parallel-apply'},headers={'Authorization':'Bearer '+token});assert r.status_code==201,r.text
            retry=await c.post(ROOT+'/job-roles/'+role['id']+'/apply',json={'idempotency_key':'synthetic-parallel-apply'},headers={'Authorization':'Bearer '+token});assert retry.status_code==201 and retry.json()['id']==r.json()['id']
    start=time.perf_counter();await asyncio.gather(*(apply(token)for token in student_tokens))
    result['concurrency']['student_applications']={'users':200,'maximum_in_flight':20,'requests':400,'duplicates':0,'seconds':round(time.perf_counter()-start,3)}

@pytest.mark.skipif(os.environ.get('RELEASE_SIMULATION')!='1',reason='Requires disposable release-validation server')
async def test_twenty_drives_twenty_thousand_students(client,monkeypatch):
    assert settings().database_url.endswith('/placement_test') and ':55434/' not in settings().database_url
    artifact=Path(os.environ['RELEASE_ARTIFACT_DIR']);artifact.mkdir(exist_ok=True)
    monkeypatch.setattr(settings(),'storage_path',str(artifact/'storage'))
    result={'status':'running','transport':'Actual loopback HTTP including auth, SQL, serialization and response body',
        'students':20000,'isolated_foreign_students':1,'drives':[], 'latencies':{},'concurrency':{},
        'hardware':{'processor':platform.processor(),'logical_cpus':os.cpu_count()},'external_messages_sent':0}
    latencies=defaultdict(list);errors=Counter();server=None;server_log=None
    def save(): (artifact/'simulation.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
    async def timing_request(request):request.extensions['release_started']=time.perf_counter()
    async def timing_response(response):
        await response.aread()
        duration=(time.perf_counter()-response.request.extensions['release_started'])*1000
        if response.status_code<400:latencies[response.request.method+' '+response.request.url.path].append(duration)
        else:errors[str(response.status_code)]+=1
    try:
        await eligible_student(client)
        # Complete the named end-to-end candidate with actual API entry/verification.
        async with Session() as session:
            own=await session.get(Student,OWN);degree_id=str(await session.scalar(text('SELECT id FROM student_degree_enrollments WHERE student_id=:id'),{'id':OWN}))
        for number in range(2,9):
            sem=await semester(client,{'id':degree_id},number);sub=await subject(client,sem,'SYN'+str(number));at=await attempt(client,sub)
            await post(client,BASE+'/attempts/'+at['id']+'/verify?expected_version=1',{})
        diploma=await post(client,BASE+'/qualifications',{'qualification_type':'diploma','institution_name':'SYNTHETIC Polytechnic','percentage':85,'education_gap_months':0})
        await post(client,BASE+'/qualifications/'+diploma['id']+'/verify?expected_version=1',{})
        await post(client,BASE+'/skills',{'name':'Python','category':'Programming','proficiency':'advanced'})
        await post(client,BASE+'/guardians',{'relationship':'father','name':'SYNTHETIC Parent'})
        await post(client,BASE+'/contacts',{'contact_type':'email','label':'college_email','value':'synthetic@example.invalid'})
        await post(client,BASE+'/projects',{'title':'SYNTHETIC Capstone','description':'Synthetic simulation evidence'})
        await post(client,BASE+'/internships',{'employer':'SYNTHETIC Labs','position':'Intern','start_date':'2025-01-01','end_date':'2025-02-01'})
        fixture.INSTITUTION=ident('campus-a');fixture.COUNT=19998
        await fixture.run(seed_only=True)
        async with Session() as session:
            await session.execute(text("UPDATE departments SET code='BENCH_CSE' WHERE id=:id"),{'id':fixture.DEPARTMENT})
            for n,code in enumerate(['CSE','IT','ECE','ME','CE']):
                await session.execute(text("INSERT INTO departments(id,institution_id,name,code,created_at,updated_at) VALUES(md5(:code)::uuid,:inst,:code,:code,now(),now()) ON CONFLICT DO NOTHING"),{'code':'SIM-'+code,'inst':ident('campus-a')})
                await session.execute(text("UPDATE departments SET code=:code WHERE id=md5(:seed)::uuid"),{'code':code,'seed':'SIM-'+code})
            # These are deterministic synthetic fixture changes, not operational edits.
            await session.execute(text("UPDATE students SET department_id=md5('SIM-'||(ARRAY['CSE','IT','ECE','ME','CE'])[1+(substring(roll_number from 7)::int%5)])::uuid,expected_graduation_year=2026+(substring(roll_number from 7)::int%3) WHERE roll_number LIKE 'BENCH-%'"))
            await session.execute(text("UPDATE students SET department_id=md5('SIM-CSE')::uuid WHERE id=:id"),{'id':OWN})
            await session.execute(text("UPDATE student_qualifications q SET verification=CASE WHEN (q.qualification_type='class10' AND substring(s.roll_number from 7)::int%13=0) OR (q.qualification_type='class12' AND substring(s.roll_number from 7)::int%17=0) THEN 'pending' ELSE 'verified' END,education_gap_months=CASE WHEN q.qualification_type='class10' THEN substring(s.roll_number from 7)::int%25 ELSE 0 END FROM students s WHERE s.id=q.student_id AND s.roll_number LIKE 'BENCH-%'"))
            await session.execute(text("INSERT INTO student_qualifications(id,institution_id,student_id,data,verification,record_version,qualification_type,institution_name,percentage,education_gap_months,created_at,updated_at) SELECT md5('sim-diploma-'||i)::uuid,:inst,md5('bench-student-'||i)::uuid,'{}','verified',1,'diploma','SYNTHETIC Polytechnic',70+i%20,0,now(),now() FROM generate_series(1,19998)i WHERE i%5=0"),{'inst':ident('campus-a')})
            await session.commit()
        with socket.socket() as sock:sock.bind(('127.0.0.1',0));port=sock.getsockname()[1]
        server_log=(artifact/'http-api.log').open('w',encoding='utf-8')
        server=subprocess.Popen([sys.executable,'-m','uvicorn','backend.app.main:app','--host','127.0.0.1','--port',str(port),'--no-access-log'],stdout=server_log,stderr=server_log,creationflags=subprocess.CREATE_NO_WINDOW if os.name=='nt' else 0)
        async with httpx.AsyncClient(base_url=f'http://127.0.0.1:{port}',timeout=180,event_hooks={'request':[timing_request],'response':[timing_response]}) as c:
            for _ in range(60):
                try:
                    if (await c.get('/api/health')).status_code==200:break
                except httpx.ConnectError:pass
                await asyncio.sleep(.5)
            tokens={}
            for role in ['officer','assistant','student']:
                response=await sign_in(c,role);tokens[role]=response.json()['access_token']
            c.headers['Authorization']='Bearer '+tokens['officer']
            companies=[];contacts=[]
            for n in range(100):
                companies.append(await post(c,ROOT+'/companies',{'name':f'SYNTHETIC Simulation Company {n:03}','status':'active','industry':'Software'}))
                contacts.append(await post(c,ROOT+'/companies/'+companies[-1]['id']+'/contacts',{'full_name':f'SYNTHETIC Recruiter {n}','official_email':f'hr-{n}@synthetic.invalid','is_primary':True}))
            # Every normalized student is checked against an independently derived oracle.
            async with Session() as session:facts=await bulk_facts(session,ident('campus-a'))
            assert len(facts)==20000
            expected={}
            for i in range(1,19999):
                cgpa=(Decimal(6)+Decimal(i%31)/10)*(Decimal(7)/8 if i%7==0 else 1)
                expected[str(__import__('uuid').UUID(hashlib.md5(('bench-student-'+str(i)).encode()).hexdigest()))]={'department':['CSE','IT','ECE','ME','CE'][i%5],'graduation_year':2026+i%3,'class10_percentage':None if i%13==0 else 60+i%41,'class12_percentage':None if i%17==0 else 60+i%41,'degree_cgpa':cgpa.quantize(Decimal('.001'),rounding=ROUND_HALF_EVEN),'active_backlogs':int(i%7==0),'historical_backlogs':int(i%7==0),'education_gap_months':None if i%13==0 or i%17==0 else i%25,'diploma_percentage':70+i%20 if i%5==0 else None,'skills':['Python'],'existing_offers':0}
            # Named candidate facts are independently specified by the API fixture above.
            expected[OWN]={'department':'CSE','graduation_year':2026,'class10_percentage':85,'class12_percentage':85,'degree_cgpa':8,'active_backlogs':0,'historical_backlogs':0,'education_gap_months':0,'diploma_percentage':85,'skills':['Python'],'existing_offers':0}
            expected[PEER]={'skills':[],'existing_offers':0}
            checked=0;outcomes=Counter();first_role=None
            for n,(label,expression) in enumerate(scenarios()):
                # Every opening also requires a known graduation year, as the
                # guided wizard's default job baseline explicitly specifies.
                expression={'op':'and','children':[{'field':'graduation_year','operator':'exists'},expression]}
                actual=Counter();oracle=Counter()
                for sid,record in facts.items():
                    outcome,_=evaluate(expression,record);wanted=predicate(expression,expected[sid])
                    assert outcome is wanted,(label,sid,outcome,wanted)
                    actual['eligible' if outcome is True else 'ineligible' if outcome is False else 'pending']+=1
                    oracle['eligible' if wanted is True else 'ineligible' if wanted is False else 'pending']+=1
                    checked+=1
                outcomes.update(actual)
                company=companies[n]
                job=await post(c,ROOT+'/jobs',{'company_id':company['id'],'job_title':'SYNTHETIC Engineer','job_code':f'SIM-{n}','description':'Synthetic operational simulation vacancy.','recruitment_process':'Technical and HR interviews','vacancies':500,'fixed_compensation':750000,'application_deadline':(now()+timedelta(days=10)).isoformat()})
                drive=await post(c,ROOT+'/drives/wizard',{'drive':{'company_id':company['id'],'hr_contact_id':contacts[n]['id'],'title':f'SYNTHETIC Drive {n:02} — {label}','application_start':(now()-timedelta(days=1)).isoformat(),'application_end':(now()+timedelta(days=10)).isoformat(),'scheduled_at':(now()+timedelta(days=20+n)).isoformat()},'job_opening_ids':[job['id']],'expression':expression,'publish':True})
                detail=(await c.get(ROOT+'/drives/'+drive['id'])).json();role=detail['roles'][0];rule=role['rule']
                preview=await post(c,ROOT+'/rule-sets/'+rule['rule_set_id']+'/preview',{'baseline_version_id':rule['id'],'expression':rule['expression']})
                # Earlier offers only change existing-offer facts; only scenario zero uses them.
                assert preview['counts']=={key:oracle[key] for key in ['eligible','ineligible','pending']},(label,preview['counts'],dict(oracle))
                await post(c,ROOT+'/rule-versions/'+rule['id']+'/evaluate',{'student_ids':[OWN]})
                shortlist=await post(c,ROOT+'/shortlists',{'name':'SYNTHETIC shortlisted candidate','job_role_id':role['id'],'rule_version_id':rule['id'],'student_ids':[OWN],'finalized':True})
                c.headers['Authorization']='Bearer '+tokens['student'];application=await post(c,ROOT+'/job-roles/'+role['id']+'/apply',{'idempotency_key':f'sim-own-{n}'})
                c.headers['Authorization']='Bearer '+tokens['officer']
                if n==0:await concurrent_applications(c,role,result)
                opened=await post(c,ROOT+'/drives/'+drive['id']+'/status',{'status':'applications_open','expected_version':drive['record_version']})
                await post(c,ROOT+'/drives/'+drive['id']+'/status',{'status':'applications_closed','expected_version':opened['record_version']})
                await bulk(c,'application_status',drive['id'],{'application_ids':[application['id']],'status':'shortlisted'})
                for sequence in [1,2]:
                    rnd,interview=await round_candidate(c,drive,role,application,sequence,'technical_interview' if sequence==1 else 'hr_interview',now()+timedelta(days=30+n,hours=sequence))
                    await complete_round(c,drive,interview,'selected' if sequence==2 else 'shortlisted')
                offer=await released_offer(c,application)
                c.headers['Authorization']='Bearer '+tokens['student']
                accepted=await post(c,LIFE+'/offers/'+offer['id']+'/decision',{'status':'accepted','expected_version':offer['record_version']})
                c.headers['Authorization']='Bearer '+tokens['officer']
                joined=await post(c,LIFE+'/offers/'+offer['id']+'/joining',{'status':'joined','joining_date':offer['joining_date'],'expected_version':accepted['record_version']})
                current=(await c.get(ROOT+'/drives/'+drive['id'])).json()
                for status in ['in_progress','completed']:
                    current=await post(c,ROOT+'/drives/'+drive['id']+'/status',{'status':status,'expected_version':current['record_version']})
                result['drives'].append({'scenario':label,'id':drive['id'],'counts':dict(oracle),'shortlist_members':shortlist['member_count'],'rounds':2,'offer':joined['status'],'drive_status':current['status']})
                save();print(f'Simulation drive {n+1}/20 completed',flush=True)
            result['eligibility']={'comparisons':checked,'mismatches':0,'outcomes':dict(outcomes),'oracle':'Independent deterministic fixture formula and three-valued predicate interpreter'}
            # Real grid server-side selection/export stays bound to a filtered cohort.
            query={'filters':{'field':'department','operator':'eq','value':'CSE'},'sorts':[{'field':'name','direction':'asc'}]}
            start=time.perf_counter();grid=await post(c,'/api/v1/grids/students/query',query)
            assert grid['total']==4000
            selection=await post(c,'/api/v1/grids/students/selection',{'query':query})
            response=await c.post('/api/v1/grids/students/export',json={'token':selection['token'],'columns':['name','roll_number','department'],'format':'xlsx'})
            assert response.status_code==202,response.text
            export=response.json()
            for _ in range(300):
                jobs=(await c.get(ROOT+'/exports')).json()['items'];job=next(r for r in jobs if r['id']==export['id'])
                if job['status']in {'ready','failed'}:break
                await asyncio.sleep(.2)
            assert job['status']=='ready'
            download=await c.get(ROOT+'/exports/'+export['id']+'/download');assert download.status_code==200
            workbook=load_workbook(io.BytesIO(download.content),read_only=True);rows=list(workbook.active.values);workbook.close()
            assert len(rows)==4001 and all(r[2]=='CSE'for r in rows[1:])
            result['filtered_export']={'rows':4000,'outside_filter':0,'seconds':round(time.perf_counter()-start,3),'bytes':len(download.content)}
            # Independent database reconciliation: twenty offers, one unique joined student.
            async with Session() as session:
                totals=(await session.execute(text("SELECT count(*) total,count(DISTINCT student_id) unique_students,avg(annual_ctc) average,max(annual_ctc) highest,percentile_cont(0.5) within group(order by annual_ctc) median FROM student_offers WHERE institution_id=:inst AND status='joined'"),{'inst':ident('campus-a')})).mappings().one()
                assert totals['total']==20 and totals['unique_students']==1
                result['analytics_reconciliation']={key:float(value) for key,value in totals.items()}
                assert await session.scalar(select(func.count()).select_from(Student).where(Student.institution_id==ident('campus-a')))==20000
            result['status']='passed'
    finally:
        for path,values in latencies.items():
            ordered=sorted(values);result['latencies'][path]={'samples':len(values),'mean_ms':round(sum(values)/len(values),3),'p95_ms':round(ordered[math.ceil(.95*len(values))-1],3)}
        result['http_negative_status_counts']=dict(errors)
        save()
        if server:
            server.terminate()
            try:server.wait(timeout=15)
            except subprocess.TimeoutExpired:server.kill();server.wait()
        if server_log:server_log.close()
