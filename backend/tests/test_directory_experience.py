import io
import json
import pytest
from openpyxl import load_workbook
from .conftest import sign_in, ident
from .test_student360 import post

pytestmark = pytest.mark.asyncio
ROOT = '/api/v1/student-directory'


async def test_queue_counts_and_selection_review_are_scoped(client):
    await sign_in(client)
    count = await post(client, ROOT+'/count', {})
    directory = await post(client, ROOT+'/query', {})
    assert count['total'] == directory['total']
    queues = (await client.get(ROOT+'/work-queues')).json()['counts']
    assert set(queues) == {'unplaced','missing_documents','verification','incomplete'}
    assert all(0 <= value <= count['total'] for value in queues.values())
    snapshot = await post(client, ROOT+'/snapshots', {})
    review = await post(client, ROOT+'/selection-review', {'snapshot_id':snapshot['id'],'excluded_ids':[ident('own')]})
    assert review['total'] == count['total'] - 1
    assert all(row['id'] != ident('own') for row in review['items'])
    await sign_in(client,'student')
    assert (await client.get(ROOT+'/work-queues')).status_code == 403


async def test_mapped_csv_validation_and_failed_rows_preserve_only_errors(client):
    await sign_in(client)
    content = b'Student ID,First Name,Roll No,Registration Number\nUX-1,Test,UX1,REGUX1\nUX-2,,UX2,REGUX2\n'
    files={'file':('students.csv',content)}
    schema=(await client.post('/api/v1/students/import/columns',files=files)).json()['sheets'][0]
    assert schema['suggestions']['Roll No'] == 'roll_number'
    mapping={'Student master':schema['suggestions']}
    response=await client.post('/api/v1/students/import/preview',files=files,data={'mapping':json.dumps(mapping)})
    assert response.status_code == 200,response.text
    job=response.json()
    assert len(job['errors']) == 1 and job['summary']['created'] == 1
    assert job['summary']['filename'] == 'students.csv'
    failed=await client.get(f"/api/v1/students/import/{job['id']}/failed-rows")
    assert failed.status_code == 200,failed.text
    book=load_workbook(io.BytesIO(failed.content))
    rows=list(book['Student master'].values)
    assert len(rows)==2 and rows[1][0]=='UX-2'
    invalid={'Student master':{'Student ID':'first_name','First Name':'first_name'}}
    assert (await client.post('/api/v1/students/import/preview',files=files,data={'mapping':json.dumps(invalid)})).status_code==422
    await sign_in(client,'assistant')
    assert (await client.post('/api/v1/students/import/columns',files=files)).status_code==403


async def test_background_exports_have_private_download_history(client):
    await sign_in(client)
    response=await client.post(ROOT+'/export-jobs',json={'student_ids':[ident('own')],'format':'csv','columns':['name','roll_number']})
    assert response.status_code==202,response.text
    job=response.json()
    history=(await client.get(ROOT+'/export-jobs')).json()['items']
    assert history[0]['id']==job['id'] and history[0]['status']=='ready',history
    assert 'content' not in history[0] and 'selection' not in history[0]
    download=await client.get(ROOT+f"/export-jobs/{job['id']}/download")
    assert download.status_code==200,download.text
    assert 'name,roll_number' in download.text
    await sign_in(client,'assistant')
    assert (await client.get(ROOT+f"/export-jobs/{job['id']}/download")).status_code==404
    await sign_in(client,'student')
    assert (await client.get(ROOT+'/export-jobs')).status_code==403


async def test_task_templates_and_identity_samples_are_safe(client):
    await sign_in(client)
    response=await client.get('/api/v1/students/import/template',params={'purpose':'Update contacts','sheet':'Contacts'})
    assert response.status_code==200,response.text
    book=load_workbook(io.BytesIO(response.content))
    assert 'Contacts' in book.sheetnames and 'Student master' not in book.sheetnames
    from .test_student_exchange_review import workbook
    content=workbook({'Identity':[['student_code','record_key','aadhaar_number'],['MISSING','id','123456789012']]})
    response=await client.post('/api/v1/students/import/columns',files={'file':('identity.xlsx',content)})
    assert response.status_code==200 and '123456789012' not in response.text
    job=(await client.post('/api/v1/students/import/preview',files={'file':('identity.xlsx',content)})).json()
    failed=await client.get(f"/api/v1/students/import/{job['id']}/failed-rows")
    assert failed.status_code==200
    values=str(list(load_workbook(io.BytesIO(failed.content))['Identity'].values))
    assert '123456789012' not in values and 'XXXX XXXX 9012' in values


async def test_eligibility_explanation_uses_requested_rule_and_tenant(client):
    from .test_operations_1b import recruiting_setup, eligible_student
    await eligible_student(client)
    *_,role=await recruiting_setup(client)
    rule=role['rule']['id']
    url=ROOT+'/eligibility-explanation/'+ident('own')
    result=await client.get(url,params={'rule_id':rule})
    assert result.status_code==200 and result.json()['outcome']=='not_assessed',result.text
    await post(client,'/api/v1/operations/rule-versions/'+rule+'/evaluate',{})
    result=await client.get(url,params={'rule_id':rule})
    assert result.status_code==200 and result.json()['outcome']=='eligible',result.text
    assert result.json()['reasons']
    assert (await client.get(ROOT+'/eligibility-explanation/'+ident('foreign'),params={'rule_id':rule})).status_code==404
