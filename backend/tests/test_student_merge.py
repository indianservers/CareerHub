import pytest
from .conftest import sign_in, ident
from .test_student360 import post, BASE, OWN
from .test_operations_1b import eligible_student, recruiting_setup, ROOT

pytestmark=pytest.mark.asyncio

async def test_reviewed_merge_preserves_academics_applications_and_login(client):
    await eligible_student(client)
    *_,role=await recruiting_setup(client)
    await sign_in(client,'student')
    application=await post(client,ROOT+'/job-roles/'+role['id']+'/apply',{})
    await sign_in(client)
    target=await post(client,'/api/v1/students',{'first_name':'Own','last_name':'Student','roll_number':'MERGE-KEEP','university_registration_number':'MERGE-REG'})
    candidates=(await client.get(BASE+'/duplicates')).json()
    assert target['id'] in [r['id'] for r in candidates['items']]
    preview=await post(client,BASE+'/merge/preview',{'target_id':target['id'],'reason':'Reviewed duplicate profile test'})
    assert preview['counts']['student_applications']==1
    assert any(r['field']=='roll_number' for r in preview['conflicts'])
    merged=await post(client,'/api/v1/students/merge/'+preview['token']+'/confirm',{})
    assert merged['student_id']==target['id']
    assert (await post(client,'/api/v1/students/merge/'+preview['token']+'/confirm',{}))['already_committed']
    overview=(await client.get('/api/v1/students/'+target['id']+'/360')).json()
    assert overview['placement_summary']['applications']==1
    assert overview['section_counts']['attempts']==1
    alias=(await client.post('/api/v1/student-directory/query',json={'q':OWN})).json()
    assert [row['id'] for row in alias['items']]==[target['id']]
    source=(await client.get(BASE)).json()
    assert source['student_status']=='archived'
    await sign_in(client,'student')
    assert (await client.get('/api/v1/students/'+target['id']+'/360')).status_code==200
    assert (await client.get('/api/v1/students/'+target['id']+'/placement-history')).json()['applications'][0]['id']==application['id']
    assert (await client.get('/api/v1/students/'+target['id']+'/duplicates')).status_code==403

async def test_merge_review_rejects_changed_records_and_other_institutions(client):
    await sign_in(client)
    target=await post(client,'/api/v1/students',{'first_name':'Own','last_name':'Student','roll_number':'MERGE-KEEP','university_registration_number':'MERGE-REG'})
    assert (await client.post(BASE+'/merge/preview',json={'target_id':ident('foreign'),'reason':'Reviewed duplicate'})).status_code==404
    preview=await post(client,BASE+'/merge/preview',{'target_id':target['id'],'reason':'Reviewed duplicate'})
    await post(client,BASE+'/contacts',{'contact_type':'email','value':'new-after-preview@example.invalid'})
    response=await client.post('/api/v1/students/merge/'+preview['token']+'/confirm',json={})
    assert response.status_code==409,response.text
    assert (await client.get(BASE)).json()['student_status']!='archived'
