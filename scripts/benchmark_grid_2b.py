"""HTTP p50/p95 and completed export measurements on SYNTH-BENCH-20K only."""
import asyncio,json,secrets,sys,time,platform,subprocess,statistics,math
from pathlib import Path
from uuid import uuid5,NAMESPACE_DNS
from datetime import timedelta
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import httpx
from sqlalchemy import select,func,case
from sqlalchemy.dialects.postgresql import insert
from backend.app.core import Session,engine
from backend.app.models import User,UserRole,Role,Student,now
from backend.app.security import hasher
from backend.app.student360.models import Degree,Subject,Attempt,AcademicSummary
from backend.app.operations.eligibility import bulk_facts
INST=str(uuid5(NAMESPACE_DNS,'placement.synthetic.benchmark.20000'))
async def main():
 password='Grid9!'+secrets.token_urlsafe(24);email='grid-benchmark.synthetic@campus.local';result={'students':20000,'scope':'Loopback HTTP timings including authentication middleware, JSON serialization and database queries; warmed twice per case; 25 measured requests per case.'}
 async with Session()as session:
  assert await session.scalar(select(func.count()).select_from(Student).where(Student.institution_id==INST))>=20000
  # Populate the existing computed read model from the same verified, configured
  # facts used by the eligibility engine, rather than inventing academic values.
  if '--skip-summary' not in sys.argv:
   facts=await bulk_facts(session,INST)
   degrees=(await session.scalars(select(Degree).where(Degree.institution_id==INST).order_by(Degree.created_at))).all()
   credits=dict((await session.execute(select(Subject.student_id,func.sum(Subject.credits)).where(Subject.institution_id==INST).group_by(Subject.student_id))).all())
   earned=dict((await session.execute(select(Subject.student_id,func.sum(case((Attempt.result_status=='passed',Subject.credits),else_=0))).join(Attempt,Attempt.subject_id==Subject.id).where(Subject.institution_id==INST,Attempt.attempt_number==1).group_by(Subject.student_id))).all())
   rows=[]
   for degree in degrees:
    record=facts[degree.student_id]
    rows.append({'id':str(uuid5(NAMESPACE_DNS,'placement.grid.summary.'+degree.id)),'institution_id':INST,'student_id':degree.student_id,'degree_enrollment_id':degree.id,'cgpa':record['degree_cgpa'],'attempted_credits':credits.get(degree.student_id,0),'earned_credits':earned.get(degree.student_id,0),'active_backlogs':record['active_backlogs'] or 0,'historical_backlogs':record['historical_backlogs'] or 0,'computed_at':now(),'created_at':now(),'updated_at':now(),'record_version':1})
   for offset in range(0,len(rows),500):
    statement=insert(AcademicSummary).values(rows[offset:offset+500]);await session.execute(statement.on_conflict_do_update(index_elements=['degree_enrollment_id'],set_={key:getattr(statement.excluded,key)for key in ['cgpa','attempted_credits','earned_credits','active_backlogs','historical_backlogs','computed_at','updated_at']}))
  user=await session.scalar(select(User).where(User.email==email))
  if not user:user=User(institution_id=INST,email=email,name='SYNTHETIC Grid Benchmark Officer',password_hash=hasher.hash(password),active=False);session.add(user);await session.flush()
  user.password_hash=hasher.hash(password);user.active=True
  role=await session.scalar(select(Role).where(Role.name=='officer'))
  if not await session.get(UserRole,{'user_id':user.id,'role_id':role.id}):session.add(UserRole(user_id=user.id,role_id=role.id))
  await session.commit();user_id=user.id
  Path('.runtime/grid-benchmark-access.json').write_text(json.dumps({'email':email,'password':password,'user_id':user_id}),encoding='utf-8')
 try:
  hardware=subprocess.run(['powershell','-NoProfile','-Command',"$gridCpu=Get-CimInstance Win32_Processor | Select-Object -First 1; $gridSystem=Get-CimInstance Win32_ComputerSystem; @{cpu=$gridCpu.Name;logical_processors=$gridCpu.NumberOfLogicalProcessors;ram_bytes=$gridSystem.TotalPhysicalMemory} | ConvertTo-Json -Compress"],capture_output=True,text=True)
  result['hardware']=json.loads(hardware.stdout)if hardware.returncode==0 else {'platform':platform.platform()}
  async with httpx.AsyncClient(base_url='http://127.0.0.1:8018/api',timeout=120)as client:
   response=await client.post('/auth/login',json={'email':email,'password':password});response.raise_for_status();client.headers['Authorization']='Bearer '+response.json()['access_token']
   async def query(data):
    response=await client.post('/v1/grids/students/query',json=data);response.raise_for_status();return response.json()
   cases={'first_page':{},'indexed_search':{'q':'BENCH-123'},'common_status_filter':{'filters':{'field':'status','operator':'eq','value':'active'}},'academic_filter':{'filters':{'field':'cgpa','operator':'gte','value':8}},'multi_sort':{'sorts':[{'field':'cgpa','direction':'desc'},{'field':'name','direction':'asc'}]},'group_department':{'group':'department'}}
   for label,data in cases.items():
    for _ in range(2):await query(data)
    times=[]
    for _ in range(25):
     start=time.perf_counter();rows=await query(data);times.append((time.perf_counter()-start)*1000)
    result[label]={'p50_ms':round(statistics.median(times),2),'p95_ms':round(sorted(times)[math.ceil(.95*len(times))-1],2),'min_ms':round(min(times),2),'rows':len(rows['items']),'matching':rows['total']}
    print(label,json.dumps(result[label]),flush=True)
   selection=await client.post('/v1/grids/students/selection',json={'query':{}});selection.raise_for_status();token=selection.json()['token'];assert selection.json()['count']==20000
   for fmt in ['csv','xlsx']:
    start=time.perf_counter();response=await client.post('/v1/grids/students/export',json={'token':token,'format':fmt,'columns':['name','roll_number','registration_number','department','cgpa','active_backlogs']});response.raise_for_status();job=response.json()
    for _ in range(400):
     jobs=(await client.get('/v1/operations/exports')).json()['items'];stored=next(row for row in jobs if row['id']==job['id'])
     if stored['status']in ['ready','failed']:break
     await asyncio.sleep(.05)
    assert stored['status']=='ready',stored
    downloaded=await client.get('/v1/operations/exports/'+job['id']+'/download');downloaded.raise_for_status()
    result[fmt+'_export']={'seconds':round(time.perf_counter()-start,3),'rows':stored['row_count'],'bytes':len(downloaded.content)}
    if fmt=='csv':assert len(downloaded.content.decode('utf-8-sig').strip().splitlines())==20001
    else:
     import io
     from openpyxl import load_workbook
     book=load_workbook(io.BytesIO(downloaded.content),read_only=True);assert sum(1 for _ in book.active.values)==20001;book.close()
    print(fmt+'_export',json.dumps(result[fmt+'_export']),flush=True)
 finally:
  async with Session()as session:
   user=await session.get(User,user_id);user.active=False;await session.commit()
  Path('.runtime/grid-benchmark.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
  await engine.dispose()
asyncio.run(main())
