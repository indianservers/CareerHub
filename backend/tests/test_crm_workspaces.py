import io
import pytest
from datetime import timedelta
from openpyxl import load_workbook
from backend.app.models import now
from .conftest import sign_in,ident
from .test_student360 import post
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/crm'

async def test_independent_hr_identity_and_multiple_employers(client):
    await sign_in(client)
    person=await post(client,ROOT+'/contacts',{'full_name':'QA Independent Recruiter','official_email':'independent@example.invalid'})
    assert person['company_id'] is None
    result=await post(client,ROOT+'/contacts/query',{'q':'QA Independent'})
    assert result['total']==1 and result['items'][0]['company_name'] is None
    detail=(await client.get(ROOT+'/contacts/'+person['id'])).json()
    assert detail['company'] is None and len(detail['relationships'])==1
    companies=[]
    for name in ['QA First Employer','QA Second Employer']:
        companies.append(await post(client,'/api/v1/operations/companies',{'name':name,'industry':'Software'}))
    first=await post(client,ROOT+'/contacts/'+person['id']+'/associations',{'company_id':companies[0]['id'],'expected_version':person['record_version'],'reason':'Initial employer mapping'})
    second=await post(client,ROOT+'/contacts/'+first['id']+'/associations',{'company_id':companies[1]['id'],'expected_version':first['record_version'],'reason':'Employment changed after campus hiring','move':True})
    detail=(await client.get(ROOT+'/contacts/'+second['id'])).json()
    assert len(detail['relationships'])==3
    assert next(r for r in detail['relationships'] if r['id']==first['id'])['contact_status']=='inactive'
    assert {r['company_id'] for r in detail['relationships']}=={None,companies[0]['id'],companies[1]['id']}
    assert any(r['event_type']=='employment_changed' for r in detail['activity'])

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

async def test_guided_company_and_hr_fields_round_trip(client):
    await sign_in(client)
    company = await post(client, '/api/v1/operations/companies', {
        'name': 'Synthetic Guided Company', 'legal_name': 'Synthetic Guided Company Ltd',
        'industry': 'Software', 'headquarters': 'Hyderabad', 'contact_email': 'careers@synthetic.invalid',
        'contact_phone': '+91 90000 00010', 'city': 'Hyderabad', 'state': 'Telangana', 'country': 'India', 'postal_code': '500001'})
    contact = await post(client, ROOT + '/contacts', {
        'company_id': company['id'], 'full_name': 'Synthetic Recruiter', 'designation': 'Campus Recruiter',
        'reporting_to': 'Head of Talent', 'availability': 'Mon–Fri, 10 AM–5 PM IST', 'department': 'Talent Acquisition',
        'official_email': 'recruiter@synthetic.invalid', 'preferred_channel': 'email'})
    detail = (await client.get(ROOT + '/companies/' + company['id'])).json()
    assert detail['contact_email'] == 'careers@synthetic.invalid'
    assert detail['postal_code'] == '500001'
    assert detail['state'] == 'Telangana'
    detail = (await client.get(ROOT + '/contacts/' + contact['id'])).json()
    assert detail['reporting_to'] == 'Head of Talent'
    assert detail['availability'] == 'Mon–Fri, 10 AM–5 PM IST'
    changed = await client.patch(ROOT + '/contacts/' + contact['id'], json={
        'company_id': company['id'], 'full_name': 'Synthetic Recruiter', 'expected_version': 1,
        'reporting_to': 'Campus Hiring Director'})
    assert changed.status_code == 200, changed.text
    assert changed.json()['reporting_to'] == 'Campus Hiring Director'
    assert changed.json()['availability'] == 'Mon–Fri, 10 AM–5 PM IST'
    invalid = await client.post('/api/v1/operations/companies', json={'name': 'Bad Email Company', 'contact_email': 'not-an-email'})
    assert invalid.status_code == 422
    await sign_in(client, 'otherofficer')
    assert (await client.get(ROOT + '/contacts/' + contact['id'])).status_code == 404


async def test_company_separates_active_vacancies_from_past_hiring(client):
    from .test_operations_1b import recruiting_setup
    await sign_in(client)
    company,_,_,active,_,_=await recruiting_setup(client)
    old=await post(client,'/api/v1/operations/jobs',{
        'company_id':company['id'],'job_title':'Past recruitment','job_code':'PAST-CRM',
        'description':'A completed historical recruitment opening','vacancies':2,
        'status':'closed','application_deadline':(now()-timedelta(days=10)).isoformat(),
    })
    detail=(await client.get(ROOT+'/companies/'+company['id'])).json()
    assert active['id'] in {j['id'] for j in detail['jobs']}
    assert old['id'] not in {j['id'] for j in detail['jobs']}
    assert [j['id'] for j in detail['hiring_history']]==[old['id']]
    other=await post(client,'/api/v1/operations/companies',{'name':'Separate company'})
    assert not (await client.get(ROOT+'/companies/'+other['id'])).json()['hiring_history']

    # A closed opening stays in history even while its drive is still active.
    from backend.app.main import app
    from backend.app.core import db
    from backend.app.operations.models import JobOpening
    from sqlalchemy import update
    dependency=app.dependency_overrides[db]();session=await anext(dependency)
    try:
        await session.execute(update(JobOpening).where(JobOpening.id==active['id']).values(status='closed'))
        await session.commit()
    finally:
        await dependency.aclose()
    detail=(await client.get(ROOT+'/companies/'+company['id'])).json()
    assert active['id'] not in {j['id'] for j in detail['jobs']}
    assert active['id'] in {j['id'] for j in detail['hiring_history']}
