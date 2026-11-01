import uuid
import pytest
from .conftest import sign_in
pytestmark = pytest.mark.asyncio

async def draft(client, payload):
    id = str(uuid.uuid4())
    response = await client.put('/api/v1/student-intake/drafts/'+id, json={'expected_version':0,'payload':payload})
    assert response.status_code == 200, response.text
    return id

def payload():
    return {'master': {'first_name':'Intake','last_name':'Student','roll_number':'INT1','university_registration_number':'INTREG1',
        'current_semester':3,'accommodation_type':'hosteller','hostel_name':'North Hall','blood_group':'O+'},
        'sections': {'contacts':[{'contact_type':'email','value':'intake@example.com'}],
            'addresses':[{'address_type':'permanent','line1':'Test Street','city':'Vijayawada','country':'India','state':'Andhra Pradesh'}],
            'skills':[{'name':'Python','proficiency':'advanced'}],
            'placement-preferences':[{'placement_opt_in':True,'preferred_roles':'Developer','relocation_willing':True}],
            'identity-details':[{'aadhaar_number':'123456789012','apaar_id':'TEST-APAAR'}]}}

async def test_intake_submission_normalizes_records_and_filters(client):
    await sign_in(client)
    id = await draft(client, payload())
    response = await client.post(f'/api/v1/student-intake/drafts/{id}/submit?expected_version=1')
    assert response.status_code == 201, response.text
    student = response.json()['student_id']
    assert (await client.get(f'/api/v1/students/{student}/skills')).json()['items'][0]['name'] == 'Python'
    masked = (await client.get(f'/api/v1/students/{student}/identity-details')).json()['items'][0]
    assert masked['aadhaar_number'].endswith('9012') and '12345678' not in masked['aadhaar_number']
    result = await client.get('/api/v1/student-intake/search', params={'skill':'Python','proficiency':'advanced','city':'Vijayawada','placement_opt_in':'true','current_semester':3})
    assert result.status_code == 200, result.text
    assert result.json()['total'] == 1
    assert 'aadhaar_number' not in result.text
    assert (await client.get('/api/v1/student-intake/search?skill=Python&proficiency=beginner')).json()['total'] == 0
    assert (await client.post(f'/api/v1/student-intake/drafts/{id}/submit?expected_version=1')).json()['student_id'] == student
    restored = (await client.get('/api/v1/student-intake/drafts/'+id)).json()
    assert restored['payload']['sections'] == {}

async def test_draft_partial_validation_conflicts_and_permissions(client):
    await sign_in(client)
    id = await draft(client, {'master':{'first_name':'Partial'}})
    response = await client.post(f'/api/v1/student-intake/drafts/{id}/submit?expected_version=1')
    assert response.status_code == 422
    assert (await client.put('/api/v1/student-intake/drafts/'+id,json={'expected_version':0,'payload':{'master':{}}})).status_code == 409
    assert (await client.get('/api/v1/student-intake/drafts/'+id)).json()['payload']['master']['first_name'] == 'Partial'
    await sign_in(client, 'student')
    assert (await client.get('/api/v1/student-intake/drafts/'+id)).status_code == 403

async def test_intake_transaction_rolls_back_invalid_linked_record(client):
    await sign_in(client)
    data = payload()
    data['sections']['skills'][0]['proficiency'] = 'invalid'
    id = await draft(client, data)
    assert (await client.post(f'/api/v1/student-intake/drafts/{id}/submit?expected_version=1')).status_code == 422
    assert (await client.get('/api/v1/student-intake/search?q=INT1')).json()['total'] == 0
    assert (await client.get('/api/v1/student-intake/drafts/'+id)).json()['student_id'] is None

async def test_search_rejects_bad_filters_and_is_tenant_scoped(client):
    await sign_in(client)
    for query in ['min_cgpa=NaN','max_backlogs=-1','department_id=bad','placement_opt_in=yes','sort=identity','unknown=1','page=0']:
        assert (await client.get('/api/v1/student-intake/search?'+query)).status_code == 422, query
    assert (await client.get('/api/v1/student-intake/search?q=Foreign')).json()['total'] == 0
    assert len((await client.get('/api/v1/student-intake/search-filters')).json()['filters']) >= 20

