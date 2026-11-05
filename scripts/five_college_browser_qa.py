"""Local-only five-college browser QA fixtures and HTTP isolation checks.

College registrations and approvals are performed in the live browser first.
This script fills their isolated workspaces through the real local APIs. It never
sends external messages, deletes records, or contacts the production domain.
"""
import argparse
import asyncio
import csv
import io
import json
from datetime import datetime, timedelta, timezone
from pathlib import Path
import statistics
import sys
import time

import httpx
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend.app.core import settings
from sqlalchemy.engine import make_url

ART = ROOT / '.runtime' / 'five-college-browser-qa'
PASSWORD = 'Local-QA-5College-2026!'
COLLEGES = [('aarohan', 'LOCALQA-AAROHAN'), ('vedanta', 'LOCALQA-VEDANTA'),
            ('sahyadri', 'LOCALQA-SAHYADRI'), ('kaveri', 'LOCALQA-KAVERI'), ('himalaya', 'LOCALQA-HIMALAYA')]


def save(path, data):
    path.write_text(json.dumps(data, indent=2, default=str), encoding='utf-8')


class API:
    def __init__(self, key):
        self.key = key
        self.client = httpx.AsyncClient(base_url='http://localhost:8018/api', timeout=120)
        self.timings = []
        self.checks = []

    async def request(self, method, path, data=None, expected=(200, 201, 202), **kwargs):
        started = time.perf_counter()
        response = await self.client.request(method, path, json=data, **kwargs)
        self.timings.append(round((time.perf_counter() - started) * 1000, 2))
        if response.status_code not in expected:
            raise RuntimeError(f'{self.key}: {method} {path} -> {response.status_code}: {response.text[:350]}')
        return response.json() if response.content and 'json' in response.headers.get('content-type', '') else response

    async def login(self, email, password=PASSWORD):
        response = await self.request('POST', '/auth/login', {'email': email, 'password': password})
        self.client.headers['Authorization'] = 'Bearer ' + response['access_token']

    async def get(self, path, **kwargs):
        return await self.request('GET', path, **kwargs)

    async def post(self, path, data=None, **kwargs):
        return await self.request('POST', path, data or {}, **kwargs)


