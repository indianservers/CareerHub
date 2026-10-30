"""Real loopback benchmarks on an isolated, explicitly synthetic institution.

Adds CRM/drive/interview/offer/outbox fixtures; leaves every benchmark user disabled.
"""
import asyncio,json,math,secrets,sys,time,subprocess
from pathlib import Path
from datetime import timedelta
from uuid import uuid5,NAMESPACE_DNS
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import httpx
from fastapi import Response
from sqlalchemy import select,func,update
from sqlalchemy.dialects.postgresql import insert
from backend.app.core import Session,engine
from backend.app.models import Student,Company,User,Role,UserRole,now
from backend.app.security import hasher,issue
from backend.app.operations.models import HR,JobOpening,RuleSet,CalendarEvent
from backend.app.operations.service import save_rule
from backend.app.student360.placement_models import Drive,JobRole,Application,InterviewRound,Interview,Offer,EligibilityRule
from backend.app.communications.models import MessageDelivery
INST=str(uuid5(NAMESPACE_DNS,'placement.synthetic.benchmark.20000'))
def ident(value):return str(uuid5(NAMESPACE_DNS,'placement.phase3.benchmark.'+value))
def summary(values):
 values=sorted(values);return {'samples':len(values),'p50_ms':round(values[(len(values)-1)//2],2),'p95_ms':round(values[math.ceil(.95*len(values))-1],2)}

async def seed():
 password='Bench3!'+secrets.token_urlsafe(24)
 async with Session()as s:
  assert await s.scalar(select(func.count()).select_from(Student).where(Student.institution_id==INST))>=20000
  actor=await s.scalar(select(User).where(User.email=='grid-benchmark.synthetic@campus.local'))
  assert actor and actor.institution_id==INST
  actor.password_hash=hasher.hash(password);actor.active=True
  students=(await s.scalars(select(Student).where(Student.institution_id==INST).order_by(Student.id).limit(1200))).all()
  companies=[];contacts=[];jobs=[];drives=[];roles=[];rounds=[];apps=[];interviews=[];offers=[];messages=[]
  stamp=now()
  for n in range(300):
   cid=ident('company.'+str(n));companies.append({'id':cid,'institution_id':INST,'name':f'SYNTHETIC Phase3 Company {n:03}','normalized_name':f'syntheticphase3company{n:03}','status':'active','record_version':1})
   for h in range(2):contacts.append({'id':ident(f'contact.{n}.{h}'),'institution_id':INST,'company_id':cid,'full_name':f'SYNTHETIC HR {n}-{h}','official_email':f'hr{n}-{h}@synthetic.invalid','record_version':1})
  for n in range(100):
   cid=companies[n]['id'];jid=ident('job.'+str(n));did=ident('drive.'+str(n));rid=ident('role.'+str(n));roundid=ident('round.'+str(n))
   jobs.append({'id':jid,'institution_id':INST,'company_id':cid,'job_title':'SYNTHETIC Software Engineer','job_code':f'PHASE3-{n}','description':'SYNTHETIC benchmark vacancy only','vacancies':100,'application_deadline':stamp+timedelta(days=60),'status':'open','recruitment_process':'Assessment then interview'})
   drives.append({'id':did,'institution_id':INST,'company_id':cid,'title':f'SYNTHETIC Phase3 Drive {n}','status':'in_progress','record_version':1,'application_start':stamp-timedelta(days=10),'application_end':stamp+timedelta(days=30),'scheduled_at':stamp+timedelta(days=60),'eligible_batch_ids':[]})
   roles.append({'id':rid,'institution_id':INST,'drive_id':did,'job_opening_id':jid,'title':'SYNTHETIC Engineer','annual_ctc':600000})
   rounds.append({'id':roundid,'institution_id':INST,'job_role_id':rid,'name':'SYNTHETIC Technical round','sequence':1,'assessment_type':'technical_interview','duration_minutes':30,'maximum_score':100,'passing_score':50,'rubric':[],'status':'planned','record_version':1})
  for n,student in enumerate(students[:1000]):
   appid=ident('app.'+str(n));rid=roles[n%100]['id'];start=stamp+timedelta(days=90,minutes=(n//20)*30)
   apps.append({'id':appid,'institution_id':INST,'student_id':student.id,'job_role_id':rid,'status':'selected'if n<200 else'shortlisted','applied_at':stamp,'record_version':1})
   interviews.append({'id':ident('interview.'+str(n)),'institution_id':INST,'student_id':student.id,'application_id':appid,'round_id':rounds[n%100]['id'],'scheduled_at':start,'ends_at':start+timedelta(minutes=30),'venue':f'SYNTHETIC Hall {n%20}','resource_ids':[],'status':'scheduled','record_version':1})
   if n<200:offers.append({'id':ident('offer.'+str(n)),'institution_id':INST,'student_id':student.id,'application_id':appid,'annual_ctc':300000+n*10000,'fixed_compensation':300000+n*10000,'variable_compensation':0,'joining_bonus':0,'currency':'INR','offered_at':stamp.date(),'status':'released','record_version':1,'released_by':actor.id,'created_by':actor.id,'approved_by':actor.id,'acceptance_deadline':stamp+timedelta(days=30),'joining_date':(stamp+timedelta(days=90)).date()})
   for channel in ['email','in_app']:messages.append({'id':ident('message.'+channel+str(n)),'institution_id':INST,'student_id':student.id,'user_id':student.user_id,'channel':channel,'subject':'SYNTHETIC benchmark notification','body':'SYNTHETIC local benchmark record only','category':'benchmark','status':'local_preview'if channel=='email'else'available','attempts':1})
  for model,rows in [(Company,companies),(HR,contacts),(JobOpening,jobs),(Drive,drives),(JobRole,roles),(InterviewRound,rounds),(Application,apps),(Interview,interviews),(Offer,offers),(MessageDelivery,messages)]:
   for offset in range(0,len(rows),250):await s.execute(insert(model).values(rows[offset:offset+250]).on_conflict_do_nothing())
  # Fresh role permits genuinely new application submissions rather than replay timings.
  drive=Drive(institution_id=INST,company_id=companies[0]['id'],title='SYNTHETIC Phase3 new-application benchmark',status='applications_open',record_version=1,application_start=stamp-timedelta(days=1),application_end=stamp+timedelta(days=20),eligible_batch_ids=[])
  s.add(drive);await s.flush()
  role=JobRole(institution_id=INST,drive_id=drive.id,job_opening_id=jobs[0]['id'],title='SYNTHETIC fresh application role',annual_ctc=600000);s.add(role);await s.flush()
  rules=RuleSet(institution_id=INST,name='SYNTHETIC Phase3 rule',job_role_id=role.id,company_id=companies[0]['id'],created_by=actor.id);s.add(rules);await s.flush();await save_rule(s,actor,rules,{'field':'graduation_year','operator':'exists'})
  candidates=(await s.scalars(select(Student).where(Student.institution_id==INST,Student.user_id.is_not(None)).order_by(Student.id).limit(16))).all()
  tokens=[]
  for student in candidates:
   user=await s.get(User,student.user_id);user.active=True
   tokens.append((await issue(s,user,Response()))['access_token'])
  await s.commit()
  return password,students[0].id,role.id,tokens,rounds[50]['id'],apps[550]['id']

async def main():
 result={'status':'running','scope':'Loopback HTTP including authorization, database and serialization. Query cases: 2 warmups + 20 samples, concurrency 4. Login: 10 sequential samples. Mutation samples create real synthetic records. No external sends.'}
 try:
  password,student,role,tokens,round_id,application_id=await seed()
  hardware=subprocess.run(['powershell','-NoProfile','-Command',"$p3cpu=Get-CimInstance Win32_Processor|Select-Object -First 1;$p3sys=Get-CimInstance Win32_ComputerSystem;@{cpu=$p3cpu.Name;logical_processors=$p3cpu.NumberOfLogicalProcessors;ram_bytes=$p3sys.TotalPhysicalMemory}|ConvertTo-Json -Compress"],capture_output=True,text=True);result['hardware']=json.loads(hardware.stdout)
  async with httpx.AsyncClient(base_url='http://127.0.0.1:8018/api',timeout=180)as client:
   login_values=[]
   for n in range(10):
    start=time.perf_counter();r=await client.post('/auth/login',json={'email':'grid-benchmark.synthetic@campus.local','password':password});r.raise_for_status();login_values.append((time.perf_counter()-start)*1000)
   client.headers['Authorization']='Bearer '+r.json()['access_token'];result['login']=summary(login_values)
   async def call(method,path,data=None):
    start=time.perf_counter();r=await client.request(method,path,json=data);r.raise_for_status();return(time.perf_counter()-start)*1000,r.json()
   cases=[('student_search','POST','/v1/grids/students/query',{'q':'BENCH-123'}),('student_360','GET','/v1/students/'+student+'/360',None),('company_search','POST','/v1/grids/companies/query',{'q':'Phase3 Company 2'}),('grid_sort','POST','/v1/grids/students/query',{'sorts':[{'field':'cgpa','direction':'desc'},{'field':'name','direction':'asc'}]}),('advanced_filter','POST','/v1/grids/students/query',{'filters':{'op':'and','children':[{'field':'cgpa','operator':'gte','value':8},{'field':'status','operator':'eq','value':'active'}]}}),('dashboard','GET','/v1/analytics',None)]
   for label,method,path,data in cases:
    for _ in range(2):await call(method,path,data)
    semaphore=asyncio.Semaphore(4)
    async def measured():
     async with semaphore:return(await call(method,path,data))[0]
    result[label]=summary(await asyncio.gather(*(measured()for _ in range(20))))
    Path('.runtime/phase3-benchmark.json').write_text(json.dumps(result,indent=2));print(label+' measured',flush=True)
   # Full 20k deterministic eligibility preview: smaller concurrency to avoid saturating DB memory.
   async with Session()as s:
    rules=await s.scalar(select(RuleSet).where(RuleSet.institution_id==INST,RuleSet.job_role_id==role))
    baseline=await s.scalar(select(EligibilityRule.id).where(EligibilityRule.rule_set_id==rules.id))
   values=[]
   for _ in range(10):values.append((await call('POST','/v1/operations/rule-sets/'+rules.id+'/preview',{'expression':{'field':'graduation_year','operator':'exists'},'baseline_version_id':baseline}))[0])
   result['eligibility_20000']={**summary(values),'concurrency':1}
   Path('.runtime/phase3-benchmark.json').write_text(json.dumps(result,indent=2));print('eligibility measured',flush=True)
   values=[]
   for token in tokens:
    start=time.perf_counter();r=await client.post('/v1/operations/job-roles/'+role+'/apply',json={'idempotency_key':'phase3-'+secrets.token_hex(8)},headers={'Authorization':'Bearer '+token});r.raise_for_status();values.append((time.perf_counter()-start)*1000)
   result['new_application_submission']={**summary(values),'concurrency':1}
   values=[]
   for n in range(10):
    # Same application cannot be scheduled twice in one round. Use distinct unscheduled candidates via a new round.
    app_index=600+n;rid=ident('round.'+str(app_index%100));aid=ident('app.'+str(app_index))
    async with Session()as s:
     calendar_ids=select(Interview.calendar_event_id).where(Interview.application_id==aid,Interview.round_id==rid)
     await s.execute(update(CalendarEvent).where(CalendarEvent.id.in_(calendar_ids)).values(status='cancelled'))
     await s.execute(update(Interview).where(Interview.application_id==aid,Interview.round_id==rid).values(status='cancelled'))
     await s.execute(update(Application).where(Application.id==aid).values(status='shortlisted'));await s.commit()
    values.append((await call('POST','/v1/lifecycle/interviews/schedule',{'round_id':rid,'application_ids':[aid],'starts_at':(now()+timedelta(days=365,hours=n)).isoformat(),'venue':'SYNTHETIC Phase3 schedule timing '+str(n)}))[0])
   result['interview_scheduling']={**summary(values),'concurrency':1}
   start=time.perf_counter();selection=(await call('POST','/v1/grids/students/selection',{'query':{}}))[1];job=(await call('POST','/v1/grids/students/export',{'token':selection['token'],'columns':['name','roll_number','department','cgpa'],'format':'xlsx'}))[1]
   for _ in range(200):
    rows=(await client.get('/v1/operations/exports')).json()['items'];stored=next(r for r in rows if r['id']==job['id'])
    if stored['status']in ['ready','failed']:break
    await asyncio.sleep(.1)
   assert stored['status']=='ready'
   r=await client.get('/v1/operations/exports/'+job['id']+'/download');r.raise_for_status()
   import io
   from openpyxl import load_workbook
   book=load_workbook(io.BytesIO(r.content),read_only=True);count=sum(1 for _ in book.active.iter_rows());book.close();assert count==20001
   result['excel_export']={'seconds':round(time.perf_counter()-start,3),'rows':20000,'bytes':len(r.content),'validated_rows_including_header':count}
  async with Session()as s:
   result['database_size_bytes']=await s.scalar(select(func.pg_database_size(func.current_database())))
   result['fixture_counts']={model.__tablename__:await s.scalar(select(func.count()).select_from(model).where(model.institution_id==INST))for model in [Student,Company,HR,Drive,Application,Interview,Offer,MessageDelivery]}
  result['status']='complete'
 finally:
  Path('.runtime/phase3-benchmark.json').write_text(json.dumps(result,indent=2))
  async with Session()as s:await s.execute(update(User).where(User.institution_id==INST).values(active=False));await s.commit()
  await engine.dispose()
 Path('.runtime/phase3-benchmark.json').write_text(json.dumps(result,indent=2));print(json.dumps(result,indent=2))
asyncio.run(main())
