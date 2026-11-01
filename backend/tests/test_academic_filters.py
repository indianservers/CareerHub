import json
import pytest
from .conftest import sign_in, ident
from .test_student360 import post, grading, degree, BASE, OWN
from .test_pool_forms import ROOT

pytestmark = pytest.mark.asyncio


def condition(field, op, value=None):
    return {'field':field,'operator':op,**({'value':value} if value is not None else {})}


async def prepare(client):
    await sign_in(client)
    d = await degree(client, await grading(client))
    for number, sgpa, cgpa in [(1, 7.5, 7.5),(2, 8.5, 8.0),(3, 9, 8.3)]:
        await post(client, BASE+'/semesters', {'degree_enrollment_id':d['id'], 'number':number,
            'academic_year':'2025-26','sgpa':sgpa,'cgpa':cgpa})
    for kind, score in [('class10',85),('class12',72)]:
        await post(client, BASE+'/qualifications', {'qualification_type':kind,'institution_name':'Test School','percentage':score})


async def matches(client, expression):
    for endpoint in ['/api/students','/api/v1/students']:
        response=await client.get(endpoint,params={'academic_filters':json.dumps(expression)})
        assert response.status_code==200,response.text
        yield {row['id'] for row in response.json()['items']}
    for endpoint in ['/api/v1/student-directory/query','/api/v1/grids/students/query']:
        response=await client.post(endpoint,json={'academic_filters':expression})
        assert response.status_code==200,response.text
        yield {row['id'] for row in response.json()['items']}


async def test_nested_and_or_semesters_and_school_scores_work_in_all_internal_lists(client):
    await prepare(client)
    expression={'op':'and','children':[condition('class10_percentage','gte',80),{'op':'or','children':[
        condition('semester_2_sgpa','gte',8),condition('class12_percentage','gte',90)]}]}
    async for ids in matches(client,expression):assert ids=={OWN}
    expression['children'][1]['op']='and'
    async for ids in matches(client,expression):assert ids==set()
    async for ids in matches(client,condition('all_semesters_min_sgpa','gte',7)):assert ids=={OWN}
    async for ids in matches(client,condition('all_semesters_min_sgpa','gte',8)):assert ids==set()
    async for ids in matches(client,condition('semester_4_sgpa','gte',0)):assert ids==set()
    async for ids in matches(client,condition('semester_4_sgpa','empty')):assert ids=={OWN,ident('peer')}


async def test_academic_validation_clear_and_field_policy(client):
    await prepare(client)
    for expression in [condition('semester_1_sgpa','gte',11),condition('class10_percentage','gte',101),
                       condition('not_a_column','eq','x'),{'op':'xor','children':[]}]:
        response=await client.get('/api/students',params={'academic_filters':json.dumps(expression)})
        assert response.status_code==422,response.text
    async for ids in matches(client,{'op':'and','children':[]}):assert ids=={OWN,ident('peer')}
    response=await client.put('/api/v1/student-field-permissions',json={'role':'assistant','section':'semesters','field':'sgpa','can_edit':False,'privacy':'confidential'})
    assert response.status_code==200,response.text
    await sign_in(client,'assistant')
    response=await client.get('/api/students',params={'academic_filters':json.dumps(condition('semester_1_sgpa','gte',1))})
    assert response.status_code in {403,422},response.text


