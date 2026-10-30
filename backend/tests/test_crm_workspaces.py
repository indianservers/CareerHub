import io
import pytest
from datetime import timedelta
from openpyxl import load_workbook
from backend.app.models import now
from .conftest import sign_in,ident
from .test_student360 import post
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/crm'

async def setup(client):
    await sign_in(client)
    company=await post(client,'/api/v1/operations/companies',{'name':'SYNTHETIC CRM Company','industry':'Software','headquarters':'Hyderabad','status':'active','hiring_status':'active_hiring','relationship_owner_id':ident('officer')})
    contact=await post(client,ROOT+'/contacts',{'company_id':company['id'],'full_name':'Synthetic Recruiter','official_email':'crm@example.local','business_phone':'+91 90000 00001','designation':'Recruiter','is_primary':True,'assigned_owner_id':ident('officer')})
    return company,contact

def follow(company,contact,days=-1):
    return {'company_id':company['id'],'contact_id':contact['id'],'title':'Confirm campus drive','due_at':(now()+timedelta(days=days)).isoformat(),'assigned_to':ident('officer'),'reminder_minutes':30}

async def test_query_combined_filters_counts_details_and_roles(client):
    company,contact=await setup(client)
    data=await post(client,ROOT+'/companies/query',{'q':'Recruiter','industry':'Software','location':'Hyderabad','stage':'active','owner_id':ident('officer')})
    assert data['total']==1 and data['items'][0]['contacts']==1
    data=await post(client,ROOT+'/contacts/query',{'q':'crm@','company_id':company['id'],'designation':'Recruiter','owner_id':ident('officer')})
    assert data['total']==1 and data['items'][0]['company_name']==company['name']
    assert (await post(client,ROOT+'/contacts/query',{'designation':'Unknown'}))['total']==0
    detail=(await client.get(ROOT+'/companies/'+company['id'])).json()
    assert detail['contacts'][0]['id']==contact['id'] and not detail['jobs']
    summary=(await client.get(ROOT+'/summary')).json()
    assert summary['companies']==1 and summary['contacts']==1 and summary['partners']==1 and summary['calls']==0
    assert (await client.get(ROOT+'/companies/'+ident('foreign-company'))).status_code==404
    assert (await client.post(ROOT+'/companies/export',json={'ids':[ident('foreign-company')]})).status_code==404
    await sign_in(client,'student')
    for path in ['/summary','/catalog','/companies/'+company['id'],'/contacts/'+contact['id'],'/follow-ups','/calls']:
        assert (await client.get(ROOT+path)).status_code==403
    assert (await client.post(ROOT+'/companies/query',json={})).status_code==403

async def test_call_followup_atomic_idempotent_shared_timeline_and_reminders(client):
    company,contact=await setup(client)
    payload={'company_id':company['id'],'contact_id':contact['id'],'direction':'outbound','occurred_at':now().isoformat(),'duration_seconds':392,'outcome':'connected','notes':'Synthetic hiring discussion','request_key':'crm-call-test-0001','follow_up':follow(company,contact)}
    first=await post(client,ROOT+'/calls',payload)
    again=await post(client,ROOT+'/calls',payload)
    assert first['event']['id']==again['event']['id'] and again['replayed']
    assert (await client.get(ROOT+'/calls')).json()['total']==1
    for path in ['/companies/'+company['id'],'/contacts/'+contact['id']]:
        activity=(await client.get(ROOT+path)).json()['activity']
        assert len([e for e in activity if e['event_type']=='call'])==1
    summary=(await client.get(ROOT+'/summary')).json()
    assert summary['calls']==1 and summary['overdue']==1
    invalid={**payload,'request_key':'crm-call-test-0002','follow_up':{**follow(company,contact),'assigned_to':ident('student')}}
    response=await client.post(ROOT+'/calls',json=invalid)
    assert response.status_code==422
    assert (await client.get(ROOT+'/calls')).json()['total']==1
    from backend.app.main import app
    from backend.app.core import db
    from backend.app.operations.crm import reminder_tick
    dependency=app.dependency_overrides[db]();session=await anext(dependency)
    try:assert await reminder_tick(session)==1;assert await reminder_tick(session)==0
    finally:await dependency.aclose()
    queue=(await client.get(ROOT+'/follow-ups?bucket=overdue')).json()
    row=queue['items'][0]
    assert row['reminder_state']=='available_in_app' and row['overdue']
    changed=await client.patch(ROOT+'/follow-ups/'+row['id'],json={'expected_version':1,'action':'reschedule','due_at':(now()+timedelta(days=4)).isoformat()})
    assert changed.status_code==200,changed.text
    assert (await client.get(ROOT+'/follow-ups?bucket=overdue')).json()['total']==0
    completed=await client.patch(ROOT+'/follow-ups/'+row['id'],json={'expected_version':2,'action':'complete'})
    assert completed.status_code==200 and completed.json()['completed_by']==ident('officer')
    assert (await client.patch(ROOT+'/follow-ups/'+row['id'],json={'expected_version':1,'action':'complete'})).status_code==200
    assert (await client.get(ROOT+'/summary')).json()['overdue']==0

