"""Recheck Phase 1.A on the live local API using isolated synthetic accounts."""
import asyncio, io, json
from pathlib import Path
import httpx
from openpyxl import load_workbook

async def run():
    accounts = json.loads(Path('.runtime/phase-test-accounts.json').read_text())
    student_id = accounts['eligible']['student_id']
    base = '/v1/students/' + student_id
    checks = []
    async with httpx.AsyncClient(base_url='http://127.0.0.1:8018/api', timeout=90) as client:
        async def login(role):
            response = await client.post('/auth/login', json={key: accounts[role][key] for key in ['email', 'password']})
            response.raise_for_status(); client.headers['Authorization'] = 'Bearer ' + response.json()['access_token']
        async def get(path):
            response = await client.get(path); response.raise_for_status(); return response.json()
        await login('officer')
        overview = await get(base+'/360')
        academics = await get(base+'/academics')
        assert len(academics['semesters']) == 8 and len(academics['summaries'][0]['semester_summaries']) == 8
        assert overview['academic_summaries'][0]['cgpa'] == '8.500'
        checks.append('Eight semesters, subject marks and computed semester/degree summaries')
        queue = await get('/v1/student-academic-review?verification=verified&q=SYNTHETIC')
        assert queue['total'] >= 16 and queue['can_verify']
        checks.append('Academic review queue')
        gaps = await get(base+'/academic-gaps?q=SYNTHETIC')
        if not gaps['items']:
            response = await client.post(base+'/academic-gaps', json={'start_date': '2021-06-01', 'end_date': '2021-08-01', 'reason': 'SYNTHETIC preparatory study interval', 'impact': 'QA fixture only'})
            response.raise_for_status()
        code = overview['student']['student_code']
        response = await client.post('/v1/students/export', json={'format': 'xlsx', 'student_codes': [code], 'fields': {'qualifications': ['qualification_type', 'percentage'], 'semesters': ['number', 'academic_year']}})
        response.raise_for_status(); workbook = load_workbook(io.BytesIO(response.content))
        assert workbook['semesters'].max_row == 9 and workbook['qualifications'].max_row >= 3
        Path('.runtime/student360-academic-recheck.xlsx').write_bytes(response.content)
        response = await client.post('/v1/students/import/preview', files={'file': ('skills.csv', f'student_code,record_key,name,proficiency\n{code},preview-only,SYNTHETIC dry run skill,beginner\n')}, data={'csv_sheet': 'Skills'})
        response.raise_for_status(); assert not response.json()['errors']
        assert (await get(base+'/skills?q=dry%20run'))['total'] == 0
        checks.append('Selected academic XLSX export and section-specific CSV dry-run rollback')
        documents = await get(base+'/documents')
        certificate = next(row for row in documents['items'] if row['restricted'])
        response = await client.get('/v1/documents/'+certificate['id']+'/download'); response.raise_for_status()
        await login('eligible')
        own = await get(base+'/360'); assert own['permissions']['master'] == []
        assert (await client.patch(base+'?expected_version=1', json={'first_name': 'Forbidden'})).status_code == 403
        assert (await client.get('/v1/students/'+accounts['ineligible']['student_id']+'/360')).status_code == 404
        assert (await client.get('/v1/documents/'+certificate['id']+'/download')).status_code == 403
        skills = await get(base+'/skills?q=Phase1A%20Recheck')
        if skills['items']:
            skill = skills['items'][0]
            response = await client.patch(base+'/skills/'+skill['id']+'?expected_version='+str(skill['record_version']), json={'experience_months': 1})
        else:
            response = await client.post(base+'/skills', json={'name': 'SYNTHETIC Phase1A Recheck', 'proficiency': 'beginner', 'experience_months': 1})
        response.raise_for_status(); skill = response.json(); assert skill['verification'] == 'pending'
        checks.append('Student professional edit, protected identity denial, peer isolation and restricted certificate denial')
        await login('assistant')
        assert not (await get('/v1/student-academic-review'))['can_verify']
        assert (await client.get('/v1/documents/'+certificate['id']+'/download')).status_code == 403
        assert (await client.put('/v1/student-field-permissions', json={'role': 'assistant', 'section': 'master', 'field': 'first_name', 'can_edit': True})).status_code == 403
        checks.append('Assistant review access without verification, policy or restricted file privileges')
        await login('officer')
        response = await client.post(base+'/skills/'+skill['id']+'/verify?expected_version='+str(skill['record_version'])); response.raise_for_status()
        checks.append('Officer verification and persisted activity')
        assert (await get(base+'/activity'))['total'] > 0
    Path('.runtime/student360-recheck.json').write_text(json.dumps({'passed': checks}, indent=2))
    print(json.dumps({'passed': checks}, indent=2))

asyncio.run(run())
