import asyncio
import io
from decimal import Decimal
import pytest
from openpyxl import Workbook, load_workbook
from pypdf import PdfWriter
from .conftest import sign_in, ident

pytestmark = pytest.mark.asyncio
OWN = ident('own'); PEER = ident('peer')
BASE = '/api/v1/students/' + OWN


async def post(client, path, data):
    response = await client.post(path, json=data)
    assert response.status_code in {200, 201}, response.text
    return response.json()


async def grading(client, policy='latest'):
    return await post(client, '/api/v1/student-reference/grading-schemes', {'name': 'Test '+policy, 'scale': '10', 'attempt_policy': policy})


async def degree(client, scheme, lateral=False):
    return await post(client, BASE+'/degrees', {'university': 'Test University', 'grading_scheme_id': scheme['id'], 'start_year': 2022, 'expected_end_year': 2026, 'semester_count': 8, 'entry_semester': 3 if lateral else 1})


async def semester(client, degree, number=1):
    return await post(client, BASE+'/semesters', {'degree_enrollment_id': degree['id'], 'number': number, 'academic_year': '2022-23'})


async def subject(client, semester, code='CS101'):
    return await post(client, BASE+'/subjects', {'semester_id': semester['id'], 'subject_code': code, 'subject_name': 'Computer Science', 'credits': '4.00', 'maximum_internal_marks': '30', 'maximum_external_marks': '70'})


async def attempt(client, subject, number=1, passed=True, points='8'):
    return await post(client, BASE+'/attempts', {'subject_id': subject['id'], 'attempt_number': number, 'exam_date': f'2024-0{number}-01',
        'internal_marks': '25', 'external_marks': '60' if passed else '10', 'grade': 'A' if passed else 'F', 'grade_points': points if passed else '0', 'result_status': 'passed' if passed else 'failed', 'exam_type': 'regular' if number == 1 else 'supplementary'})


async def test_master_uuid_code_duplicates_and_lateral_admission(client):
    await sign_in(client)
    payload = {'first_name': 'Synthetic', 'last_name': 'Student', 'roll_number': 'NEW001', 'university_registration_number': 'REGNEW', 'lateral_entry_flag': True, 'admission_mode': 'lateral'}
    row = await post(client, '/api/v1/students', payload)
    import uuid
    assert str(uuid.UUID(row['id'])) == row['id']
    assert row['student_code'].startswith('STU-')
    assert row['lateral_entry_flag'] is True
    assert (await client.post('/api/v1/students', json=payload)).status_code == 409
    assert (await client.post('/api/v1/students', json={**payload, 'aadhaar': '1234'})).status_code == 422


async def test_all_qualification_types_exact_marks_validation(client):
    await sign_in(client)
    for kind in ['class10', 'class12', 'intermediate', 'iti', 'diploma', 'undergraduate', 'postgraduate', 'other']:
        row = await post(client, BASE+'/qualifications', {'qualification_type': kind, 'institution_name': 'Test Institute', 'marks_obtained': '478.25', 'maximum_marks': '600', 'percentage': '79.708'})
        assert Decimal(row['marks_obtained']) == Decimal('478.25')
    assert (await client.post(BASE+'/qualifications', json={'qualification_type': 'class10', 'institution_name': 'Test', 'marks_obtained': '601', 'maximum_marks': '600'})).status_code == 422
    assert (await client.post(BASE+'/qualifications', json={'qualification_type': 'class10', 'institution_name': 'Test', 'cgpa': '8.3'})).status_code == 422


async def test_eight_semesters_attempts_backlog_clearance_and_cgpa(client):
    await sign_in(client)
    d = await degree(client, await grading(client))
    for number in range(1, 9):
        s = await semester(client, d, number)
        sub = await subject(client, s)
        if number == 1:
            await attempt(client, sub, 1, False)
            await attempt(client, sub, 2, True, '9')
        else:
            await attempt(client, sub)
    data = (await client.get(BASE+'/academics')).json()
    assert len(data['semesters']) == 8
    assert len(data['attempts']) == 9
    summary = data['summaries'][0]
    assert summary['cgpa'] == '8.125'
    assert summary['percentage'] is None
    assert summary['historical_backlogs'] == 1 and summary['active_backlogs'] == 0
    assert data['backlogs'][0]['number_of_attempts'] == 2
    assert data['backlogs'][0]['clearance_date'] == '2024-02-01'


