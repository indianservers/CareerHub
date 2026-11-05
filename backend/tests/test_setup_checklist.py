import pytest
from sqlalchemy import select,delete
from backend.app.core import db
from backend.app.main import app
from backend.app.models import Institution,Department,Course,Batch
from .conftest import ident,sign_in

pytestmark=pytest.mark.asyncio
ROOT='/api/v1/system'

async def incomplete(client,all_items=False):
    async for session in app.dependency_overrides[db]():
        college=await session.get(Institution,ident('campus-a'))
        college.config={**college.config,'student_branches':[],'academic_year':None}
        if all_items:
            for model in [Department,Course,Batch]:await session.execute(delete(model).where(model.institution_id==college.id))
        await session.commit()

async def test_setup_gate_blocks_business_but_keeps_settings_and_account_access(client):
    await incomplete(client,True)
    await sign_in(client)
    me=await client.get('/api/me');assert me.status_code==200 and me.json()['setup_required'] is True
    status=(await client.get(ROOT+'/setup-checklist')).json()
    assert status['completed']==1 and status['total']==6 and status['can_manage']
    for method,path in [('GET','/api/students'),('GET','/api/dashboard'),('POST','/api/students'),('GET','/api/v1/operations/drives'),('GET','/api/export/students')]:
        result=await client.request(method,path,json={'full_name':'Forbidden','roll_number':'FORBIDDEN','registration_number':'FORBIDDEN'} if method=='POST' else None)
        assert result.status_code==409,(path,result.text)
        assert result.json()['detail']['code']=='setup_incomplete'
    for path in ['/api/catalog','/api/v1/storage/settings',ROOT+'/readiness']:
        assert (await client.get(path)).status_code==200
    assert (await client.post('/api/auth/logout')).status_code==200

async def test_complete_saved_settings_unlock_then_missing_setting_relocks(client):
    await incomplete(client,True);await sign_in(client)
    for kind,data in [('departments',{'name':'Computer Science','code':'CSE'}),('courses',{'name':'B.Tech','semesters':8}),('batches',{'name':'2023–2027','admission_year':2023,'graduation_year':2027})]:
        result=await client.post('/api/catalog/'+kind,json=data);assert result.status_code==200,result.text
    assert (await client.put('/api/v1/data-entry/branches',json={'branches':['CSE','ECE'],'expected_version':0})).status_code==200
    before=(await client.get(ROOT+'/setup-checklist')).json();assert before['completed']==5
    saved=await client.put(ROOT+'/academic-year',json={'start_year':2026,'end_year':2027,'expected_version':0})
    assert saved.status_code==200 and saved.json()['complete'],saved.text
    assert (await client.get('/api/me')).json()['setup_required'] is False
    assert (await client.get('/api/students')).status_code==200
    await client.put('/api/v1/data-entry/branches',json={'branches':[],'expected_version':1})
    assert (await client.get('/api/students')).status_code==409
    assert (await client.get('/api/catalog')).json()['institution']['config']['academic_year']=={'start_year':2026,'end_year':2027}

async def test_setup_is_tenant_specific_and_cannot_be_checked_off_manually(client):
    await incomplete(client)
    await sign_in(client,'otherofficer')
    assert (await client.get(ROOT+'/setup-checklist')).json()['complete']
    assert (await client.get('/api/students')).status_code==200
    await sign_in(client)
    assert not (await client.get(ROOT+'/setup-checklist')).json()['complete']
    result=await client.put(ROOT+'/academic-year',json={'start_year':2026,'end_year':2027,'expected_version':0,'institution_id':ident('campus-b'),'complete':True})
    assert result.status_code==422
    assert not (await client.get(ROOT+'/setup-checklist')).json()['complete']
    async for session in app.dependency_overrides[db]():
        college=await session.get(Institution,ident('campus-a'));college.config={**college.config,'setup_complete':True};await session.commit()
    assert (await client.get('/api/students')).status_code==409

async def test_year_validation_concurrency_and_staff_permissions(client):
    await sign_in(client)
    for values in [{'start_year':2026,'end_year':2028},{'start_year':2026.5,'end_year':2027},{'start_year':2027,'end_year':2026}]:
        assert (await client.put(ROOT+'/academic-year',json={**values,'expected_version':0})).status_code==422
    good={'start_year':2027,'end_year':2028,'expected_version':0}
    assert (await client.put(ROOT+'/academic-year',json=good)).status_code==200
    assert (await client.put(ROOT+'/academic-year',json=good)).status_code==409
    await incomplete(client)
    await sign_in(client,'assistant')
    assert (await client.get(ROOT+'/setup-checklist')).json()['can_manage'] is False
    assert (await client.put(ROOT+'/academic-year',json=good)).status_code==403
    assert (await client.get('/api/students')).status_code==409
    await sign_in(client,'student')
    assert (await client.get(ROOT+'/setup-checklist')).status_code==403
    assert (await client.get('/api/me')).json()['setup_required'] is False
    assert (await client.get('/api/v1/students/'+ident('own')+'/360')).status_code==200

async def test_invalid_catalog_rows_do_not_satisfy_mandatory_settings(client):
    await incomplete(client,True);await sign_in(client)
    for kind,values in [('departments',{'name':'   ','code':'  '}),('courses',{'name':'B.Tech','semesters':0}),('batches',{'name':'Bad','admission_year':2027,'graduation_year':2026}),('batches',{'name':'Missing years'})]:
        assert (await client.post('/api/catalog/'+kind,json=values)).status_code==422
    assert (await client.get(ROOT+'/setup-checklist')).json()['completed']==1