async def seed_college(key, code):
    api = API(key)
    file = ART / (key + '.json')
    state = json.loads(file.read_text()) if file.exists() else {'key': key, 'code': code, 'officer': {'email': f'qa.{key}.officer@example.test', 'password': PASSWORD}, 'students': [], 'drives': []}
    def checkpoint(): save(file, state)
    try:
        await api.login(state['officer']['email'])
        me = await api.get('/me')
        assert me['institution_code'] == code and 'platform.manage' not in me['permissions']
        state.update(institution_id=me['institution_id'], name=me['institution_name'])
        checkpoint()
        catalog = await api.get('/catalog')
        department = next((r for r in catalog['departments'] if r['code'] == 'CSE'), None)
        if not department: department = await api.post('/catalog/departments', {'name': key.title() + ' Computer Science', 'code': 'CSE'})
        other = next((r for r in catalog['departments'] if r['code'] == 'ECE'), None)
        if not other: other = await api.post('/catalog/departments', {'name': key.title() + ' Electronics', 'code': 'ECE'})
        course = next((r for r in catalog['courses'] if r['name'] == 'QA Bachelor of Technology'), None)
        if not course: course = await api.post('/catalog/courses', {'name': 'QA Bachelor of Technology', 'semesters': 8})
        batch = next((r for r in catalog['batches'] if r['name'] == 'QA 2023–2027'), None)
        if not batch: batch = await api.post('/catalog/batches', {'name': 'QA 2023–2027', 'admission_year': 2023, 'graduation_year': 2027})
        refs = await api.get('/v1/student-schema')
        scheme_rows = refs['references']['grading-schemes']
        scheme = next((r for r in scheme_rows if r['name'] == 'QA 10-point grade'), None)
        if not scheme: scheme = await api.post('/v1/student-reference/grading-schemes', {'name': 'QA 10-point grade', 'scale': '10', 'attempt_policy': 'latest'})
        state.update(department_id=department['id'], other_department_id=other['id'], course_id=course['id'], batch_id=batch['id'])
        existing = {r['roll_number']: r for r in (await api.get('/students?size=100'))['items']}
        users = {r['email'] for r in await api.get('/users')}
        for number in range(1, 52):
            roll = f'QA{number:03}'
            row = existing.get(roll)
            if not row:
                row = await api.post('/v1/students', {'first_name': key.title(), 'last_name': f'QA Student {number:03}',
                    'roll_number': roll, 'university_registration_number': f'QA-REG-{number:03}',
                    'student_code': f'{key.upper()}-{number:03}', 'department_id': department['id'] if number % 3 else other['id'],
                    'course_id': course['id'], 'academic_batch_id': batch['id'], 'admission_year': 2023,
                    'expected_graduation_year': 2027, 'admission_mode': 'regular'})
            email = f'qa.{key}.student{number:03}@example.test'
            if email not in users:
                await api.post('/users', {'name': row['full_name'], 'email': email, 'password': PASSWORD, 'role': 'student', 'student_id': row['id']})
                users.add(email)
            saved = next((r for r in state['students'] if r['id'] == row['id']), None)
            if not saved:
                saved = {'id': row['id'], 'name': row['full_name'], 'email': email, 'roll_number': roll, 'password': PASSWORD}
                state['students'].append(saved)
            base = '/v1/students/' + row['id']
            if not saved.get('contact_complete'):
                contacts = (await api.get(base + '/contacts'))['items']
                if not any(c.get('value') == email for c in contacts):
                    await api.post(base + '/contacts', {'contact_type': 'email', 'label': 'college_email', 'value': email, 'is_primary': True})
                saved['contact_complete'] = True
            if number <= 10 and not saved.get('academics_complete'):
                qualifications = (await api.get(base + '/qualifications'))['items']
                for kind in ['class10', 'class12']:
                    qualification = next((q for q in qualifications if q['qualification_type'] == kind), None)
                    if not qualification:
                        qualification = await api.post(base + '/qualifications', {'qualification_type': kind, 'institution_name': key.title() + ' QA School', 'percentage': '85' if number <= 5 else '55', 'education_gap_months': 0})
                    if qualification.get('verification') != 'verified':
                        await api.post(base + '/qualifications/' + qualification['id'] + '/verify?expected_version=' + str(qualification.get('record_version') or 1))
                degrees = (await api.get(base + '/degrees'))['items']
                degree = degrees[0] if degrees else await api.post(base + '/degrees', {'university': key.title() + ' QA University', 'course_id': course['id'], 'grading_scheme_id': scheme['id'], 'start_year': 2023, 'expected_end_year': 2027, 'semester_count': 8, 'entry_semester': 1})
                if degree.get('verification') != 'verified':
                    await api.post(base + '/degrees/' + degree['id'] + '/verify?expected_version=' + str(degree.get('record_version') or 1))
                semesters = (await api.get(base + '/semesters'))['items']
                semester = semesters[0] if semesters else await api.post(base + '/semesters', {'degree_enrollment_id': degree['id'], 'number': 7, 'academic_year': '2026-2027', 'total_credits': '20', 'earned_credits': '20', 'sgpa': '8.5' if number <= 5 else '6.0', 'cgpa': '8.5' if number <= 5 else '6.0'})
                if semester.get('verification') != 'verified':
                    await api.post(base + '/semesters/' + semester['id'] + '/verify?expected_version=' + str(semester.get('record_version') or 1))
                skills = (await api.get(base + '/skills'))['items']
                if not skills:
                    await api.post(base + '/skills', {'name': ['Python', 'Java', 'SQL'][number % 3], 'proficiency': 'advanced' if number <= 5 else 'beginner'})
                saved['academics_complete'] = True
            if number <= 10 and not saved.get('assessment_complete'):
                semesters = (await api.get(base + '/semesters'))['items']
                subjects = (await api.get(base + '/subjects'))['items']
                subject = subjects[0] if subjects else await api.post(base + '/subjects', {
                    'semester_id': semesters[0]['id'], 'subject_code': 'QA-CAPSTONE', 'subject_name': key.title() + ' QA Capstone',
                    'credits': '20', 'maximum_internal_marks': '30', 'maximum_external_marks': '70'})
                attempts = (await api.get(base + '/attempts'))['items']
                attempt = attempts[0] if attempts else await api.post(base + '/attempts', {
                    'subject_id': subject['id'], 'attempt_number': 1, 'exam_type': 'regular', 'exam_date': '2026-11-01',
                    'internal_marks': '25' if number <= 5 else '20', 'external_marks': '60' if number <= 5 else '40',
                    'grade': 'A' if number <= 5 else 'B', 'grade_points': '8.5' if number <= 5 else '6.0', 'result_status': 'passed'})
                if attempt.get('verification') != 'verified':
                    await api.post(base + '/attempts/' + attempt['id'] + '/verify?expected_version=' + str(attempt.get('record_version') or 1))
                saved['assessment_complete'] = True
            checkpoint()
            if number % 10 == 0: print(f'{code}: {number} student accounts prepared', flush=True)
        stamp = datetime.now(timezone.utc)
        for number in range(1, 6):
            if any(d['number'] == number for d in state['drives']): continue
            companies = (await api.get('/v1/operations/companies?size=100'))['items']
            company_name = f'{key.title()} QA Employer {number:02}'
            company = next((r for r in companies if r['name'] == company_name), None)
            if not company:
                company = await api.post('/v1/operations/companies', {'name': company_name, 'industry': ['Software', 'Analytics', 'Engineering', 'Cloud', 'Consulting'][number - 1], 'website': 'https://example.test/' + key + '/' + str(number), 'status': 'active'})
            contacts = (await api.get('/v1/operations/contacts?company_id=' + company['id']))['items']
            hr = contacts[0] if contacts else await api.post('/v1/operations/companies/' + company['id'] + '/contacts', {'full_name': key.title() + ' QA Recruiter ' + str(number), 'official_email': f'qa.{key}.hr{number}@example.test', 'is_primary': True})
            jobs = (await api.get('/v1/operations/jobs?company_id=' + company['id']))['items']
            job = jobs[0] if jobs else await api.post('/v1/operations/jobs', {'company_id': company['id'], 'job_title': ['Software Engineer', 'Data Analyst', 'Graduate Engineer', 'Cloud Associate', 'Business Analyst'][number - 1], 'job_code': f'QA-{number:02}',
                'description': 'Synthetic local browser QA opening. This is not a real recruitment advertisement.',
                'fixed_compensation': str(500000 + number * 100000), 'variable_compensation': '50000', 'vacancies': 10,
                'application_deadline': (stamp + timedelta(days=5 + number)).isoformat(), 'minimum_class10_percentage': '70', 'minimum_class12_percentage': '70', 'minimum_degree_cgpa': '7', 'maximum_active_backlogs': 0, 'graduation_batch': [2027], 'status': 'open'})
            drives = (await api.get('/v1/operations/drives?company_id=' + company['id']))['items']
            drive = drives[0] if drives else await api.post('/v1/operations/drives/wizard', {'drive': {'company_id': company['id'], 'hr_contact_id': hr['id'], 'title': f'{key.title()} QA Campus Drive {number:02}', 'description': 'Local-only synthetic recruitment drive for multi-college isolation testing.', 'academic_year': '2026-2027',
                'application_start': (stamp - timedelta(days=1)).isoformat(), 'application_end': (stamp + timedelta(days=5 + number)).isoformat(), 'scheduled_at': (stamp + timedelta(days=8 + number)).isoformat(), 'mode': ['on_campus', 'online', 'hybrid', 'on_campus', 'online'][number - 1], 'venue': key.title() + ' QA Hall ' + str(number), 'internal_notes': key.upper() + '-STAFF-ONLY-PRIVATE-NOTE'}, 'job_opening_ids': [job['id']], 'publish': True})
            detail = await api.get('/v1/operations/drives/' + drive['id'])
            role = detail['roles'][0]
            evaluation = await api.post('/v1/operations/rule-versions/' + role['rule']['id'] + '/evaluate')
            state['drives'].append({'number': number, 'id': drive['id'], 'title': drive['title'], 'company_id': company['id'], 'company_name': company['name'], 'job_id': job['id'], 'hr_id': hr['id'], 'role_id': role['id'], 'rule_id': role['rule']['id'], 'evaluation_counts': evaluation['counts']})
            checkpoint()
        for drive in state['drives']:
            evaluation = await api.post('/v1/operations/rule-versions/' + drive['rule_id'] + '/evaluate')
            drive['evaluation_counts'] = evaluation['counts']
        state['seed_complete'] = True
        state['api_requests'] = len(api.timings)
        state['api_p50_ms'] = round(statistics.median(api.timings), 2)
        checkpoint()
        print(f'{code}: {len(state["students"])} API-seeded students and {len(state["drives"])} published drives ready; browser-approved enrollments are additional', flush=True)
    finally: await api.client.aclose()


