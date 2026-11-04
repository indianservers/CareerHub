import pytest
from .conftest import sign_in,ident
from .test_phase2 import candidate

pytestmark=pytest.mark.asyncio
BASE='/api/v1/students/'+ident('own')

async def test_profile_tab_summary_uses_real_scoped_recruitment_records(client):
    await candidate(client)
    data=(await client.get(BASE+'/360')).json()
    assert data['placement_summary']=={'applications':1,'interviews':0,'offers':0,'shortlisted':1,'status':'applied'}
    assert data['upcoming_activities']==[]
    await sign_in(client,'student')
    own=await client.get(BASE+'/360')
    assert own.status_code==200
    assert all(not fields for fields in own.json()['permissions'].values())
    assert(await client.get('/api/v1/students/'+ident('peer')+'/360')).status_code==404
    assert(await client.get('/api/v1/students/'+ident('foreign')+'/360')).status_code==404

async def test_student_tabs_are_read_only_even_with_old_policy_grants(client):
    await sign_in(client,'student')
    for suffix in ['', '/contacts','/guardians','/qualifications','/skills','/projects','/certifications','/correction-requests']:
        for method in ['POST','PATCH','DELETE']:
            response=await client.request(method,BASE+suffix,json={})
            # Unsupported verbs stay unsupported; registered write routes deny.
            assert response.status_code in {403,405},(method,suffix,response.text)
    response=await client.post(BASE+'/documents',data={'document_type_code':'resume'},files={'file':('resume.pdf',b'%PDF-','application/pdf')})
    # Own-resume submission is allowed; malformed PDFs still fail validation.
    assert response.status_code==422
    for section in ['skills','projects','certifications']:
        response=await client.post('/api/students/'+ident('own')+'/sections/'+section,json={'data':{'name':'Synthetic'}})
        assert response.status_code in {403,422}
    activity=(await client.get(BASE+'/activity')).json()
    assert all('before_values'not in row and 'after_values'not in row for row in activity['items'])

async def test_assistant_cannot_use_settings_or_other_institution_tabs(client):
    await sign_in(client,'assistant')
    assert(await client.get(BASE+'/360')).status_code==200
    assert(await client.get('/api/v1/students/'+ident('foreign')+'/360')).status_code==404
    assert(await client.get('/api/users')).status_code==403
    assert(await client.put('/api/institution',json={'name':'No escalation','code':'DENY'})).status_code==403

async def test_recruitment_subsections_are_paged_private_and_owned(client):
    await candidate(client)
    await sign_in(client,'student')
    for kind in ['applications','eligibility','shortlists','interviews','offers']:
        response=await client.get(BASE+'/recruitment-records',params={'kind':kind,'size':1})
        assert response.status_code==200,response.text
        assert len(response.json()['items'])<=1
        for row in response.json()['items']:
            assert not {'feedback','confidential_comments','authorized_notes','facts','actor_id','student_id'}&row.keys()
        assert(await client.get('/api/v1/students/'+ident('peer')+'/recruitment-records',params={'kind':kind})).status_code==404
        assert(await client.get('/api/v1/students/'+ident('foreign')+'/recruitment-records',params={'kind':kind})).status_code==404
    assert(await client.get(BASE+'/recruitment-records?kind=users')).status_code==422
    assert(await client.get(BASE+'/recruitment-records?size=10000')).status_code==422
