"""Idempotent fixtures confined to the local SYNTHETIC-QA institution."""
import asyncio,json,sys,hashlib,re
from pathlib import Path
from datetime import timedelta,date
from uuid import uuid5,NAMESPACE_URL
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from backend.app.main import app
from backend.app.core import Session,Base,settings
from backend.app.models import now
from sqlalchemy import select,func,update
from scripts.seed_testing_workspace import ident as base_id

def identity(table,n):return str(uuid5(NAMESPACE_URL,f'campushub/synthetic-qa/all-modules-v1/{table}/{n}'))
async def main():
 assert settings().environment!='production'
 accounts=json.loads(Path('.runtime/phase-test-accounts.json').read_text());scope=accounts['institution_id'];stamp=now();counts={}
 async with Session() as s:
  tables=Base.metadata.tables
  inst=(await s.execute(select(tables['institutions']).where(tables['institutions'].c.id==scope))).mappings().one();assert inst['code']=='SYNTHETIC-QA'
  user=(await s.execute(select(tables['users']).where(tables['users'].c.email==accounts['officer']['email'],tables['users'].c.institution_id==scope))).mappings().one();officer=user['id']
  async def add(table,n,**values):
   t=tables[table];key=identity(table,n)
   if not await s.scalar(select(t.c.id).where(t.c.id==key)):
    await s.execute(t.insert().values(id=key,institution_id=scope,**values));counts[table]=counts.get(table,0)+1
   return key
  async def existing(table):return (await s.execute(select(tables[table]).where(tables[table].c.institution_id==scope).limit(1))).mappings().first()
  colleges=[]
  for n in range(12):colleges.append(await add('pool_colleges',n,name=f'SYNTHETIC {['Hyderabad','Bengaluru','Chennai','Pune'][n%4]} Institute {n+1:02}',code=f'DEMO-COL-{n+1:02}',university='SYNTHETIC State University',state=['Telangana','Karnataka','Tamil Nadu','Maharashtra'][n%4]))
  pools=[]
  for n in range(22):
   pool=await add('pool_drive_settings',n,drive_id=base_id('drive',n),code=f'DEMO-POOL-{n+1:03}',description='Fictional campus hiring drive for local testing.',job_title=['Software Engineer','Data Analyst','Graduate Trainee'][n%3],eligibility={'min_cgpa':6.5,'max_active_backlogs':0},stages=['registered','eligible','shortlisted','interview','selected','offered','joined'],open_colleges=True,registration_token=identity('pool-token',n))
   pools.append(pool)
   for k in range(3):await add('drive_participating_colleges',n*3+k,drive_id=pool,college_id=colleges[(n+k)%12],status='approved',coordinator='coordinator@synthetic.invalid',capacity=80)
   opening=await add('company_job_openings',n,company_id=base_id('company',n),job_title=['Software Engineer','Data Analyst','Graduate Trainee'][n%3],job_code=f'DEMO-JOB-{n+1:03}',description='SYNTHETIC graduate opportunity for local testing.',employment_type='full_time',work_arrangement='hybrid',fixed_compensation=450000+n*20000,variable_compensation=0,currency='INR',vacancies=10+n%6,application_deadline=stamp+timedelta(days=30),recruitment_process='Aptitude assessment, technical interview and HR discussion',requirements={'minimum_cgpa':6.5},status='active')
   await add('job_opening_locations',n,job_opening_id=opening,city=['Hyderabad','Bengaluru','Pune'][n%3])
   await add('job_opening_skills',n,job_opening_id=opening,name=['Python','SQL','Java'][n%3],required=True)
   await add('calendar_resources',n,name=f'SYNTHETIC Interview Room {n+1:02}',kind='room',capacity=8)
   await add('company_export_templates',n,company_id=base_id('company',n),name='SYNTHETIC Recruiter shortlist',fields=['full_name','department','cgpa'])
   await add('company_saved_filters',n,user_id=officer,name=f'SYNTHETIC Regional partners {n+1}',filters={'industry':['Software','Analytics'][n%2]})
   await add('placement_communication_drafts',n,drive_id=base_id('drive',n),subject=f'SYNTHETIC Interview invitation {n+1}',body='Local demo draft. Review the scheduled interview in your placement portal.',channel='email',student_ids=[base_id('student',n)],status='draft',created_by=officer)
  for n in range(220):
   student=base_id('student',n);company=base_id('company',n);application=base_id('application',n);interview=base_id('interview',n);degree=['B.Tech (CSE)','MBA','B.Tech (ECE)','MCA'][n%4]
   candidate=await add('external_candidates',n,full_name=f'SYNTHETIC External Candidate {n+1:03}',email=f'external{n+1:03}@synthetic.invalid',mobile=f'9000{n:06}',college_id=colleges[n%12],profile={'degree':degree,'branch':['CSE','Management','ECE','Computer Applications'][n%4],'graduation_year':2025+n%3,'cgpa':round(5.8+(n%40)/10,1),'active_backlogs':n%3,'skills':['Python','SQL'],'city':['Hyderabad','Bengaluru','Chennai','Pune'][n%4]},verified_at=stamp if n%4 else None,review_status=['approved','pending','approved','rejected'][n%4])
   if n%5!=0:
    stage=['registered','eligible','shortlisted','interview','selected','offered','joined','ineligible'][n%8]
    pool_application=await add('pool_drive_applications',n,drive_id=pools[n%22],external_id=candidate,stage='verification_pending',eligibility={'outcome':'ineligible' if stage=='ineligible' else 'eligible','reasons':['Active backlogs'] if stage=='ineligible' else []},record_version=1)
    current=await s.scalar(select(tables['pool_drive_applications'].c.stage).where(tables['pool_drive_applications'].c.id==pool_application))
    if current=='verification_pending' and stage!='registered':
     await s.execute(update(tables['external_candidates']).where(tables['external_candidates'].c.id==candidate).values(verified_at=stamp))
     sequence=['ineligible'] if stage=='ineligible' else ['eligible','shortlisted','interview','selected','offered','joined']
     for next_stage in sequence:
      await s.execute(update(tables['pool_drive_applications']).where(tables['pool_drive_applications'].c.id==pool_application).values(stage=next_stage))
      if next_stage==stage:break
   await add('student_internships',n,student_id=student,data={},verification='verified' if n%3 else 'pending',employer=f'SYNTHETIC Demo Labs {n%10+1}',position='Software Intern',start_date=date(2026,5,1),end_date=date(2026,7,31),work_mode='hybrid',responsibilities='Built a sample campus recruitment dashboard.',record_version=1)
   await add('student_languages',n,student_id=student,language=['English','Telugu','Hindi','Tamil'][n%4],proficiency='professional',can_read=True,can_write=True,can_speak=True)
   await add('student_training',n,student_id=student,title='SYNTHETIC Placement Readiness Program',provider='SYNTHETIC Skills Academy',start_date=date(2026,6,1),end_date=date(2026,7,1),hours=40,assessment_score=65+n%30,outcome='Completed',verification='verified')
   await add('student_achievements',n,student_id=student,title=f'SYNTHETIC Hackathon {n%5+1}',awarded_by='SYNTHETIC Innovation Club',awarded_at=date(2026,8,1),description='Demo achievement for profile testing.',competition='Campus Hackathon',rank=f'{n%3+1}')
   await add('student_work_experience',n,student_id=student,employer='SYNTHETIC Campus Tech Lab',position='Project Associate',start_date=date(2026,1,1),end_date=date(2026,4,30),responsibilities='Built and tested sample applications.')
   await add('student_placement_preferences',n,student_id=student,placement_opt_in=True,preferred_roles=['Software Engineer','Data Analyst','Graduate Trainee'][n%3],preferred_industries='Software, Analytics',preferred_locations='Hyderabad, Bengaluru',relocation_willing=True,work_arrangement='hybrid',expected_salary=500000+n%10*50000,salary_currency='INR')
   await add('student_assessments',n,student_id=student,application_id=application,title='SYNTHETIC Aptitude Assessment',score=55+n%45,maximum_score=100,result='passed' if n%5 else 'failed',interview_id=interview,round_id=base_id('round',n%22))
   if n%4==0:await add('student_backlogs',n,student_id=student,subject=['Engineering Mathematics','Data Structures','Digital Electronics'][n%3],semester=n%6+1,cleared_at=stamp if n%8 else None)
   if n<90:
    await add('interview_attendance',n,interview_id=interview,status=['present','present','late','absent'][n%4],recorded_at=stamp,recorded_by=officer,record_version=1)
    await add('interview_evaluations',n,interview_id=interview,actor_id=officer,scores={'technical':70+n%25},total_score=70+n%25,factual_notes='SYNTHETIC evaluation for local testing.',recommendation='proceed' if n%4 else 'reject',comments_released=False)
   if n<65:
    status=['draft','approved','released','accepted','joined'][n%5];ctc=450000+n*15000
    offer=await add('student_offers',n,student_id=student,application_id=application,annual_ctc=ctc,offered_at=stamp.date(),currency='INR',status=status,fixed_compensation=ctc,variable_compensation=0,joining_bonus=0,offered_location='Hyderabad',joining_date=date(2027,6,1),acceptance_deadline=stamp+timedelta(days=14),created_by=officer,authorized_notes='SYNTHETIC local testing offer.')
    if status in ['accepted','joined']:await add('student_offer_decisions',n,student_id=student,offer_id=offer,decision='accepted',decided_at=stamp)
    if status=='joined':await add('student_joining_status',n,student_id=student,offer_id=offer,status='joined',joining_date=date(2027,6,1))
   if n<40:
    prospect=await add('company_prospects',n,identity=f'synthetic-demo-prospect-{n}',domain=f'prospect{n}.synthetic.invalid',name=f'SYNTHETIC Innovation Labs {n+1:02}',profile={'name':f'SYNTHETIC Innovation Labs {n+1:02}','industry':'Software','city':['Hyderabad','Pune'][n%2],'website':f'https://prospect{n}.synthetic.invalid','description':'Fictional company prospect for local testing.'},owner_id=officer,saved_by=officer,status='saved',tags=['SYNTHETIC','Demo'],notes='Local demo record.')
    await add('company_prospect_sources',n,prospect_id=prospect,provider='manual',external_id=f'demo-{n}',source_url=f'https://prospect{n}.synthetic.invalid',fetched_at=stamp,facts={'name':f'SYNTHETIC Innovation Labs {n+1:02}'})
    recruiter=await add('recruiter_prospects',n,identity=f'synthetic-recruiter-{n}',profile={'full_name':f'SYNTHETIC Recruiter {n+1:02}','name':f'SYNTHETIC Recruiter {n+1:02}','designation':'Campus Recruiter','email':f'recruiter{n}@synthetic.invalid','company_name':f'SYNTHETIC Innovation Labs {n+1:02}'},owner_id=officer,status='saved',origin='manual',tags=['SYNTHETIC'],company_id=company,company_prospect_id=prospect)
    await add('recruiter_sources',n,prospect_id=recruiter,provider='manual',external_id=f'demo-{n}',facts={'name':f'SYNTHETIC Recruiter {n+1:02}'},fetched_at=stamp)
    opportunity=await add('placement_opportunities',n,company_id=company,title=f'SYNTHETIC Graduate Hiring Opportunity {n+1:02}',contact_ids=[base_id('hr',n)],owner_id=officer,stage='researching',next_action='Review hiring requirements',due_at=stamp+timedelta(days=n%7+1),notes='Fictional opportunity for local testing.',created_by=officer,demo=True)
    await add('placement_outreach_drafts',n,opportunity_id=opportunity,actor_id=officer,purpose='introduction',contact_ids=[base_id('hr',n)],subject='SYNTHETIC Campus recruitment partnership',body='Local demo draft. No external messages have been sent.',status='draft')
    watch=await add('placement_watchlists',n,user_id=officer,kind='company',target_id=company,label=f'SYNTHETIC Partner watch {n+1}',paused=True,next_check_at=stamp+timedelta(days=30),in_app=True,digest=False)
    await add('placement_discovery_alerts',n,user_id=officer,watchlist_id=watch,identity=hashlib.sha256(f'demo-alert-{n}'.encode()).hexdigest(),title=f'SYNTHETIC Hiring update {n+1}',evidence={'summary':'Fictional hiring update for local testing.','source':'demo'})
   for table in ['company_notes','company_locations','company_relationship_history']:
    if n<30:await add(table,n,company_id=company,data={'notes':'SYNTHETIC sample partnership discussion','city':'Hyderabad','status':'active','date':stamp.isoformat()})
  for n in range(8):
   await add('form_campaigns',n,form_id=base_id('form',n%2),name=f'SYNTHETIC Registration Campaign {n+1:02}',token=identity('campaign-token',n),active=True)
   await add('pool_saved_views',n,user_id=officer,module='external',name=f'SYNTHETIC External Students {n+1:02}',filters={'graduation_year':2025+n%3})
  for n,name in enumerate(['Python','Java','SQL','React','Data Analysis','Communication','Problem Solving','Machine Learning']):await add('skill_catalog',n,name=name,category='Technical' if n<5 else 'Professional')
  await add('placement_policy_versions',0,version=100,name='SYNTHETIC Demonstration Policy',rules={'max_offers':2},created_by=officer)
  for n in range(3):await add('report_schedules',n,user_id=officer,name=f'SYNTHETIC Saved report schedule {n+1}',report={'dataset':['students','companies','contacts'][n],'columns':['full_name'] if n!=1 else ['name'],'query':{},'format':'xlsx'},interval_minutes=1440,next_run=stamp+timedelta(days=30),enabled=False,email_owner=False)
  from backend.app.matching.schemas import Criteria
  for n in range(22):
   ruleset=await add('eligibility_rule_sets',n,name=f'SYNTHETIC Graduate Eligibility {n+1:02}',company_id=base_id('company',n),is_template=False,created_by=officer)
   rule=await add('drive_eligibility_rules',n,job_role_id=base_id('role',n),rule_set_id=ruleset,version=10,expression={'op':'and','children':[{'field':'graduation_year','operator':'exists'}]},created_by=officer,draft=False)
   requirement=await add('hiring_requirements',n,company_id=base_id('company',n),rule_set_id=ruleset,title=f'SYNTHETIC {['Software Engineer','Data Analyst','Graduate Trainee'][n%3]} Requirement {n+1:02}',owner_id=officer,status='approved',demo=True)
   criteria=Criteria(role_title=f'SYNTHETIC Graduate Role {n+1:02}',open_eligibility=True,hiring_type='full_time',graduation_years=[2027],required_skills=[{'name':['Python','SQL','Java'][n%3]}],preferred_skills=[{'name':'Communication'}],location='Hyderabad',work_mode='hybrid',compensation_min=450000,compensation_max=900000,compensation_period='year',openings=10)
   source=await add('hiring_requirement_sources',n,actor_id=officer,name=f'SYNTHETIC Job Description {n+1:02}',text='Fictional graduate role requiring programming and communication skills.',locations=['Hyderabad'],digest=hashlib.sha256(f'demo-requirement-{n}'.encode()).hexdigest(),demo=True)
   await add('hiring_requirement_versions',n,requirement_id=requirement,number=1,rule_id=rule,data=criteria.model_dump(mode='json'),corrections={},source_id=source,created_by=officer,approved_by=officer,approved_at=stamp)
   await add('placement_matching_activities',n,actor_id=officer,requirement_id=requirement,kind='requirement.demo_created',detail={'source':'synthetic demo seed'})
  await s.commit()
  from backend.app.models import User
  from backend.app.matching.models import Requirement
  from backend.app.matching.schemas import Cohort
  from backend.app.matching import service as matching
  from backend.app.core import engine
  actor=await s.get(User,officer)
  req=await s.get(Requirement,identity('hiring_requirements',0))
  run,created=await matching.enqueue(s,actor,req,Cohort(student_ids=[base_id('student',n) for n in range(220)]))
  if created:await matching.worker(run.job_id,engine)
  totals={}
  for name in sorted(set(re.findall(r"add\('([^']+)'",Path(__file__).read_text()))|{'company_notes','company_locations','company_relationship_history','placement_match_runs','placement_student_matches'}):
   t=tables[name];totals[name]=await s.scalar(select(func.count()).select_from(t).where(t.c.institution_id==scope))
  Path('.runtime/all-modules-demo-seed.json').write_text(json.dumps({'created':counts,'totals':totals},indent=2))
  print(json.dumps({'created':counts,'totals':totals},indent=2))
if __name__=='__main__':asyncio.run(main())