async def test_linked_semester_subject_attempts_and_computed_backlogs(client):
    await sign_in(client)
    scheme = (await client.post('/api/v1/student-reference/grading-schemes',json={'name':'Explicit conversion','scale':'10','attempt_policy':'latest','percentage_multiplier':'10','percentage_offset':'0'})).json()
    data = payload()
    data['sections'].update({
        'degrees': [{'_key':'degree', 'university':'Test University','grading_scheme_id':scheme['id'],'start_year':2022,'expected_end_year':2026}],
        'semesters': [{'_key':'sem1','degree_enrollment_id':'@degree','number':1,'academic_year':'2022-23'}],
        'subjects': [{'_key':'subject','semester_id':'@sem1','subject_code':'CS101','subject_name':'Algorithms','credits':3,'maximum_internal_marks':30,'maximum_external_marks':70}],
        'attempts': [{'subject_id':'@subject','attempt_number':1,'exam_date':'2023-01-01','internal_marks':10,'external_marks':15,'grade':'F','grade_points':0,'result_status':'failed'},
            {'subject_id':'@subject','attempt_number':2,'exam_date':'2023-06-01','internal_marks':25,'external_marks':60,'grade':'A','grade_points':8,'result_status':'passed'}],
    })
    id = await draft(client, data)
    response = await client.post(f'/api/v1/student-intake/drafts/{id}/submit?expected_version=1')
    assert response.status_code == 201, response.text
    student = response.json()['student_id']
    summary = (await client.get(f'/api/v1/students/{student}/academics')).json()['summaries'][0]
    assert summary['historical_backlogs'] == 1 and summary['active_backlogs'] == 0
    assert float(summary['cgpa']) == 8
    assert (await client.get('/api/v1/student-intake/search?min_cgpa=7&max_backlogs=0')).json()['total'] == 1
    assert (await client.get('/api/v1/student-intake/search?min_current_cgpa=7&min_current_percentage=75')).json()['total'] == 1
    assert (await client.get('/api/v1/student-intake/search?max_current_cgpa=7')).json()['total'] == 0
    assert (await client.get('/api/v1/student-intake/search?max_current_percentage=75')).json()['total'] == 0

async def test_school_diploma_filters_are_independent_and_marks_derive_percentages(client):
    await sign_in(client)
    data = payload()
    data['sections']['qualifications'] = [
        {'qualification_type':'class10','institution_name':'SSC School','passing_year':2020,'marks_obtained':'480','maximum_marks':'600'},
        {'qualification_type':'intermediate','institution_name':'Intermediate College','passing_year':2022,'percentage':'70'},
        {'qualification_type':'diploma','institution_name':'Polytechnic','passing_year':2023,'percentage':'90'},
    ]
    id = await draft(client, data)
    result = await client.post(f'/api/v1/student-intake/drafts/{id}/submit?expected_version=1')
    assert result.status_code == 201, result.text
    response = await client.get('/api/v1/student-intake/search?min_class10_percentage=75&min_class12_percentage=65&min_diploma_percentage=85')
    assert response.status_code == 200, response.text
    assert response.json()['total'] == 1
    values = response.json()['items'][0]['academics']
    assert float(values['class10_percentage']) == 80 and float(values['class12_percentage']) == 70
    assert (await client.get('/api/v1/student-intake/search?min_class12_percentage=75')).json()['total'] == 0
    assert (await client.get('/api/v1/student-intake/search?max_class10_percentage=75')).json()['total'] == 0
    assert (await client.get('/api/v1/student-intake/search?min_diploma_percentage=95')).json()['total'] == 0


async def test_new_student_is_visible_and_identifiers_are_unique(client):
    await sign_in(client)
    before = (await client.post('/api/v1/student-directory/query', json={})).json()
    data = payload()
    data['master']['student_code'] = 'NEW-STUDENT-1'
    draft_id = await draft(client, data)
    created = await client.post(f'/api/v1/student-intake/drafts/{draft_id}/submit?expected_version=1')
    assert created.status_code == 201, created.text
    result = await client.post('/api/v1/student-directory/query', json={'q': 'INT1'})
    assert result.status_code == 200, result.text
    assert created.json()['student_id'] in [row['id'] for row in result.json()['items']]
    after = (await client.post('/api/v1/student-directory/query', json={})).json()
    assert after['total'] == before['total'] + 1
    for field, value, label in [('roll_number', ' int1 ', 'Roll number'),
                              ('student_code', ' new-student-1 ', 'Student ID'),
                              ('university_registration_number', ' intreg1 ', 'Registration number')]:
        duplicate = {'first_name': 'Duplicate', 'roll_number': 'UNIQUE-ROLL',
                     'student_code': 'UNIQUE-ID', 'university_registration_number': 'UNIQUE-REG', field: value}
        response = await client.post('/api/v1/students', json=duplicate)
        assert response.status_code == 409, response.text
        assert label in response.json()['detail']
    student_id = created.json()['student_id']
    current = (await client.get(f'/api/v1/students/{student_id}')).json()
    response = await client.patch(f'/api/v1/students/{student_id}?expected_version={current["record_version"]}',
                                  json={'roll_number': ' a1 '})
    assert response.status_code == 409, response.text