async def check_all():
    states = [json.loads((ART / (key + '.json')).read_text()) for key, _ in COLLEGES]
    results = {'local_only': True, 'checked_at': datetime.now(timezone.utc).isoformat(), 'colleges': [], 'checks': []}
    for own in states:
        api = API(own['key'])
        try:
            await api.login(own['officer']['email'])
            students = await api.get('/students?size=100')
            drives = await api.get('/v1/operations/drives?size=100')
            companies = await api.get('/v1/operations/companies?size=100')
            assert len(students['items']) >= 51 and len(drives['items']) == 5 and len(companies['items']) == 5
            assert all(row['full_name'].startswith(own['key'].title()) for row in students['items'])
            assert all(row['title'].startswith(own['key'].title()) for row in drives['items'])
            export = await api.client.get('/export/students?format=csv')
            assert export.status_code == 200
            export_rows = list(csv.reader(io.StringIO(export.text)))
            assert len(export_rows) == len(students['items']) + 1
            assert own['key'].title() + ' QA Student' in export.text
            for foreign in states:
                if foreign['key'] != own['key']:
                    assert foreign['key'].title() + ' QA Student' not in export.text
            results['checks'].append({'actor': own['key'], 'operation': 'authorized CSV export contains only own college students', 'rows': len(export_rows) - 1, 'actual': 200})
            for foreign in states:
                if foreign['key'] == own['key']: continue
                for path in ['/students/' + foreign['students'][0]['id'], '/v1/students/' + foreign['students'][0]['id'] + '/360', '/v1/operations/drives/' + foreign['drives'][0]['id'], '/v1/operations/companies/' + foreign['drives'][0]['company_id']]:
                    response = await api.client.get(path)
                    assert response.status_code == 404, (own['key'], path, response.status_code)
                    results['checks'].append({'actor': own['key'], 'foreign_college': foreign['key'], 'path': path, 'expected': 404, 'actual': response.status_code})
                response = await api.client.post('/students', json={'full_name': 'Forbidden Foreign Department', 'roll_number': 'FOREIGN', 'registration_number': 'FOREIGN', 'department_id': foreign['department_id']})
                assert response.status_code in {404, 422}
                results['checks'].append({'actor': own['key'], 'foreign_college': foreign['key'], 'operation': 'cross-college student relationship', 'actual': response.status_code})
                foreign_search = await api.get('/students?q=' + foreign['key'].title())
                assert foreign_search['items'] == []
                foreign_export = await api.client.get('/export/students?format=csv&ids=' + foreign['students'][0]['id'])
                assert foreign_export.status_code == 200 and len(list(csv.reader(io.StringIO(foreign_export.text)))) == 1
                response = await api.client.post('/v1/operations/drives/wizard', json={'drive': {'company_id': foreign['drives'][0]['company_id'], 'title': 'Forbidden Foreign Company Drive', 'application_start': datetime.now(timezone.utc).isoformat(), 'application_end': (datetime.now(timezone.utc) + timedelta(days=2)).isoformat(), 'scheduled_at': (datetime.now(timezone.utc) + timedelta(days=3)).isoformat()}, 'job_opening_ids': [foreign['drives'][0]['job_id']], 'publish': False})
                assert response.status_code in {404, 422}, response.text
                results['checks'].append({'actor': own['key'], 'foreign_college': foreign['key'], 'operation': 'foreign search empty, foreign export empty, foreign company drive denied', 'actual': response.status_code})
                response = await api.client.patch('/v1/students/' + foreign['students'][0]['id'] + '?expected_version=1', json={'first_name': 'Forbidden cross-college edit'})
                assert response.status_code == 404, response.text
                response = await api.client.post('/v1/students/' + foreign['students'][0]['id'] + '/skills', json={'name': 'Forbidden cross-college skill', 'proficiency': 'beginner'})
                assert response.status_code == 404
                response = await api.client.post('/v1/operations/drives/' + foreign['drives'][0]['id'] + '/status', json={'status': 'applications_open', 'expected_version': 1})
                assert response.status_code == 404
                results['checks'].append({'actor': own['key'], 'foreign_college': foreign['key'], 'operation': 'foreign student edit, skill insert and drive status change denied', 'actual': 404})
            for path in ['/auth/onboarding/college-requests', '/auth/onboarding/tenants']:
                response = await api.client.get(path)
                assert response.status_code == 403
            student = own['students'][0]
            await api.login(student['email'])
            me = await api.get('/me')
            assert me['student_id'] == student['id'] and me['institution_id'] == own['institution_id']
            opportunities = await api.get('/v1/operations/opportunities?size=100')
            assert len(opportunities['items']) == 5
            assert own['key'].upper() + '-STAFF-ONLY-PRIVATE-NOTE' not in json.dumps(opportunities)
            for path in ['/students', '/users', '/auth/onboarding/student-requests']:
                response = await api.client.get(path)
                assert response.status_code == 403
            assert (await api.client.get('/export/students?format=csv')).status_code == 403
            peer = await api.client.get('/v1/students/' + own['students'][1]['id'] + '/360')
            assert peer.status_code == 404
            for foreign in states:
                if foreign['key'] != own['key']:
                    response = await api.client.post('/v1/operations/job-roles/' + foreign['drives'][0]['role_id'] + '/apply', json={})
                    assert response.status_code == 404
            applications = await api.get('/v1/lifecycle/applications')
            for application in applications['items']:
                assert application['student_id'] == student['id']
            if own.get('enrollment'):
                await api.login(own['enrollment']['email'])
                approved = await api.get('/me')
                assert approved['institution_id'] == own['institution_id'] and approved['student_id']
                assert approved['permissions'] == ['self.read', 'self.write']
                results['checks'].append({'actor': own['key'], 'operation': 'browser-approved student 052 can sign in with only self permissions', 'actual': 200})
            entry = {'name': own['name'], 'code': own['code'], 'students': len(students['items']), 'drives': len(drives['items']), 'companies': len(companies['items']), 'student_opportunities': len(opportunities['items']), 'isolation_pairs': 4, 'status': 'passed', 'evaluations': [d['evaluation_counts'] for d in own['drives']]}
            results['colleges'].append(entry)
            save(ART / 'api-results.json', results)
            print(own['code'] + ': own lists, student permissions and four foreign-college denial matrices passed', flush=True)
        finally: await api.client.aclose()
    results.update(status='passed', total_students=sum(c['students'] for c in results['colleges']), total_drives=sum(c['drives'] for c in results['colleges']))
    save(ART / 'api-results.json', results)


