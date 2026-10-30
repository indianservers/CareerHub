"""Explicit, local-only synthetic fixtures; never a substitute for live AI."""
from decimal import Decimal
from sqlalchemy import select
from fastapi import HTTPException
from ..models import Student,Company,SECTION_MODELS
from ..core import settings
from ..student360.models import Degree,Semester,Subject,Attempt,GradingScheme
from ..operations.router import save_company
from ..operations.schemas import CompanyInput
from .models import Requirement,Source
from .schemas import Criteria,Save
from .engine import digest

async def seed(session,actor,request):
    if not settings().placement_matching_demo or settings().environment=='production':raise HTTPException(403,'Enable PLACEMENT_MATCHING_DEMO explicitly in a local development/test environment')
    existing=(await session.scalars(select(Requirement).where(Requirement.institution_id==actor.institution_id,Requirement.demo==True))).all()
    if existing:
        ids=(await session.scalars(select(Student.id).where(Student.institution_id==actor.institution_id,Student.roll_number.like('MATCH-DEMO-%')))).all()
        return {'requirements':[r.id for r in existing],'student_ids':list(ids),'demo':True,'notice':'Existing labeled fixtures reused; no live AI calls.'}
    companies=[]
    for name,industry in [('DEMO · Software Studio','Software'),('DEMO · Manufacturing Works','Manufacturing')]:
        company=await session.scalar(select(Company).where(Company.institution_id==actor.institution_id,Company.name==name))
        if not company:company=await save_company(session,actor,request,CompanyInput(name=name,industry=industry,tags='placement-matching-demo',notes='LOCAL DEMO: synthetic company. Hiring criteria are fixtures, not live demand.'))
        companies.append(company)
    schemes=[]
    for scale,multiplier in [(10,10),(4,25)]:
        s=GradingScheme(institution_id=actor.institution_id,name=f'DEMO approved {scale}-point conversion',scale=scale,attempt_policy='latest',percentage_multiplier=multiplier,percentage_offset=0);session.add(s);await session.flush();schemes.append(s)
    ids=[]
    for i,name in enumerate(['Pass','Academic fail','Missing results','Active backlog','Historical backlog','Four-point scale']):
        s=Student(institution_id=actor.institution_id,full_name='DEMO Student · '+name,roll_number='MATCH-DEMO-'+str(i+1),registration_number='MATCH-DEMO-'+str(i+1),expected_graduation_year=2027,status='active',record_version=1,current_semester=2)
        session.add(s);await session.flush();ids.append(s.id)
        session.add(SECTION_MODELS['skills'](institution_id=actor.institution_id,student_id=s.id,data={},name='Python',proficiency='intermediate' if i!=2 else None,verification='verified' if i==0 else 'pending',verified_by=actor.id if i==0 else None,record_version=1))
        if i==2:continue
        session.add(SECTION_MODELS['qualifications'](institution_id=actor.institution_id,student_id=s.id,data={},qualification_type='class10',percentage=55 if i==1 else 80,verification='verified',record_version=1))
        scheme=schemes[1] if i==5 else schemes[0]
        degree=Degree(institution_id=actor.institution_id,student_id=s.id,university='DEMO University',grading_scheme_id=scheme.id,start_year=2023,expected_end_year=2027,semester_count=8,entry_semester=1,verification='verified',record_version=1);session.add(degree);await session.flush()
        sem=Semester(institution_id=actor.institution_id,student_id=s.id,degree_enrollment_id=degree.id,grading_scheme_id=scheme.id,number=1,cgpa=Decimal('3.2') if i==5 else Decimal('8'),sgpa=Decimal('3.2') if i==5 else Decimal('8'),verification='verified',record_version=1);session.add(sem);await session.flush()
        sub=Subject(institution_id=actor.institution_id,student_id=s.id,semester_id=sem.id,subject_code='DEMO101',subject_name='DEMO job-related subject',credits=4,maximum_internal_marks=40,maximum_external_marks=60,record_version=1);session.add(sub);await session.flush()
        from datetime import date
        session.add(Attempt(institution_id=actor.institution_id,student_id=s.id,subject_id=sub.id,attempt_number=1,exam_date=date(2026,1,1),internal_marks=30,external_marks=45,grade='F' if i in {3,4} else 'A',grade_points=0 if i in {3,4} else Decimal('3.2') if i==5 else 8,result_status='failed' if i in {3,4} else 'passed',verification='verified',record_version=1))
        if i==4:session.add(Attempt(institution_id=actor.institution_id,student_id=s.id,subject_id=sub.id,attempt_number=2,exam_date=date(2026,6,1),internal_marks=30,external_marks=45,grade='A',grade_points=8,result_status='passed',verification='verified',record_version=1))
    from .router import save_requirement
    requirements=[]
    for i,criteria in enumerate([
        {'role_title':'DEMO Python Graduate','graduation_years':[2027],'academics':[{'level':'class10','unit':'percentage','minimum':60},{'level':'degree','unit':'cgpa','minimum':7,'scale':10}],'active_backlog_limit':0,'historical_backlog_limit':1,'required_skills':[{'name':'Python'}],'preferred_skills':[{'name':'SQL'}]},
        {'role_title':'DEMO Analyst Internship','hiring_type':'internship','graduation_years':[2027],'academics':[{'level':'degree','unit':'percentage','minimum':70}],'active_backlog_limit':0,'historical_backlog_limit':0,'required_skills':[{'name':'Python'}]},
        {'role_title':'DEMO Ambiguous Graduate Role','description':'Good academic record required. Python preferred.','ambiguities':['Good academic record has no stated numeric threshold; clarify with the employer.'],'preferred_skills':[{'name':'Python'}]},
    ]):
        source=None
        if i==2:
            text=criteria['description'];source=Source(institution_id=actor.institution_id,actor_id=actor.id,name='DEMO stored extraction fixture · not live AI',text=text,locations=[{'location':'fixture paragraph 1','text':text}],digest=digest(text),proposal={'criteria':Criteria.model_validate(criteria).model_dump(mode='json'),'evidence':[{'field':'description','excerpt':text,'location':'fixture paragraph 1'}],'missing':['Numeric academic threshold']},extraction_version='local-fixture-1',demo=True);session.add(source);await session.flush()
        row=await save_requirement(session,actor,Save(company_id=companies[0 if i<2 else 1].id,criteria=Criteria.model_validate(criteria),source_id=source.id if source else None),demo=True);requirements.append(row.id)
    await session.commit();return {'requirements':requirements,'student_ids':ids,'demo':True,'notice':'Synthetic fixtures only. Requirements are drafts until an officer approves them. Extraction fixture is stored, not a live AI call.'}