async def test_subject_marks_limits_and_lateral_semesters(client):
    await sign_in(client)
    d = await degree(client, await grading(client), lateral=True)
    assert (await client.post(BASE+'/semesters', json={'degree_enrollment_id': d['id'], 'number': 1, 'academic_year': '2024'})).status_code == 422
    sub = await subject(client, await semester(client, d, 3))
    response = await client.post(BASE+'/attempts', json={'subject_id': sub['id'], 'attempt_number': 1, 'exam_date': '2024-01-01', 'internal_marks': 31, 'external_marks': 70, 'grade': 'A', 'grade_points': 8, 'result_status': 'passed'})
    assert response.status_code == 422


async def test_multiple_degrees_have_independent_semesters_and_summaries(client):
    await sign_in(client)
    scheme = await grading(client)
    first, second = await degree(client, scheme), await degree(client, scheme)
    first_sem, second_sem = await semester(client, first), await semester(client, second)
    await attempt(client, await subject(client, first_sem), points='8')
    await attempt(client, await subject(client, second_sem), points='9')
    response = await client.post(BASE+'/semesters', json={'degree_enrollment_id': first['id'], 'number': 1, 'academic_year': '2024'})
    assert response.status_code == 409
    data = (await client.get(BASE+'/academics')).json()
    summaries = {row['degree_id']: row for row in data['summaries']}
    assert summaries[first['id']]['cgpa'] == '8.000'
    assert summaries[second['id']]['cgpa'] == '9.000'
    assert summaries[first['id']]['semester_summaries'][0]['sgpa'] == '8.000'


async def test_withheld_supplementary_does_not_clear_backlog(client):
    await sign_in(client)
    sub = await subject(client, await semester(client, await degree(client, await grading(client))))
    await attempt(client, sub, passed=False)
    await post(client, BASE+'/attempts', {'subject_id': sub['id'], 'attempt_number': 2, 'exam_date': '2024-02-01', 'internal_marks': '0', 'external_marks': '0', 'grade': 'W', 'grade_points': '0', 'result_status': 'withheld', 'exam_type': 'supplementary'})
    data = (await client.get(BASE+'/academics')).json()
    assert data['summaries'][0]['current_arrears'] == 1
    assert data['backlogs'][0]['active'] is True
    assert data['backlogs'][0]['reappearance_dates'] == ['2024-02-01']


async def test_private_contact_search_cannot_infer_masked_value(client):
    await sign_in(client)
    await post(client, BASE+'/contacts', {'contact_type': 'email', 'value': 'private@example.com', 'privacy': 'confidential'})
    await post(client, BASE+'/contacts', {'contact_type': 'email', 'value': 'visible@example.com', 'privacy': 'personal'})
    await sign_in(client, 'student')
    data = (await client.get(BASE+'/contacts?q=private')).json()
    assert data['total'] == 0
    data = (await client.get(BASE+'/contacts?q=visible&sort=value')).json()
    assert data['total'] == 1
    assert (await client.get(BASE+'/contacts?sort=DROP%20TABLE')).status_code == 422


async def test_academic_gaps_and_section_filter_permissions(client):
    await sign_in(client)
    gap = await post(client, BASE+'/academic-gaps', {'start_date': '2023-01-01', 'end_date': '2023-06-01', 'reason': 'Synthetic study interruption'})
    assert (await client.get(BASE+'/academic-gaps?q=interruption&verification=pending')).json()['total'] == 1
    await client.post(BASE+'/academic-gaps/'+gap['id']+'/verify?expected_version=1')
    assert (await client.get(BASE+'/academic-gaps?verification=verified')).json()['total'] == 1
    assert (await client.post(BASE+'/academic-gaps', json={'start_date': '2024-01-01', 'end_date': '2023-01-01', 'reason': 'Invalid'})).status_code == 422
    await sign_in(client, 'student')
    assert (await client.patch(BASE+'/academic-gaps/'+gap['id']+'?expected_version=2', json={'reason': 'Unauthorized'})).status_code == 403


