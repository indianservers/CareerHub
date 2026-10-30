import pytest
from .conftest import sign_in, ident
from .test_student360 import post

pytestmark=pytest.mark.asyncio
ROOT='/api/v1/data-entry'

async def test_branch_settings_version_scope_and_permissions(client):
    await sign_in(client)
    response=await client.put(ROOT+'/branches',json={'expected_version':0,'branches':['cse',' ECE ']})
    assert response.status_code==200,response.text
    assert response.json()['branches']==['CSE','ECE']
    assert (await client.get('/api/catalog')).json()['institution']['config']['student_branches']==['CSE','ECE']
    assert (await client.put(ROOT+'/branches',json={'expected_version':0,'branches':['IT']})).status_code==409
    assert (await client.put(ROOT+'/branches',json={'expected_version':1,'branches':['cse','CSE']})).status_code==422
    await sign_in(client,'assistant')
    assert (await client.put(ROOT+'/branches',json={'expected_version':1,'branches':['IT']})).status_code==403

async def test_bulk_preview_fill_empty_replay_and_stale_atomicity(client):
    await sign_in(client)
    selection={'student_ids':[ident('own'),ident('peer')]}
    proposal=await post(client,ROOT+'/bulk/preview',{'selection':selection,'values':{'branch':'CSE'}})
    assert len(proposal['edits'])==2
    assert (await client.get('/api/v1/students/'+ident('own'))).json()['branch'] is None
    result=await post(client,ROOT+'/bulk/'+proposal['token']+'/confirm',{})
    assert result['updated']==2
    assert (await post(client,ROOT+'/bulk/'+proposal['token']+'/confirm',{}))['replayed']
    empty=await post(client,ROOT+'/bulk/preview',{'selection':selection,'values':{'branch':'ECE'}})
    assert empty['edits']==[] and empty['skipped']==2
    stale=await post(client,ROOT+'/bulk/preview',{'selection':selection,'values':{'branch':'IT'},'only_empty':False})
    other=await post(client,ROOT+'/bulk/preview',{'selection':{'student_ids':[ident('own')]},'values':{'branch':'MECH'},'only_empty':False})
    await post(client,ROOT+'/bulk/'+other['token']+'/confirm',{})
    assert (await client.post(ROOT+'/bulk/'+stale['token']+'/confirm',json={})).status_code==409
    assert (await client.get('/api/v1/students/'+ident('peer'))).json()['branch']=='CSE'
    assert (await client.post(ROOT+'/bulk/preview',json={'selection':{'student_ids':[ident('foreign')]},'values':{'branch':'CSE'}})).status_code==404
    assert (await client.post(ROOT+'/bulk/preview',json={'selection':selection,'values':{'date_of_birth':'2000-01-01'}})).status_code==422
    await sign_in(client,'assistant')
    assert (await client.post(ROOT+'/bulk/preview',json={'selection':selection,'values':{'branch':'CSE'}})).status_code==403

async def test_missing_filters_any_all_and_zero_is_present(client):
    await sign_in(client)
    root='/api/v1/student-directory/query'
    all_missing=await post(client,root,{'missing_fields':['branch','photo'],'missing_mode':'all'})
    assert all_missing['total']==2
    proposal=await post(client,ROOT+'/bulk/preview',{'selection':{'student_ids':[ident('own')]},'values':{'branch':'CSE'}})
    await post(client,ROOT+'/bulk/'+proposal['token']+'/confirm',{})
    assert (await post(client,root,{'missing_fields':['branch','photo'],'missing_mode':'all'}))['total']==1
    assert (await post(client,root,{'missing_fields':['branch','photo'],'missing_mode':'any'}))['total']==2
    for key in ['contacts','guardians','addresses','skills','documents','class10_percentage','cgpa']:
        assert (await post(client,root,{'missing_fields':[key]}))['total']==2, key
    await post(client,'/api/v1/students/'+ident('own')+'/qualifications',{'qualification_type':'class10','institution_name':'Test school','percentage':0})
    assert (await post(client,root,{'missing_fields':['class10_percentage']}))['total']==1
    assert (await client.post(root,json={'missing_fields':['aadhaar_number']})).status_code==422
    await sign_in(client,'student')
    assert (await client.post(root,json={'missing_fields':['branch']})).status_code==403