async def test_external_semesters_nested_filters_and_saved_views(client):
    await sign_in(client)
    college=await post(client,ROOT+'/colleges',{'name':'Academic College','code':'ACADEMIC'})
    response=await client.post(ROOT+'/external-candidates',json={'full_name':'Academic Candidate','email':'academic@example.invalid',
        'college_id':college['id'],'profile':{'department':'CSE','degree':'B.Tech','current_semester':2,'tenth':85,'twelfth':75,
            'semesters':{'1':{'sgpa':8,'cgpa':8},'2':{'sgpa':9,'cgpa':8.5}}}})
    assert response.status_code==201,response.text
    expression={'op':'and','children':[condition('department','eq','CSE'),{'op':'or','children':[
        condition('semester_2_sgpa','gte',8.5),condition('class10_percentage','gte',99)]}]}
    response=await client.get(ROOT+'/external-candidates',params={'academic_filters':json.dumps(expression)})
    assert response.status_code==200,response.text
    assert response.json()['total']==1
    expression['children'][1]['op']='and'
    assert (await client.get(ROOT+'/external-candidates',params={'academic_filters':json.dumps(expression)})).json()['total']==0
    response=await client.get(ROOT+'/external-candidates',params={'academic_filters':json.dumps(condition('all_semesters_min_sgpa','gte',8))})
    assert response.json()['total']==1,response.text
    saved=await client.post(ROOT+'/views',json={'module':'external','name':'Academic cohort','filters':{'academic_filters':json.dumps(expression)}})
    assert saved.status_code==200,saved.text
    assert saved.json()['filters']['academic_filters']==json.dumps(expression)


async def test_mixed_pool_applications_and_exports_use_identical_academic_rules(client):
    from .test_pool_forms import setup_drive
    await prepare(client)
    drive=await setup_drive(client,'ACADEMIC-POOL')
    college=await post(client,ROOT+'/colleges',{'name':'External Academic College','code':'EXT-ACADEMIC'})
    candidate=await post(client,ROOT+'/external-candidates',{'full_name':'External Academic Student','email':'mixed@example.invalid','college_id':college['id'],
        'profile':{'tenth':91,'twelfth':80,'current_semester':2,'semesters':{'1':{'sgpa':9},'2':{'sgpa':9.5}}}})
    from backend.app.main import app
    from backend.app.core import db
    from backend.app.models import now
    from backend.app.pool.models import ExternalCandidate
    async for session in app.dependency_overrides[db]():
        record=await session.get(ExternalCandidate,candidate['id']);record.verified_at=now();await session.commit()
    await post(client,ROOT+'/applications',{'drive_id':drive['id'],'external_id':candidate['id']})
    await post(client,ROOT+'/applications',{'drive_id':drive['id'],'student_id':OWN})
    expression={'op':'or','children':[condition('semester_2_sgpa','gte',9),condition('class10_percentage','between',[80,89])]}
    params={'academic_filters':json.dumps(expression),'drive_id':drive['id']}
    response=await client.get(ROOT+'/applications',params=params)
    assert response.status_code==200,response.text
    assert response.json()['total']==2
    expression['op']='and'
    response=await client.get(ROOT+'/applications',params={**params,'academic_filters':json.dumps(expression)})
    assert response.status_code==200,response.text
    assert response.json()['total']==0
    response=await client.get(ROOT+'/applications',params={**params,'format':'csv'})
    assert response.status_code==200,response.text
    assert 'External Academic Student' in response.text and 'Own Student' in response.text


async def test_school_department_semester_filters_persist_and_reject_invalid_saved_rules(client):
    await prepare(client)
    from backend.app.main import app
    from backend.app.core import db
    from backend.app.models import Department,Student
    async for session in app.dependency_overrides[db]():
        from backend.app.models import Institution
        student=await session.get(Student,OWN)
        department=Department(institution_id=student.institution_id,name='Computer Science',code='CSE')
        session.add(department);await session.flush();student.department_id=department.id;await session.commit()
    expression={'op':'and','children':[condition('department','eq','CSE'),condition('semester_3_cgpa','gte',8),condition('class12_percentage','between',[70,80])]}
    async for ids in matches(client,expression):assert ids=={OWN}
    saved=await client.post('/api/filter-presets',json={'name':'Academic saved search','filters':{'academic_filters':expression}})
    assert saved.status_code==200,saved.text
    restored=(await client.get('/api/filter-presets')).json()[0]['filters']['academic_filters']
    async for ids in matches(client,restored):assert ids=={OWN}
    invalid=await client.post('/api/filter-presets',json={'name':'Bad rules','filters':{'academic_filters':condition('cgpa','gte',11)}})
    assert invalid.status_code==422,invalid.text
