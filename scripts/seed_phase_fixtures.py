"""Create clearly synthetic local QA data in its own institution; never send external messages."""
import asyncio
import io
import json
import secrets
import sys
from datetime import date,timedelta
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import httpx
from sqlalchemy import select
from pypdf import PdfWriter
from backend.app.core import Session
from backend.app.models import Institution,User,Role,UserRole,now
from backend.app.security import hasher


async def run():
    target=Path('.runtime/phase-test-accounts.json')
    async with Session()as session:
        existing=await session.scalar(select(Institution).where(Institution.code=='SYNTHETIC-QA'))
        if existing:
            print('Synthetic QA institution already exists; existing records and credentials preserved.')
            return
        institution=Institution(name='SYNTHETIC QA Institute — Test Data',code='SYNTHETIC-QA')
        session.add(institution);await session.flush()
        password='Campus9!'+secrets.token_urlsafe(16)
        officer=User(institution_id=institution.id,name='Synthetic Placement Officer',email='officer.synthetic@campus.local',password_hash=hasher.hash(password))
        session.add(officer);await session.flush()
        role=await session.scalar(select(Role).where(Role.name=='officer'));session.add(UserRole(user_id=officer.id,role_id=role.id));await session.commit()
    accounts={'officer':{'email':'officer.synthetic@campus.local','password':password},'institution_id':institution.id,'synthetic':True}
    target.write_text(json.dumps(accounts,indent=2))
    async with httpx.AsyncClient(base_url='http://127.0.0.1:8018/api',timeout=90)as client:
        async def post(path,data):
            response=await client.post(path,json=data)
            if response.status_code not in {200,201,202}:raise RuntimeError(f'{path}: {response.status_code} {response.text[:400]}')
            return response.json()
        token=await post('/auth/login',accounts['officer']);client.headers['Authorization']='Bearer '+token['access_token']
        department=await post('/catalog/departments',{'name':'Synthetic Computer Science','code':'CSE'})
        other_department=await post('/catalog/departments',{'name':'Synthetic Electronics','code':'ECE'})
        course=await post('/catalog/courses',{'name':'Synthetic B.Tech','semesters':8})
        batch=await post('/catalog/batches',{'name':'SYNTHETIC 2022–2026','admission_year':2022,'graduation_year':2026})
        scheme=await post('/v1/student-reference/grading-schemes',{'name':'SYNTHETIC credit-weighted / 10 v1','scale':'10','attempt_policy':'latest'})
        assistant_password='Campus9!'+secrets.token_urlsafe(16)
        await post('/users',{'name':'Synthetic PO Assistant','email':'assistant.synthetic@campus.local','password':assistant_password,'role':'assistant'})
        accounts['assistant']={'email':'assistant.synthetic@campus.local','password':assistant_password};target.write_text(json.dumps(accounts,indent=2))
        for index,kind in enumerate(['eligible','ineligible'],1):
            row=await post('/v1/students',{'student_code':f'SYNTHETIC-{index:03}','roll_number':f'SYNTH-{index:03}','university_registration_number':f'SYNTH-REG-{index:03}',
                'first_name':'SYNTHETIC','last_name':'Ananya Student'if index==1 else'Rahul Student','date_of_birth':'2003-03-12','department_id':department['id']if index==1 else other_department['id'],
                'course_id':course['id'],'academic_batch_id':batch['id'],'admission_year':2022,'expected_graduation_year':2026,'admission_mode':'regular'})
            base='/v1/students/'+row['id']
            accounts[kind]={'email':kind+'.synthetic@campus.local','password':'Campus9!'+secrets.token_urlsafe(16),'student_id':row['id']}
            await post('/users',{'name':row['full_name'],**{key:accounts[kind][key]for key in ['email','password']},'role':'student','student_id':row['id']});target.write_text(json.dumps(accounts,indent=2))
            await post(base+'/contacts',{'contact_type':'email','label':'college_email','value':f'synthetic{index}@example.com','is_primary':True})
            await post(base+'/contacts',{'contact_type':'phone','label':'student_mobile','value':f'+91-00000-0000{index}','is_primary':True})
            await post(base+'/guardians',{'relationship':'father','name':'Synthetic Parent','occupation':'Synthetic occupation','phone':'+91-00000-00999','is_primary':True})
            await post(base+'/addresses',{'address_type':'permanent','line1':'SYNTHETIC TEST ADDRESS','city':'Synthetic City','country':'India','postal_code':'000000'})
            for level in ['class10','class12']:
                qualification=await post(base+'/qualifications',{'qualification_type':level,'institution_name':'SYNTHETIC Test School','board_or_university':'Synthetic Board','percentage':'85'if index==1 else'55','passing_year':2019 if level=='class10' else 2021,'education_gap_months':0,'number_of_attempts':1})
                await post(base+'/qualifications/'+qualification['id']+'/verify?expected_version=1',{})
            degree=await post(base+'/degrees',{'university':'SYNTHETIC University','course_id':course['id'],'grading_scheme_id':scheme['id'],'start_year':2022,'expected_end_year':2026,'semester_count':8,'entry_semester':1})
            await post(base+'/degrees/'+degree['id']+'/verify?expected_version=1',{})
            for number in range(1,9):
                sem=await post(base+'/semesters',{'degree_enrollment_id':degree['id'],'number':number,'academic_year':f'{2022+(number-1)//2}-{2023+(number-1)//2}','total_credits':'8','earned_credits':'8','sgpa':'8.5'if index==1 else'6','cgpa':'8.5'if index==1 else'6'})
                await post(base+'/semesters/'+sem['id']+'/verify?expected_version=1',{})
                for subject_number in range(1,3):
                    sub=await post(base+'/subjects',{'semester_id':sem['id'],'subject_code':f'SYN{number}{subject_number:02}','subject_name':f'Synthetic Subject {number}.{subject_number}','credits':'4','maximum_internal_marks':'30','maximum_external_marks':'70'})
                    failed=index==2 and number==1 and subject_number==1
                    attempt=await post(base+'/attempts',{'subject_id':sub['id'],'attempt_number':1,'exam_type':'regular','exam_date':f'{2023+(number-1)//2}-0{1 if number%2 else 6}-01','internal_marks':'25','external_marks':'10'if failed else'60','grade':'F'if failed else'A','grade_points':'0'if failed else'8.5'if index==1 else'6','result_status':'failed'if failed else'passed'})
                    await post(base+'/attempts/'+attempt['id']+'/verify?expected_version=1',{})
            await post(base+'/skills',{'name':'Python','category':'Programming','proficiency':'advanced'if index==1 else'beginner'})
            await post(base+'/projects',{'title':'SYNTHETIC Campus Project','description':'Synthetic fixture for UI verification','technologies':'Python, SQL','repository_url':'https://example.com/synthetic-project'})
            await post(base+'/certifications',{'title':'SYNTHETIC Python Credential','issuer':'Synthetic Training Provider','issue_date':'2025-01-01'})
            writer=PdfWriter();writer.add_blank_page(width=300,height=200);pdf=io.BytesIO();writer.write(pdf)
            uploaded=await client.post(base+'/documents',data={'document_type_code':'degree_certificate'},files={'file':('SYNTHETIC-test-certificate.pdf',pdf.getvalue(),'application/pdf')})
            if uploaded.status_code!=201:raise RuntimeError(uploaded.text)
            await post('/v1/documents/'+uploaded.json()['id']+'/verify',{'status':'verified','expected_version':1,'remarks':'Synthetic QA evidence only'})
            print(f'Synthetic {kind} student with eight semesters prepared.')
        target.write_text(json.dumps(accounts,indent=2))
        print('Synthetic role credentials saved privately in .runtime/phase-test-accounts.json. No external notifications sent.')


asyncio.run(run())
