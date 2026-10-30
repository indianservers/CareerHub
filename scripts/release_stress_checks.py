"""Post-simulation stress/reconciliation checks on the same disposable database."""
import asyncio
from collections import Counter
from datetime import timedelta
from decimal import Decimal
import hashlib
import io
import json
import math
import os
from pathlib import Path
import socket
import subprocess
import sys
import time
from uuid import UUID,uuid4

import httpx
from fastapi import Response
from openpyxl import load_workbook
from sqlalchemy import select,text,func
from sqlalchemy.dialects.postgresql import insert

ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT))
from backend.app.main import app
from backend.app.core import Session,settings,engine
from backend.app.models import User,Role,UserRole,Batch,Student,now
from backend.app.security import issue,hasher
from backend.app.student360.models import AcademicSummary
from backend.app.student360.placement_models import Application,JobRole,Offer
from backend.app.communications.models import MessageDelivery,ChannelConfiguration,CommunicationConsent
from backend.app.communications.worker import process
from backend.tests.conftest import ident

ART=Path(os.environ['RELEASE_ARTIFACT_DIR']);INST=ident('campus-a')
assert os.environ.get('RELEASE_SIMULATION')=='1' and settings().database_url.endswith('/placement_test') and ':55434/'not in settings().database_url

def sid(i):return str(UUID(hashlib.md5(('bench-student-'+str(i)).encode()).hexdigest()))
def measurement(values):
    ordered=sorted(values)
    return {'samples':len(values),'mean_ms':round(sum(values)/len(values),3),'p95_ms':round(ordered[math.ceil(.95*len(values))-1],3)}