async def test_configured_best_attempt_and_conversion_policy(client):
    await sign_in(client)
    assert (await client.post('/api/v1/student-reference/grading-schemes', json={'name': 'Invalid', 'scale': 'oops'})).status_code == 422
    assert (await client.post('/api/v1/student-reference/grading-schemes', json={'name': 'Partial', 'percentage_multiplier': '10'})).status_code == 422
    scheme = await post(client, '/api/v1/student-reference/grading-schemes', {'name': 'Explicit conversion', 'scale': '10', 'attempt_policy': 'best', 'percentage_multiplier': '10', 'percentage_offset': '0'})
    sub = await subject(client, await semester(client, await degree(client, scheme)))
    await attempt(client, sub, points='9')
    await attempt(client, sub, 2, points='8')
    summary = (await client.get(BASE+'/academics')).json()['summaries'][0]
    assert summary['cgpa'] == '9.000' and summary['percentage'] == '90.000'


async def test_student_readonly_professional_fields_and_officer_verification(client):
    await sign_in(client)
    skill = await post(client, BASE+'/skills', {'name': 'Python', 'proficiency': 'advanced'})
    project = await post(client, BASE+'/projects', {'title': 'Synthetic research project'})
    cert = await post(client, BASE+'/certifications', {'title': 'Test Credential', 'issuer': 'Test Provider'})
    assert cert['verification'] == 'pending'
    await sign_in(client,'student')
    assert (await client.get(BASE+'/skills')).json()['total']==1
    assert (await client.post(BASE+'/skills',json={'name':'Java','proficiency':'advanced'})).status_code==403
    assert (await client.post(BASE+'/certifications/'+cert['id']+'/verify?expected_version=1')).status_code == 403
    assert (await client.patch(BASE+'?expected_version=1', json={'first_name': 'Forged'})).status_code == 403
    assert (await client.get('/api/v1/students/'+PEER+'/360')).status_code == 404
    await sign_in(client)
    checked = await post(client, BASE+'/certifications/'+cert['id']+'/verify?expected_version=1', {})
    assert checked['verification'] == 'verified'
    assert (await client.put('/api/v1/student-field-permissions', json={'role': 'student', 'section': 'master', 'field': 'first_name', 'can_edit': True})).status_code == 422


async def test_assistant_explicit_field_grants_and_confidential_masking(client):
    await sign_in(client)
    contact = await post(client, BASE+'/contacts', {'contact_type': 'phone', 'value': '9999999999'})
    guardian = await post(client, BASE+'/guardians', {'relationship': 'father', 'name': 'Synthetic Parent', 'phone': '8888888888'})
    await sign_in(client, 'assistant')
    path = BASE+'/contacts/'+contact['id']+'?expected_version=1'
    assert (await client.patch(path, json={'value': '7777777777'})).status_code == 403
    await sign_in(client)
    assert (await client.put('/api/v1/student-field-permissions', json={'role': 'assistant', 'section': 'contacts', 'field': 'value', 'can_edit': True})).status_code == 200
    await sign_in(client, 'assistant')
    assert (await client.patch(path, json={'value': '7777777777'})).status_code == 200
    assert (await client.post('/api/v1/student-reference/grading-schemes', json={'name': 'Bad'})).status_code == 403
    await sign_in(client, 'student')
    data = (await client.get(BASE+'/guardians')).json()['items'][0]
    assert data['phone'].startswith('••••') and data['phone'] != '8888888888'


async def test_concurrent_updates_and_protected_change_history(client):
    await sign_in(client)
    contact = await post(client, BASE+'/contacts', {'contact_type': 'email', 'value': 'student@example.test'})
    path = BASE+'/contacts/'+contact['id']+'?expected_version=1'
    responses = await asyncio.gather(client.patch(path, json={'label': 'first'}), client.patch(path, json={'label': 'second'}))
    assert sorted(r.status_code for r in responses) == [200, 409]
    activity = (await client.get(BASE+'/activity')).json()
    assert sum(r['action'] == 'update' for r in activity['items']) == 1


async def test_staff_correction_request_approval_updates_protected_record(client):
    await sign_in(client)
    request = await post(client, BASE+'/correction-requests', {'section': 'master', 'field': 'preferred_name', 'proposed_value': {'value': 'Preferred'}, 'reason': 'Correct my preferred name'})
    await sign_in(client)
    checked = await post(client, '/api/v1/correction-requests/'+request['id']+'/review', {'decision': 'approved', 'notes': 'Checked with student'})
    assert checked['status'] == 'approved'
    assert (await client.get(BASE)).json()['preferred_name'] == 'Preferred'


