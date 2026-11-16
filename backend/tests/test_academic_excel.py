"""Exercise the downloaded workbook through local academic import APIs."""
import io
from datetime import datetime

import pytest
from openpyxl import load_workbook

from .conftest import sign_in
from .test_student360 import grading, post

pytestmark = pytest.mark.asyncio
ROOT = '/api/v1/students'


async def academic_workbook(client, count=1):
    scheme = await grading(client)
    response = await client.get(ROOT+'/import/template')
    assert response.status_code == 200
    book = load_workbook(io.BytesIO(response.content))
    def add(sheet, **values):
        book[sheet].append([values.get(c.value) for c in book[sheet][1]])
    for i in range(count):
        code = f'MOCK-EXAM-{i:03}'
        add('Student master', student_code=code, first_name=f'Mock Exam Student {i}', roll_number=code, university_registration_number='REG-'+code)
        add('Degree', student_code=code, record_key='degree', university='Mock University', grading_scheme_id=scheme['id'], start_year=2022, expected_end_year=2026)
        for number in (1, 2):
            add('Semesters', student_code=code, record_key=f'sem-{number}', degree_key='degree', number=number, academic_year='2023-24')
            for subject, credits, points in [('CS',4,8), ('LAB',2,10)]:
                key = f'{subject}-{number}'
                failed = number == 1 and subject == 'CS'
                add('Subjects', student_code=code, record_key=key, semester_key=f'sem-{number}', subject_code=subject, subject_name='Mock '+subject, credits=credits, maximum_internal_marks=30, maximum_external_marks=70)
                add('Backlogs', student_code=code, record_key=key+'-regular', subject_key=key, attempt_number=1, exam_type='regular', exam_date=datetime(2024,1,1), internal_marks=20, external_marks=10 if failed else 60, grade='F' if failed else 'A', grade_points=0 if failed else points, result_status='failed' if failed else 'passed')
                if failed:
                    add('Backlogs', student_code=code, record_key=key+'-supp', subject_key=key, attempt_number=2, exam_type='supplementary', exam_date=datetime(2024,2,1), internal_marks=25, external_marks=65, grade='A+', grade_points=9, result_status='passed')
    return book


async def upload(client, book):
    output = io.BytesIO(); book.save(output)
    response = await client.post(ROOT+'/import/preview',files={'file':('mock-semester-exams.xlsx',output.getvalue())})
    assert response.status_code == 200, response.text
    return response.json()


async def test_bulk_downloaded_excel_semesters_exams_and_supplementary(client):
    await sign_in(client)
    book = await academic_workbook(client, count=5)
    job = await upload(client,book)
    assert not job['errors'] and not job['summary']['conflicts'], job
    assert (await client.get(ROOT+'?q=MOCK-EXAM')).json()['total'] == 0
    result = await post(client,ROOT+'/import/commit',{'job_id':job['id']})
    assert result['status'] == 'committed' and result['summary']['committed_rows'] == 65
    for i in range(5):
        owner = (await client.get(ROOT+f'?q=MOCK-EXAM-{i:03}')).json()['items'][0]
        data = (await client.get(ROOT+'/'+owner['id']+'/academics')).json()
        assert len(data['semesters']) == 2 and len(data['subjects']) == 4 and len(data['attempts']) == 5
        assert float(data['summaries'][0]['cgpa']) == 9
        assert data['backlogs'][0]['clearance_date'] == '2024-02-01'
    # Changed file bytes must still recognize the same parent/attempt records.
    book['Instructions'].append(['Repeat mock results'])
    repeated = await upload(client,book)
    assert not repeated['errors'] and not repeated['summary']['conflicts'], repeated
    assert repeated['summary']['skipped'] == 65
    grid = await post(client,'/api/v1/grids/academics/query',{'size':100})
    assert grid['total'] == 10
    for row in grid['items']:
        assert float(row['sgpa']) == (9.333 if row['semester'] == 1 else 8.667)
        assert float(row['cgpa']) == (9.333 if row['semester'] == 1 else 9)
    filtered = await post(client,'/api/v1/grids/academics/query',{'filters':{'field':'sgpa','operator':'gte','value':9}})
    assert filtered['total'] == 5
    await sign_in(client,'otherofficer')
    assert (await post(client,'/api/v1/grids/academics/query',{}))['total'] == 0


@pytest.mark.parametrize('field,value',[
    ('internal_marks',31), ('external_marks',71), ('grade_points',11),
    ('internal_marks',-1), ('attempt_number',3), ('subject_key','missing'),
    ('exam_type','invalid'),
])
async def test_invalid_exam_excel_rolls_back_all_linked_rows(client,field,value):
    await sign_in(client)
    book = await academic_workbook(client)
    sheet = book['Backlogs']
    columns = {cell.value:cell.column for cell in sheet[1]}
    sheet.cell(2,columns[field],value)
    job = await upload(client,book)
    assert job['errors'], job
    result = await post(client,ROOT+'/import/commit',{'job_id':job['id']})
    assert result['status'] == 'validation_failed' and result['summary']['committed_rows'] == 0
    assert (await client.get(ROOT+'?q=MOCK-EXAM')).json()['total'] == 0


@pytest.mark.parametrize('exam_type',['revaluation','improvement'])
async def test_exam_types_and_saved_attempts_cannot_be_overwritten(client,exam_type):
    await sign_in(client)
    book = await academic_workbook(client)
    sheet = book['Backlogs']
    columns = {cell.value:cell.column for cell in sheet[1]}
    sheet.cell(3,columns['exam_type'],exam_type)
    job = await upload(client,book)
    assert not job['errors'] and not job['summary']['conflicts'], job
    result = await post(client,ROOT+'/import/commit',{'job_id':job['id']})
    assert result['status'] == 'committed'
    sheet.cell(3,columns['external_marks'],64)
    changed = await upload(client,book)
    conflict = changed['summary']['conflicts'][0]
    assert conflict['immutable'] and conflict['sheet'] == 'Backlogs'
    assert (await client.post(ROOT+'/import/commit',json={'job_id':changed['id']})).status_code == 409
    reviewed = await post(client,ROOT+'/import/review',{'job_id':changed['id'],'decisions':{conflict['key']:{'action':'overwrite'}}})
    assert reviewed['errors'] and 'append-only' in reviewed['errors'][0]['error']
    owner = (await client.get(ROOT+'?q=MOCK-EXAM-000')).json()['items'][0]
    data = (await client.get(ROOT+'/'+owner['id']+'/academics')).json()
    saved = next(a for a in data['attempts'] if a['attempt_number'] == 2)
    assert saved['exam_type'] == exam_type and float(saved['external_marks']) == 65


@pytest.mark.parametrize('policy,expected',[('latest',8),('best',9)])
async def test_academic_grid_uses_degree_attempt_policy(client,policy,expected):
    from .test_student360 import degree,semester,subject,attempt
    await sign_in(client)
    scheme = await grading(client,policy)
    sub = await subject(client,await semester(client,await degree(client,scheme)))
    await attempt(client,sub,points='9')
    await attempt(client,sub,number=2,points='8')
    grid = await post(client,'/api/v1/grids/academics/query',{})
    assert grid['total'] == 1
    assert float(grid['items'][0]['sgpa']) == expected
    assert float(grid['items'][0]['cgpa']) == expected