async def main():
    result={'status':'running','transport':'Loopback HTTP','communication_transport':'Local preview adapter only; no external sends','measurements':{},'concurrency':{}}
    server=None;log=None
    def save():(ART/'stress.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
    try:
        # Test fixtures recreate tables; ensure all current declared lookup
        # indexes exist before measuring this disposable schema.
        from backend.app.core import Base,engine
        import backend.app.student360.directory
        async with engine.begin() as connection:
            def ensure_indexes(sync):
                for table in Base.metadata.tables.values():
                    for index in table.indexes:index.create(sync,checkfirst=True)
            await connection.run_sync(ensure_indexes)
        async with Session() as session:
            assert await session.scalar(select(func.count()).select_from(Student).where(Student.institution_id==INST))==20000
            # Bulk synthetic fixtures must include the computed academic read model.
            rows=[]
            for i in range(1,19999):
                grade=(Decimal(6)+Decimal(i%31)/10)*(Decimal(7)/8 if i%7==0 else 1)
                rows.append({'institution_id':INST,'student_id':sid(i),'degree_enrollment_id':str(UUID(hashlib.md5(('bench-degree-'+str(i)).encode()).hexdigest())),'cgpa':grade.quantize(Decimal('.001')),'attempted_credits':32,'earned_credits':28 if i%7==0 else 32,'active_backlogs':int(i%7==0),'historical_backlogs':int(i%7==0),'computed_at':now(),'record_version':1})
            for offset in range(0,len(rows),500):await session.execute(insert(AcademicSummary).values(rows[offset:offset+500]).on_conflict_do_nothing(index_elements=['degree_enrollment_id']))
            batches=[]
            for year in [2026,2027,2028]:
                batch=await session.get(Batch,ident('stress-batch-'+str(year)))
                if not batch:
                    batch=Batch(id=ident('stress-batch-'+str(year)),institution_id=INST,name=f'SYNTHETIC Batch {year}',admission_year=year-4,graduation_year=year);session.add(batch);await session.flush()
                batches.append(batch)
                await session.execute(text('UPDATE students SET batch_id=:batch WHERE institution_id=:inst AND expected_graduation_year=:year'),{'batch':batch.id,'inst':INST,'year':year})
            # Baseline background population complements the 20 API-completed drives.
            roles=(await session.scalars(select(JobRole).where(JobRole.institution_id==INST).order_by(JobRole.id))).all()
            apps=[]
            for i in range(2000):apps.append({'id':ident('stress-app-'+str(i)),'institution_id':INST,'student_id':sid(201+i%1000),'job_role_id':roles[i//100].id,'status':'submitted','applied_at':now(),'record_version':1})
            for offset in range(0,len(apps),250):await session.execute(insert(Application).values(apps[offset:offset+250]).on_conflict_do_nothing())
            officer=await session.get(User,ident('officer'))
            second=await session.get(User,ident('stress-second-officer'))
            if not second:
                second=User(id=ident('stress-second-officer'),institution_id=INST,name='SYNTHETIC Second Officer',email='second-officer@synthetic.invalid',password_hash=hasher.hash('SyntheticSecondOfficer123!'))
                session.add(second);await session.flush();session.add(UserRole(user_id=second.id,role_id=ident('role.officer')))
            second_token=(await issue(session,second,Response()))['access_token']
            # Queue volumes represent four requested operational communication cases.
            messages=[];expected=Counter();categories=[('eligible',1000),('invitation',500),('reminder',200),('offer',100)]
            for channel in ['email','whatsapp']:
                await session.execute(insert(ChannelConfiguration).values(institution_id=INST,channel=channel,mode='local',enabled=True).on_conflict_do_nothing())
                consents=[{'institution_id':INST,'student_id':sid(i),'channel':channel,'allowed':i%11!=0,'source':'SYNTHETIC stress consent','changed_by':officer.id}for i in range(1,1001)]
                for offset in range(0,len(consents),250):await session.execute(insert(CommunicationConsent).values(consents[offset:offset+250]).on_conflict_do_nothing())
            for category,count in categories:
                for i in range(1,count+1):
                    expected['suppressed' if i%11==0 else 'local_preview']+=1
                    messages.append({'id':ident('stress-message-'+category+'-'+str(i)),'institution_id':INST,'student_id':sid(i),'channel':'email' if i%2 else 'whatsapp','subject':'SYNTHETIC '+category,'body':'SYNTHETIC local-only queue fixture','category':category,'status':'queued'})
            for offset in range(0,len(messages),250):await session.execute(insert(MessageDelivery).values(messages[offset:offset+250]).on_conflict_do_nothing())
            await session.commit()
            message_ids=[m['id'] for m in messages]
        start=time.perf_counter()
        async def drain():
            for _ in range(20):
                async with Session() as session:await process(session,100)
        await asyncio.gather(drain(),drain())
        async with Session() as session:
            messages=(await session.scalars(select(MessageDelivery).where(MessageDelivery.id.in_(message_ids)))).all()
            counts=Counter(m.status for m in messages);assert counts==expected,(counts,expected)
            assert all(m.attempts==1 for m in messages if m.status=='local_preview')
            result['communication_queue']={'messages':1800,'workers':2,'seconds':round(time.perf_counter()-start,3),'statuses':dict(counts),'duplicate_attempts':0,'cases':dict(categories)}
        with socket.socket() as sock:sock.bind(('127.0.0.1',0));port=sock.getsockname()[1]
        log=(ART/'stress-api.log').open('w',encoding='utf-8')
        server=subprocess.Popen([sys.executable,'-m','uvicorn','backend.app.main:app','--host','127.0.0.1','--port',str(port),'--no-access-log'],stdout=log,stderr=log,creationflags=subprocess.CREATE_NO_WINDOW if os.name=='nt' else 0)
        async with httpx.AsyncClient(base_url=f'http://127.0.0.1:{port}/api',timeout=180) as c:
            for _ in range(60):
                try:
                    if(await c.get('/health')).status_code==200:break
                except httpx.ConnectError:pass
                await asyncio.sleep(.5)
            tokens={}
            for role in ['officer','assistant','student']:
                r=await c.post('/auth/login',json={'email':role+'@test.local','password':'TestPassword123!'});r.raise_for_status();tokens[role]=r.json()['access_token']
            c.headers['Authorization']='Bearer '+tokens['officer']
            async def post(path,data,expected_status=(200,201,202)):
                response=await c.post(path,json=data);assert response.status_code in expected_status,(path,response.status_code,response.text[:300]);return response.json()
            simulation_path=ART/'simulation.json'
            simulation=json.loads(simulation_path.read_text(encoding='utf-8'))
            for drive in simulation['drives']:
                response=await c.get('/v1/operations/drives/'+drive['id']);response.raise_for_status();current=response.json()
                if current['status']=='applications_closed':
                    current=await post('/v1/operations/drives/'+drive['id']+'/status',{'status':'in_progress','expected_version':current['record_version']})
                if current['status']=='in_progress':
                    current=await post('/v1/operations/drives/'+drive['id']+'/status',{'status':'completed','expected_version':current['record_version']})
                assert current['status']=='completed'
                drive['drive_status']=current['status']
            simulation_path.write_text(json.dumps(simulation,indent=2),encoding='utf-8')
            result['completed_drives']=len(simulation['drives'])
            companies=(await c.get('/v1/operations/companies')).json()['items'];company=companies[0]
            async def edit(token,suffix):return await c.patch('/v1/operations/companies/'+company['id'],params={'expected_version':company['record_version']},json={'name':'SYNTHETIC Concurrent Company '+suffix,'status':'active'},headers={'Authorization':'Bearer '+token})
            updates=await asyncio.gather(edit(tokens['officer'],'A'),edit(second_token,'B'));assert sorted(r.status_code for r in updates)==[200,409]
            result['concurrency']['company_officers']={'users':2,'statuses':sorted(r.status_code for r in updates),'lost_updates':0}
            shortlists=(await c.get('/v1/operations/shortlists')).json()['items'];shortlist=shortlists[0]
            async def reopen(token):return await c.post('/v1/operations/shortlists/'+shortlist['id']+'/action',json={'action':'reopen' if shortlist['finalized'] else 'finalize','expected_version':shortlist['record_version'],'reason':'SYNTHETIC concurrent review'},headers={'Authorization':'Bearer '+token})
            updates=await asyncio.gather(reopen(tokens['officer']),reopen(second_token));assert sorted(r.status_code for r in updates)==[200,409]
            result['concurrency']['shortlist_officers']={'users':2,'statuses':sorted(r.status_code for r in updates),'lost_updates':0}
            # Baseline: one warmup plus 20 measured requests, at concurrency four.
            cases={'multi_sort':('/v1/grids/students/query',{'sorts':[{'field':'cgpa','direction':'desc'},{'field':'name','direction':'asc'}]}),
              'advanced_filter':('/v1/grids/students/query',{'filters':{'op':'and','children':[{'field':'department','operator':'eq','value':'CSE'},{'field':'cgpa','operator':'gte','value':7}]}}),
              'grouping':('/v1/grids/students/query',{'group':'department'}),
              'search':('/v1/grids/students/query',{'q':'BENCH-123'}),
              'rich_directory':('/v1/student-directory/query',{'size':50,'view':'grid'})}
            for name,(path,payload) in cases.items():
                await post(path,payload)
                semaphore=asyncio.Semaphore(4)
                async def measured():
                    async with semaphore:
                        started=time.perf_counter();await post(path,payload);return(time.perf_counter()-started)*1000
                result['measurements'][name]={**measurement(await asyncio.gather(*(measured()for _ in range(20)))),'concurrency':4}
                save();print(name+' measured',flush=True)
            query={'filters':{'field':'department','operator':'eq','value':'CSE'}}
            saved=(await c.get('/v1/grids/students/views')).json()['items'];prior=next((v for v in saved if v['name']=='SYNTHETIC saved grid'),None)
            view=await post('/v1/grids/students/views',{'name':'SYNTHETIC saved grid','layout':{'columns':['name','roll_number','department'],'query':query,'pins':{'name':'left'}},**({'expected_version':prior['record_version']}if prior else{})})
            assert any(v['id']==view['id']for v in(await c.get('/v1/grids/students/views')).json()['items'])
            result['saved_view']='roundtrip passed'
            # Concurrent exports use two different frozen server-side cohorts.
            all_selection=await post('/v1/grids/students/selection',{'query':{}})
            cse_selection=await post('/v1/grids/students/selection',{'query':query})
            started=time.perf_counter()
            async def queue(token):return await post('/v1/grids/students/export',{'token':token,'columns':['name','roll_number','department'],'format':'xlsx'})
            exports=await asyncio.gather(queue(all_selection['token']),queue(cse_selection['token']))
            for _ in range(300):
                jobs=(await c.get('/v1/operations/exports')).json()['items']
                selected=[next(j for j in jobs if j['id']==e['id'])for e in exports]
                if all(j['status']in {'ready','failed'} for j in selected):break
                await asyncio.sleep(.2)
            assert all(j['status']=='ready'for j in selected)
            downloads=await asyncio.gather(*(c.get('/v1/operations/exports/'+e['id']+'/download')for e in exports))
            sizes=[]
            for response,expected_rows,filtered in zip(downloads,[20000,4000],[False,True]):
                response.raise_for_status();book=load_workbook(io.BytesIO(response.content),read_only=True);rows=list(book.active.values);book.close()
                assert len(rows)==expected_rows+1 and all(r[1]!='B1'for r in rows[1:])
                if filtered:assert all(r[2]=='CSE'for r in rows[1:])
                sizes.append({'rows':expected_rows,'bytes':len(response.content),'outside_scope':0})
            result['concurrent_exports']={'jobs':sizes,'seconds':round(time.perf_counter()-started,3)}
            # Negative ownership and privilege checks use distinct role tokens.
            denied=await c.get('/v1/students/'+sid(1)+'/360',headers={'Authorization':'Bearer '+tokens['student']});assert denied.status_code in {403,404}
            denied=await c.get('/v1/communications/history',headers={'Authorization':'Bearer '+tokens['student']});assert denied.status_code==403
            denied=await c.post('/v1/communications/configuration',json={'channel':'email'},headers={'Authorization':'Bearer '+tokens['assistant']});assert denied.status_code==403
            result['security_negative_cases']=3
            # SQL oracle uses the documented highest-live-offer-per-student definition.
            analytics=(await c.get('/v1/analytics')).json()
            async with Session() as session:
                counts=(await session.execute(text("SELECT count(*) offers,count(DISTINCT student_id) placed FROM student_offers WHERE institution_id=:inst AND status IN ('released','viewed','accepted','joined')"),{'inst':INST})).mappings().one()
                packages=(await session.execute(text("SELECT avg(ctc) average, max(ctc) highest, percentile_cont(.5) within group(order by ctc) median FROM (SELECT student_id,max(annual_ctc) ctc FROM student_offers WHERE institution_id=:inst AND status IN ('released','viewed','accepted','joined') GROUP BY student_id) x"),{'inst':INST})).mappings().one()
                app_count=await session.scalar(select(func.count()).select_from(Application).where(Application.institution_id==INST))
            assert analytics['metrics']['students_placed']==counts['placed'] and analytics['metrics']['offers_released']==counts['offers']
            package=next(p for p in analytics['packages']if p['currency']=='INR')
            for actual,wanted in [('average_ctc','average'),('highest_ctc','highest'),('median_ctc','median')]:assert Decimal(str(package[actual]))==Decimal(str(packages[wanted]))
            result['analytics']={'independent_sql_reconciled':True,'placed_students':counts['placed'],'offers':counts['offers'],'applications':app_count,'packages':{k:float(v)for k,v in packages.items()}}
            result['status']='passed'
    finally:
        save()
        if server:
            server.terminate()
            try:server.wait(timeout=15)
            except subprocess.TimeoutExpired:server.kill();server.wait()
        if log:log.close()
        await engine.dispose()
    print(json.dumps(result,indent=2))

if __name__=='__main__':asyncio.run(main())