async def test_document_metadata_protection_versions_and_explicit_assistant_access(client, tmp_path, monkeypatch):
    from backend.app.core import settings
    monkeypatch.setattr(settings(), 'storage_path', str(tmp_path))
    writer = PdfWriter(); writer.add_blank_page(width=72, height=72)
    buffer = io.BytesIO(); writer.write(buffer)
    await sign_in(client)
    response = await client.post(BASE+'/documents', files={'file': ('evidence.pdf', buffer.getvalue(), 'application/pdf')}, data={'document_type_code': 'certification_evidence'})
    assert response.status_code == 201, response.text
    row = response.json()
    assert 'storage_key' not in row
    await sign_in(client,'student')
    assert (await client.get('/api/v1/documents/'+row['id']+'/download')).status_code == 403
    metadata = (await client.get(BASE+'/documents')).json()['items'][0]
    assert metadata['can_download'] is False
    await sign_in(client)
    assert (await client.put('/api/v1/student-field-permissions', json={'role': 'assistant', 'section': 'documents', 'field': 'certification_evidence', 'can_read_file': True})).status_code == 200
    await sign_in(client, 'assistant')
    assert (await client.get('/api/v1/documents/'+row['id']+'/download')).status_code == 200
    await sign_in(client)
    claim = await post(client, BASE+'/certifications', {'title': 'Evidence backed claim', 'issuer': 'Synthetic issuer', 'evidence_document_id': row['id']})
    await post(client, BASE+'/certifications/'+claim['id']+'/verify?expected_version=1', {})
    response = await client.post(BASE+'/documents/'+row['id']+'/versions', files={'file': ('revised.pdf', buffer.getvalue(), 'application/pdf')}, data={'expected_version': '1'})
    assert response.status_code == 201
    assert len((await client.get('/api/v1/documents/'+row['id']+'/versions')).json()['versions']) == 2
    assert (await client.get(BASE+'/certifications')).json()['items'][0]['verification'] == 'pending'


async def test_academic_review_queue_scoping_and_student_denial(client):
    await sign_in(client)
    await semester(client, await degree(client, await grading(client)))
    response = await client.get('/api/v1/student-academic-review?q=Own&verification=pending')
    assert response.status_code == 200 and response.json()['total'] == 1
    assert response.json()['can_verify'] is True
    await sign_in(client, 'assistant')
    assert (await client.get('/api/v1/student-academic-review')).json()['can_verify'] is False
    await sign_in(client, 'student')
    assert (await client.get('/api/v1/student-academic-review')).status_code == 403


async def test_all_professional_family_sections_support_typed_crud(client):
    await sign_in(client)
    sections = {
        'contacts': {'contact_type': 'phone', 'value': '9999999999'},
        'guardians': {'relationship': 'mother', 'name': 'Synthetic Guardian'},
        'addresses': {'address_type': 'hostel', 'line1': 'Synthetic Hostel', 'city': 'Synthetic City', 'country': 'India'},
        'emergency-contacts': {'name': 'Synthetic Emergency', 'relationship': 'guardian', 'phone': '9999999998'},
        'internships': {'employer': 'Synthetic Employer', 'position': 'Intern', 'start_date': '2024-01-01'},
        'work-experience': {'employer': 'Synthetic Employer', 'position': 'Engineer', 'start_date': '2024-01-01'},
        'languages': {'language': 'English', 'proficiency': 'fluent'},
        'achievements': {'title': 'Synthetic Award'},
        'extracurricular-activities': {'title': 'Synthetic Club'},
        'training': {'title': 'Synthetic Training', 'provider': 'Synthetic Provider'},
    }
    for section, values in sections.items():
        row = await post(client, BASE+'/'+section, values)
        field = next(iter(values))
        response = await client.patch(BASE+'/'+section+'/'+row['id']+'?expected_version=1', json={field: values[field]})
        assert response.status_code == 200, response.text
        assert (await client.delete(BASE+'/'+section+'/'+row['id']+'?expected_version=2')).status_code == 200
        assert (await client.get(BASE+'/'+section)).json()['total'] == 0


