"""Clearly fictional CRM fixtures in a separate local college; never sends messages."""
import asyncio,json,secrets,sys
from pathlib import Path
from datetime import timedelta
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import httpx
from sqlalchemy import select
from backend.app.core import Session
from backend.app.models import Institution,User,Role,UserRole,now
from backend.app.security import hasher

async def run():
    target=Path('.runtime/crm-preview-access.json')
    async with Session() as session:
        institution=await session.scalar(select(Institution).where(Institution.code=='SYNTHETIC-CRM'))
        if institution:
            print('Existing synthetic CRM institution and credentials preserved.');return
        institution=Institution(name='SYNTHETIC CRM Preview College',code='SYNTHETIC-CRM',config={'timezone':'Asia/Kolkata'})
        session.add(institution);await session.flush()
        password='Campus9!'+secrets.token_urlsafe(20)
        officer=User(institution_id=institution.id,name='Synthetic CRM Officer',email='crm.preview@campus.local',password_hash=hasher.hash(password))
        session.add(officer);await session.flush();role=await session.scalar(select(Role).where(Role.name=='officer'))
        session.add(UserRole(user_id=officer.id,role_id=role.id));await session.commit()
        accounts={'email':officer.email,'password':password,'institution_id':institution.id,'user_id':officer.id,'synthetic':True}
        target.write_text(json.dumps(accounts,indent=2))
    async with httpx.AsyncClient(base_url='http://127.0.0.1:8018/api',timeout=90) as client:
        async def post(path,data):
            response=await client.post(path,json=data)
            if response.status_code not in {200,201,202}:raise RuntimeError(f'{path}: {response.status_code} {response.text[:400]}')
            return response.json()
        token=await post('/auth/login',{'email':accounts['email'],'password':password});client.headers['Authorization']='Bearer '+token['access_token']
        rows=[]
        for n,(name,industry,city,stage,person,designation) in enumerate([
            ('Northstar Technologies','IT & Software','Hyderabad','active','Meera Rao','Talent Acquisition Lead'),
            ('Nimbus Systems','Cloud Infrastructure','Bengaluru','confirmed','Rohan Mehta','HR Manager'),
            ('Meridian Research','Analytics & AI','Hyderabad','interested','Kavya Nair','Campus Recruiter'),
            ('Vertex Studio','Product Development','Pune','active','Aditya Shah','HR Business Partner'),
            ('Brightwater Analytics','Data & Analytics','Hyderabad','interested','Pooja Reddy','Senior Recruiter'),
            ('Orbit Solutions','FinTech','Bengaluru','active','Vikram Singh','Talent Partner')]):
            company=await post('/v1/operations/companies',{'name':'SYNTHETIC '+name,'website':f'https://synthetic-crm-{n}.example','industry':industry,'headquarters':city,'status':stage,'hiring_status':'active_hiring' if n%2 else 'unknown','relationship_owner_id':accounts['user_id'],'description':'Fictional local preview company; not a real recruiting partner.'})
            contact=await post('/v1/crm/contacts',{'company_id':company['id'],'full_name':person+' (Synthetic)','designation':designation,'official_email':f'recruiter{n}@synthetic.example','business_phone':f'+91 90000 0100{n}','office_location':city,'assigned_owner_id':accounts['user_id'],'is_primary':True})
            call=await post('/v1/crm/calls',{'company_id':company['id'],'contact_id':contact['id'],'direction':'outbound','occurred_at':(now()-timedelta(hours=n,minutes=20)).isoformat(),'duration_seconds':392-n*30,'outcome':'connected' if n%2==0 else 'callback_requested','notes':'Synthetic discussion about campus hiring. Confirm eligibility criteria and tentative drive dates.','request_key':f'synthetic-crm-seed-{n}',
                'follow_up':{'company_id':company['id'],'contact_id':contact['id'],'title':['Share eligible shortlist','Confirm drive dates','Discuss internship openings','Confirm interview slots','Send placement brochure','Review hiring requirements'][n],'due_at':(now()+timedelta(hours=n+2) if n%2==0 else now()-timedelta(days=n)).isoformat(),'assigned_to':accounts['user_id'],'reminder_minutes':30}})
            await post('/v1/crm/notes',{'company_id':company['id'],'contact_id':contact['id'],'notes':'Synthetic note: interested in graduate engineering roles. No email has been sent.'})
            if n<2:
                job=await post('/v1/operations/jobs',{'company_id':company['id'],'job_title':'Synthetic Graduate Engineer Trainee','job_code':f'CRM-QA-{n}','description':'Fictional hiring requirement for local UI validation only.','recruitment_process':'Technical interview and discussion','vacancies':20,'fixed_compensation':'700000','application_deadline':(now()+timedelta(days=45)).isoformat()})
                await post('/v1/operations/drives/wizard',{'drive':{'company_id':company['id'],'hr_contact_id':contact['id'],'title':'SYNTHETIC Campus Hiring Preview','application_start':(now()-timedelta(days=1)).isoformat(),'application_end':(now()+timedelta(days=30)).isoformat(),'scheduled_at':(now()+timedelta(days=35)).isoformat()},'job_opening_ids':[job['id']],'expression':{'field':'graduation_year','operator':'eq','value':2027},'publish':True})
            rows.append({'company_id':company['id'],'contact_id':contact['id']})
        accounts['records']=rows;target.write_text(json.dumps(accounts,indent=2));print('Six fictional CRM companies/contacts created in SYNTHETIC-CRM. No external communication sent.')
asyncio.run(run())