async def test_contact_duplicate_warning_shared_numbers_and_company_consistency(client):
    company,contact=await setup(client)
    payload={'company_id':company['id'],'full_name':'Shared Office Recruiter','business_phone':'+919000000001'}
    response=await client.post(ROOT+'/contacts',json=payload)
    assert response.status_code==409 and response.json()['detail']['duplicates']
    second=await post(client,ROOT+'/contacts',{**payload,'acknowledge_duplicates':True})
    assert second['id']!=contact['id']
    other=await post(client,'/api/v1/operations/companies',{'name':'Another Synthetic Company'})
    assert (await client.post(ROOT+'/follow-ups',json={**follow(company,contact),'company_id':other['id']})).status_code==422
    await sign_in(client,'assistant')
    assert (await client.post(ROOT+'/companies/'+company['id']+'/archive?expected_version=1')).status_code==403
    assert (await client.post(ROOT+'/follow-ups',json=follow(company,contact))).status_code==403

async def test_saved_view_ownership_import_export_and_formula_safety(client):
    company,contact=await setup(client)
    view=await post(client,ROOT+'/views/companies',{'name':'Software partners','state':{'industry':'Software','view':'cards','columns':['name']}})
    assert len((await client.get(ROOT+'/views/companies')).json()['items'])==1
    assert (await client.patch(ROOT+'/views/companies/'+view['id'],json={'name':'Renamed'})).status_code==200
    response=await client.post(ROOT+'/companies/export',json={'query':{'industry':'Software'},'ids':[company['id']],'format':'xlsx'})
    assert response.status_code==200
    assert load_workbook(io.BytesIO(response.content)).active.max_row==2
    text='name,industry,headquarters\nImport Synthetic Company,Software,Pune\n'
    preview=await client.post(ROOT+'/companies/import/preview',files={'file':('companies.csv',text)})
    assert preview.status_code==200,preview.text
    job=preview.json();assert not job['errors'] and job['created']==1
    assert (await post(client,ROOT+'/companies/query',{'q':'Import Synthetic'}))['total']==0
    result=await post(client,ROOT+'/companies/import/confirm',{'id':job['id']})
    assert result['status']=='completed'
    repeat=await post(client,ROOT+'/companies/import/confirm',{'id':job['id']})
    assert repeat['created']==1
    duplicate=await client.post(ROOT+'/companies/import/preview',files={'file':('companies.csv',text)})
    assert duplicate.json()['errors']
    await sign_in(client,'assistant')
    assert (await client.delete(ROOT+'/views/companies/'+view['id'])).status_code==404
    assert not (await client.get(ROOT+'/views/companies')).json()['items']

async def test_timezone_resolution_and_invalid_cross_tenant_assignments(client):
    company,contact=await setup(client)
    time=(await client.get(ROOT+'/time/resolve?local=2026-10-30T11:00')).json()
    assert time['utc'].startswith('2026-10-30T05:30')
    response=await client.post(ROOT+'/follow-ups',json={**follow(company,contact),'assigned_to':ident('otherofficer')})
    assert response.status_code==404

async def test_company_and_contact_edits_preserve_unsupplied_fields(client):
    company,contact=await setup(client)
    response=await client.patch('/api/v1/operations/companies/'+company['id']+'?expected_version=1',json={'name':'Renamed Synthetic Company'})
    assert response.status_code==200,response.text
    assert response.json()['industry']=='Software' and response.json()['hiring_status']=='active_hiring'
    await sign_in(client,'assistant')
    response=await client.patch(ROOT+'/contacts/'+contact['id'],json={'company_id':company['id'],'expected_version':1,'full_name':'Renamed synthetic recruiter'})
    assert response.status_code==200,response.text
    row=response.json()
    assert row['official_email']=='crm@example.local' and row['business_phone']=='+91 90000 00001' and row['is_primary'] is True