async def test_csv_section_selection_and_export_student_scope(client):
    await sign_in(client)
    student = await post(client, '/api/v1/students', {'student_code': 'CSV-TARGET', 'roll_number': 'CSV1', 'university_registration_number': 'CSVREG1', 'first_name': 'CSV Synthetic'})
    content = 'student_code,record_key,name,proficiency\nCSV-TARGET,python,Python,advanced\n'
    response = await client.post('/api/v1/students/import/preview', files={'file': ('skills.csv', content)}, data={'csv_sheet': 'Skills'})
    assert response.status_code == 200 and not response.json()['errors']
    await post(client, '/api/v1/students/import/commit', {'job_id': response.json()['id']})
    response = await client.post('/api/v1/students/export', json={'format': 'csv', 'student_codes': ['CSV-TARGET'], 'fields': {'skills': ['name', 'proficiency']}})
    assert response.status_code == 200
    assert 'Python' in response.text and response.text.count('CSV-TARGET') == 1
    assert (await client.post('/api/v1/students/export', json={'format': 'unsupported', 'fields': {'master': ['first_name']}})).status_code == 422


async def test_import_rejects_ambiguous_headers_and_unsupported_files(client):
    await sign_in(client)
    for filename, text in [('students.csv', 'student_code,student_code\nA,B\n'), ('students.csv', 'student_code,first_name\nA,B,C\n'), ('students.txt', 'student_code,first_name\nA,B\n')]:
        response = await client.post('/api/v1/students/import/preview', files={'file': (filename, text)})
        assert response.status_code == 422, response.text


async def test_linked_workbook_dry_run_rollback_idempotency_and_export(client):
    await sign_in(client)
    workbook = Workbook(); master = workbook.active; master.title = 'Student master'
    master.append(['student_code', 'first_name', 'roll_number', 'university_registration_number'])
    master.append(['IMPORT-1', 'Import Test', 'IM1', 'REGIM1'])
    skills = workbook.create_sheet('Skills'); skills.append(['student_code', 'record_key', 'name', 'proficiency'])
    skills.append(['IMPORT-1', 'python', 'Python', 'advanced'])
    output = io.BytesIO(); workbook.save(output)
    preview = await client.post('/api/v1/students/import/preview', files={'file': ('students.xlsx', output.getvalue())})
    assert preview.status_code == 200, preview.text
    assert preview.json()['errors'] == []
    assert (await client.get('/api/v1/students?q=IMPORT-1')).json()['total'] == 0
    committed = await post(client, '/api/v1/students/import/commit', {'job_id': preview.json()['id']})
    assert committed['status'] == 'committed' and committed['summary']['created'] == 2
    again = await post(client, '/api/v1/students/import/commit', {'job_id': preview.json()['id']})
    assert again['id'] == committed['id']
    assert (await client.get('/api/v1/students?q=IMPORT-1')).json()['total'] == 1
    exported = await client.post('/api/v1/students/export', json={'fields': {'master': ['student_code', 'first_name'], 'skills': ['name', 'proficiency']}})
    assert exported.status_code == 200
    assert load_workbook(io.BytesIO(exported.content)).sheetnames == ['master', 'skills']


async def test_linked_import_error_rolls_back_and_partial_is_explicit(client):
    await sign_in(client)
    text = 'student_code,first_name,roll_number,university_registration_number\nIMP1,Valid Student,NEW,REGNEW\nIMP2,,BAD,REGBAD\n'
    preview = await client.post('/api/v1/students/import/preview', files={'file': ('students.csv', text)})
    assert len(preview.json()['errors']) == 1
    result = await post(client, '/api/v1/students/import/commit', {'job_id': preview.json()['id']})
    assert result['status'] == 'validation_failed'
    assert (await client.get('/api/v1/students?q=IMP1')).json()['total'] == 0
    partial = await client.post('/api/v1/students/import/preview', files={'file': ('students.csv', text)}, data={'partial_success': 'true'})
    result = await post(client, '/api/v1/students/import/commit', {'job_id': partial.json()['id']})
    assert result['status'] == 'committed' and len(result['errors']) == 1
    assert (await client.get('/api/v1/students?q=IMP1')).json()['total'] == 1


