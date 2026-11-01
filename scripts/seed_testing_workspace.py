"""Repeatable local test fixtures, strictly confined to SYNTHETIC-QA."""
import asyncio
import json
import sys
from datetime import timedelta, date
from pathlib import Path
from uuid import uuid5, NAMESPACE_URL

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from backend.app.main import app  # Register all additive model columns.
from backend.app.core import Session, settings
from backend.app.models import Institution, User, Student, Company, Department, Course, Batch, SECTION_MODELS, now
from backend.app.operations.models import HR, CRMFollowUp, CalendarEvent
from backend.app.student360.placement_models import Drive, JobRole, Application, InterviewRound, Interview
from backend.app.pool.models import Form, FormVersion, FormResponse
from backend.app.pool.schemas import FormInput
from sqlalchemy import select, func


def ident(kind, n):
    return str(uuid5(NAMESPACE_URL, f'campushub/synthetic-qa/testing-v1/{kind}/{n}'))


async def main():
    assert settings().environment != 'production'
    accounts = json.loads(Path('.runtime/phase-test-accounts.json').read_text())
    async with Session() as s:
        inst = await s.get(Institution, accounts['institution_id'])
        assert inst and inst.code == 'SYNTHETIC-QA'
        scope = inst.id
        officer = await s.scalar(select(User).where(User.email == accounts['officer']['email'], User.institution_id == scope))
        assistant = await s.scalar(select(User).where(User.email == accounts['assistant']['email'], User.institution_id == scope))
        assert officer and assistant
        async def add(model, kind, n, **values):
            key = ident(kind, n)
            if not await s.get(model, key):
                s.add(model(id=key, institution_id=scope, **values))
                await s.flush()
            return key
        departments = (await s.scalars(select(Department).where(Department.institution_id == scope))).all()
        course = await s.scalar(select(Course).where(Course.institution_id == scope))
        batch = await add(Batch, 'batch', 0, name='SYNTHETIC Testing 2023–2027', admission_year=2023, graduation_year=2027)
        stamp = now()
        base = (stamp + timedelta(days=1)).replace(hour=4, minute=30, second=0, microsecond=0)
        first = ['Aarav', 'Ananya', 'Ishaan', 'Diya', 'Rohan', 'Kavya', 'Arjun', 'Meera', 'Sai', 'Nisha', 'Vikram']
        last = ['Reddy', 'Sharma', 'Nair', 'Patel', 'Rao', 'Singh', 'Gupta', 'Das', 'Kumar', 'Joshi']
        cities = ['Hyderabad', 'Bengaluru', 'Pune', 'Chennai', 'Mumbai']
        for n in range(220):
            city = cities[n % len(cities)]
            cid = await add(Company, 'company', n, name=f'SYNTHETIC {city} {['Nimbus', 'Vertex', 'Orbit', 'Meridian'][n%4]} Technologies {n+1:03}', normalized_name=f'synthetic-testing-company-{n:03}', website=f'https://company-{n:03}.synthetic.invalid', industry=['Software', 'FinTech', 'Analytics', 'Manufacturing'][n%4], status=['active', 'prospect', 'interested', 'confirmed'][n%4], headquarters=city, description='Fictional company for local testing.', hiring_status='active_hiring', record_version=1, relationship_owner_id=officer.id)
            hr = await add(HR, 'hr', n, company_id=cid, full_name=f'{first[n%11]} {last[n%10]} (Synthetic HR)', official_email=f'hr{n}@synthetic.invalid', designation='Campus Recruiter', is_primary=True, contact_status='active', office_location=city, record_version=1)
            sid = await add(Student, 'student', n, full_name=f'{first[n%11]} {last[(n//11)%10]} (Synthetic {n+1:03})', first_name=first[n%11], last_name=last[(n//11)%10], student_code=f'DEMO-QA-{n+1:04}', roll_number=f'DEMO-QA-{n+1:04}', registration_number=f'DEMO-REG-{n+1:04}', department_id=departments[n%len(departments)].id, course_id=course.id, batch_id=batch, admission_year=2023, expected_graduation_year=2027, date_of_birth=date(2005, n%12+1, n%27+1), admission_mode='regular', enrollment_status='enrolled', profile_verification_status='pending' if n%3 else 'verified', status='active', record_version=1, created_by=officer.id)
            await add(SECTION_MODELS['contacts'], 'email', n, student_id=sid, contact_type='email', label='college_email', value=f'student{n+1:04}@synthetic.invalid', is_primary=True, verification='pending', record_version=1)
            await add(SECTION_MODELS['skills'], 'skill', n, student_id=sid, name=['Python', 'Java', 'SQL', 'Flutter', 'JavaScript'][n%5], category='Programming', proficiency=['beginner', 'intermediate', 'advanced'][n%3], verification='pending', record_version=1)
            due = base + timedelta(days=n%25-5, minutes=(n%12)*30)
            await add(CRMFollowUp, 'task', n, company_id=cid, contact_id=hr, title=f'SYNTHETIC {['Confirm interview slots', 'Review shortlist', 'Share placement brochure', 'Discuss campus hiring'][n%4]} {n+1:03}', due_at=due, assigned_to=assistant.id if n%3==0 else officer.id, created_by=officer.id, priority=['normal', 'high', 'low'][n%3], channel='phone', notes='Dummy task for local testing; no external sending.', status='completed' if n%5==0 else 'pending', completed_at=stamp if n%5==0 else None, completed_by=officer.id if n%5==0 else None, reminder_state='disabled', record_version=1)
            if n < 22:
                did = await add(Drive, 'drive', n, company_id=cid, title=f'SYNTHETIC Graduate Hiring {n+1:02}', status='in_progress', application_start=stamp-timedelta(days=10), application_end=stamp+timedelta(days=25), scheduled_at=base+timedelta(days=30), record_version=1, eligible_batch_ids=[batch])
                rid = await add(JobRole, 'role', n, drive_id=did, title=['Software Engineer', 'Data Analyst', 'Graduate Trainee'][n%3], annual_ctc=450000+n*25000, location=city)
                await add(InterviewRound, 'round', n, job_role_id=rid, name='Technical interview', sequence=1, assessment_type='technical_interview', duration_minutes=30, maximum_score=100, passing_score=60, rubric=[], status='planned', record_version=1)
            role_n = n%22
            application = await add(Application, 'application', n, student_id=sid, job_role_id=ident('role', role_n), status='shortlisted', applied_at=stamp, record_version=1)
            start = base + timedelta(days=n//12, minutes=(n%12)*30)
            event = await add(CalendarEvent, 'calendar', n, drive_id=ident('drive', role_n), title=f'SYNTHETIC Interview {n+1:03} — {first[n%11]}', event_type='interview', starts_at=start, ends_at=start+timedelta(minutes=30), coordinator_id=officer.id, status='scheduled')
            await add(Interview, 'interview', n, student_id=sid, application_id=application, round_id=ident('round', role_n), scheduled_at=start, ends_at=start+timedelta(minutes=30), venue=f'SYNTHETIC Interview Room {n%4+1}', interviewer_name=f'Synthetic Panel {n%4+1}', calendar_event_id=event, status='scheduled', resource_ids=[], record_version=1)
        for n, title in enumerate(['Campus Placement Registration', 'Interview Availability', 'Placement Experience Feedback']):
            data = FormInput(title='SYNTHETIC '+title, description='Dummy form for local testing.', fields=[{'id':'name','type':'short_text','label':'Full name','required':True}, {'id':'email','type':'email','label':'Email','required':True}, {'id':'choice','type':'dropdown','label':['Preferred role','Available slot','Overall experience'][n], 'options':[['Software Engineer','Data Analyst','Graduate Trainee'],['Morning','Afternoon','Either'],['Excellent','Good','Needs improvement']][n]}, {'id':'comments','type':'long_text','label':'Comments'}])
            fields = [f.model_dump(mode='json') for f in data.fields]
            config = data.settings.model_dump(mode='json')
            fid = await add(Form, 'form', n, title=data.title, description=data.description, draft=fields, settings=config, public_token=ident('form-token', n), published_version=1 if n<2 else None, created_by=officer.id, record_version=1)
            if n<2:
                version = await add(FormVersion, 'form-version', n, form_id=fid, version=1, fields=fields, settings={**config, 'title':data.title, 'description':data.description})
                for r in range(20):
                    await add(FormResponse, f'form-response-{n}', r, form_id=fid, version_id=version, fingerprint=f'synthetic-testing-{n}-{r}', values={'name':f'{first[r%11]} (Synthetic)', 'email':f'student{r+1:04}@synthetic.invalid', 'choice':data.fields[2].options[r%3], 'comments':'Sample test response'}, status='pending', elapsed_seconds=30+r)
        await s.commit()
        result = {}
        for model, kind, count in [(Company,'company',220),(Student,'student',220),(CRMFollowUp,'task',220),(Interview,'interview',220),(CalendarEvent,'calendar',220),(Drive,'drive',22),(Form,'form',3)]:
            result[kind] = await s.scalar(select(func.count()).select_from(model).where(model.institution_id==scope, model.id.in_([ident(kind,n) for n in range(count)])))
        Path('.runtime/testing-workspace-seed.json').write_text(json.dumps(result, indent=2))
        print(json.dumps(result, indent=2))


if __name__ == '__main__':
    asyncio.run(main())