async def prepare_enrollment():
    from sqlalchemy import select
    from backend.app.core import Session
    from backend.app.onboarding import Enrollment
    for key, code in COLLEGES:
        file = ART / (key + '.json')
        state = json.loads(file.read_text())
        email = f'qa.{key}.student052@example.test'
        api = API(key)
        try:
            async with Session() as session:
                row = await session.scalar(select(Enrollment).where(Enrollment.email == email))
                row_id = row.id if row else None
                row_status = row.status if row else None
            if not row:
                signup = await api.post('/auth/onboarding/student-signup', {'name': key.title() + ' QA Student 052', 'email': email, 'password': PASSWORD, 'college_code': code, 'roll_number': 'QA052', 'registration_number': 'QA-REG-052'})
                status = await api.post('/auth/onboarding/status', {'token': signup['receipt']})
                row_id, row_status = status['id'], status['status']
            if row_status == 'verification_pending':
                token = (Path(settings().onboarding_outbox) / (row_id + '.txt')).read_text()
                await api.post('/auth/onboarding/verify-email', {'token': token})
            state['enrollment'] = {'request_id': row_id, 'email': email, 'name': key.title() + ' QA Student 052'}
            save(file, state)
            print(code + ': verified student 052 awaiting browser approval', flush=True)
        finally: await api.client.aclose()


async def main():
    config = settings()
    if config.environment != 'development' or config.external_delivery_enabled or make_url(config.database_url).host not in {'localhost', '127.0.0.1'}:
        raise SystemExit('Use only local development with external delivery disabled')
    ART.mkdir(exist_ok=True, parents=True)
    parser = argparse.ArgumentParser()
    parser.add_argument('mode', choices=['seed', 'check', 'enroll'])
    args = parser.parse_args()
    if args.mode == 'seed':
        # Two concurrent colleges bound password hashing and database pressure.
        semaphore = asyncio.Semaphore(2)
        async def seed(key, code):
            async with semaphore: await seed_college(key, code)
        await asyncio.gather(*(seed(key, code) for key, code in COLLEGES))
    elif args.mode == 'enroll': await prepare_enrollment()
    else: await check_all()


if __name__ == '__main__': asyncio.run(main())