async def test_complete_eight_semester_workbook_links_attempts_and_exports(client):
    await sign_in(client)
    scheme = await grading(client)
    book = Workbook(); book.remove(book.active)
    def sheet(name, headers, rows):
        page = book.create_sheet(name); page.append(headers)
        for row in rows: page.append(row)
    sheet('Student master', ['student_code', 'first_name', 'roll_number', 'university_registration_number'], [['LINKED-8', 'Synthetic Full Academic Import', 'LINK8', 'REG-LINK8']])
    sheet('Degree', ['student_code', 'record_key', 'university', 'grading_scheme_id', 'start_year', 'expected_end_year'], [['LINKED-8', 'degree', 'Synthetic University', scheme['id'], 2022, 2026]])
    sheet('Semesters', ['student_code', 'record_key', 'degree_key', 'number', 'academic_year'], [['LINKED-8', f'sem-{n}', 'degree', n, '2023-24'] for n in range(1, 9)])
    sheet('Subjects', ['student_code', 'record_key', 'semester_key', 'subject_code', 'subject_name', 'credits', 'maximum_internal_marks', 'maximum_external_marks'], [['LINKED-8', f'sub-{n}', f'sem-{n}', f'CS{n}', f'Synthetic Subject {n}', '4', '30', '70'] for n in range(1, 9)])
    attempts = [['LINKED-8', f'attempt-{n}-1', f'sub-{n}', 1, '2024-01-01', '20', '50' if n != 1 else '10', 'A' if n != 1 else 'F', '8' if n != 1 else '0', 'passed' if n != 1 else 'failed'] for n in range(1, 9)]
    attempts.append(['LINKED-8', 'attempt-1-2', 'sub-1', 2, '2024-02-01', '25', '60', 'A+', '9', 'passed'])
    sheet('Backlogs', ['student_code', 'record_key', 'subject_key', 'attempt_number', 'exam_date', 'internal_marks', 'external_marks', 'grade', 'grade_points', 'result_status'], attempts)
    output = io.BytesIO(); book.save(output)
    response = await client.post('/api/v1/students/import/preview', files={'file': ('academic.xlsx', output.getvalue())})
    assert response.status_code == 200 and response.json()['errors'] == [], response.text
    assert (await client.get('/api/v1/students?q=LINKED-8')).json()['total'] == 0
    result = await post(client, '/api/v1/students/import/commit', {'job_id': response.json()['id']})
    assert result['summary']['created'] == 27
    owner = (await client.get('/api/v1/students?q=LINKED-8')).json()['items'][0]
    data = (await client.get('/api/v1/students/'+owner['id']+'/academics')).json()
    assert len(data['semesters']) == 8 and len(data['attempts']) == 9
    assert data['summaries'][0]['cgpa'] == '8.125'
    assert data['backlogs'][0]['clearance_date'] == '2024-02-01'
    response = await client.post('/api/v1/students/export', json={'student_ids': [owner['id']], 'fields': {'semesters': ['number', 'academic_year'], 'attempts': ['attempt_number', 'result_status']}})
    assert response.status_code == 200
    exported = load_workbook(io.BytesIO(response.content))
    assert exported['semesters'].max_row == 9 and exported['attempts'].max_row == 10


async def test_placement_details_and_unique_joined_companies(client):
    from backend.app.main import app
    from backend.app.core import db
    from backend.app.models import Company, now
    from backend.app.student360.placement_models import Drive, JobRole, Application, Offer, JoiningStatus
    from datetime import date
    dependency = app.dependency_overrides[db]()
    session = await anext(dependency)
    try:
        institution = ident('campus-a')
        company = Company(institution_id=institution, name='Synthetic Placement History', normalized_name='syntheticplacementhistory')
        session.add(company); await session.flush()
        drive = Drive(institution_id=institution, company_id=company.id, title='Synthetic Drive')
        session.add(drive); await session.flush()
        for n in range(2):
            role = JobRole(institution_id=institution, drive_id=drive.id, title=f'Synthetic Role {n}')
            session.add(role); await session.flush()
            application = Application(institution_id=institution, student_id=OWN, job_role_id=role.id, status='selected', applied_at=now())
            session.add(application); await session.flush()
            offer = Offer(institution_id=institution, student_id=OWN, application_id=application.id, annual_ctc=700000, offered_at=date(2026, 1, 1), status='released', released_by=ident('officer'))
            session.add(offer); await session.flush()
            session.add(JoiningStatus(institution_id=institution, student_id=OWN, offer_id=offer.id, status='joined', joining_date=date(2026, 6, 1)))
        await session.commit()
    finally:
        await dependency.aclose()
    await sign_in(client, 'student')
    data = (await client.get(BASE+'/placement-history')).json()
    assert data['metrics']['joined_companies'] == 1 and data['metrics']['offers_received'] == 2
    assert data['applications'][0]['company_name'] == 'Synthetic Placement History'
    assert data['offers'][0]['joining_status'] == 'joined'
