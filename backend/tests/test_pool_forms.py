import pytest
from datetime import timedelta
from sqlalchemy import select, func
from backend.app.main import app
from backend.app.core import db, settings
from backend.app.models import now, Student
from backend.app.pool.router import public_db
from backend.app.pool.models import ExternalCandidate, PoolApplication
from backend.app.pool.service import validate_values, evaluate, transition, safe_cell
from fastapi import HTTPException
from .conftest import sign_in, ident

ROOT = '/api/v1/pool'


@pytest.fixture
def gateway(client, monkeypatch):
    app.dependency_overrides[public_db] = app.dependency_overrides[db]
    monkeypatch.setattr(settings(), 'environment', 'test')


async def setup_drive(client, code='POOL-A'):
    await sign_in(client)
    company = await client.post('/api/companies', json={'name': 'Pool Employer ' + code})
    assert company.status_code in {200, 201}, company.text
    data = {'title': 'Graduate hiring ' + code, 'code': code, 'company_id': company.json()['id'], 'job_title': 'Engineer', 'scheduled_at': (now() + timedelta(days=10)).isoformat(), 'application_start': (now() - timedelta(days=1)).isoformat(), 'application_end': (now() + timedelta(days=5)).isoformat(), 'open_colleges': True, 'eligibility': {'minimum_cgpa': 7, 'maximum_active_backlogs': 0}}
    drive = await client.post(ROOT + '/drives', json=data)
    assert drive.status_code == 201, drive.text
    published = await client.post(ROOT + '/drives/' + drive.json()['id'] + '/publish')
    assert published.status_code == 200, published.text
    return drive.json()


@pytest.mark.asyncio
async def test_external_isolation_reuse_and_duplicate(client, gateway):
    first = await setup_drive(client)
    qr = await client.get(ROOT + '/qr', params={'path': '/public/pool/' + first['registration_token']})
    assert qr.status_code == 200 and qr.content.startswith(b'\x89PNG'), qr.text[:100] if qr.status_code != 200 else ''
    second = await setup_drive(client, 'POOL-B')
    college = await client.post(ROOT + '/colleges', json={'name': 'Visiting College', 'code': 'VISIT'})
    assert college.status_code == 201, college.text
    client.headers.pop('Authorization')
    registration = {'full_name': 'External Learner', 'email': 'learner@example.com', 'college_id': college.json()['id'], 'profile': {'cgpa': 8.2, 'active_backlogs': 0}, 'consent': True}
    response = await client.post(ROOT + '/public/drives/' + first['registration_token'] + '/register', json=registration)
    assert response.status_code == 202, response.text
    verification = await client.post(ROOT + '/public/verify', json={'token': response.json()['test_verification_token']})
    assert verification.status_code == 200, verification.text
    token = verification.json()['candidate_token']
    client.headers['X-Candidate-Token'] = token
    path = ROOT + '/public/drives/' + first['registration_token'] + '/apply'
    applied = await client.post(path, json={'values': {}, 'consent': True})
    assert applied.status_code == 201, applied.text
    duplicate = await client.post(path, json={'values': {}, 'consent': True})
    assert duplicate.status_code == 409, duplicate.text
    another = await client.post(ROOT + '/public/drives/' + second['registration_token'] + '/apply', json={'values': {}, 'consent': True})
    assert another.status_code == 201, another.text
    assert (await client.get(ROOT + '/public/me')).json()['full_name'] == 'External Learner'
    assert (await client.get(ROOT + '/external-candidates')).status_code == 401
    client.headers['Authorization'] = 'Bearer ' + token
    assert (await client.get('/api/students')).status_code == 401
    await sign_in(client)
    external = (await client.get(ROOT + '/external-candidates')).json()
    assert external['total'] == 1
    applications = (await client.get(ROOT + '/applications')).json()
    assert applications['total'] == 2
    assert all(x['source'] == 'external' for x in applications['items'])
    original = applications['items'][0]
    change = await client.post(ROOT + '/applications/' + original['id'] + '/stage', json={'stage': 'eligible', 'reason': 'Academic details reviewed', 'expected_version': 1})
    assert change.status_code == 200, change.text
    stale = await client.post(ROOT + '/applications/' + original['id'] + '/stage', json={'stage': 'shortlisted', 'reason': 'Reviewed', 'expected_version': 1})
    assert stale.status_code == 409
    history = (await client.get(ROOT + '/applications/' + original['id'] + '/history')).json()
    assert history[-1]['detail']['previous'] == 'verification_pending'
    override = app.dependency_overrides[db]
    async for session in override():
        assert await session.scalar(select(func.count()).select_from(Student)) == 3
        assert await session.scalar(select(func.count()).select_from(ExternalCandidate)) == 1


@pytest.mark.asyncio
async def test_forms_version_integrity_and_permissions(client, gateway):
    await sign_in(client)
    fields = [{'id': 'name', 'type': 'short_text', 'label': 'Name', 'required': True}, {'id': 'extra', 'type': 'short_text', 'label': 'Extra', 'required': True, 'page': 1, 'visible_when': {'field': 'name', 'equals': 'show'}}]
    created = await client.post(ROOT + '/forms', json={'title': 'Registration', 'fields': fields})
    assert created.status_code == 201, created.text
    row = created.json()
    published = await client.post(ROOT + '/forms/' + row['id'] + '/publish')
    assert published.status_code == 200, published.text
    first_version = published.json()['id']
    client.headers.pop('Authorization')
    path = ROOT + '/public/forms/' + row['public_token']
    bad = await client.post(path + '/responses', json={'consent': True, 'values': {'name': 'show'}})
    assert bad.status_code == 422, bad.text
    response = await client.post(path + '/responses', json={'consent': True, 'values': {'name': '=HYPERLINK("bad")'}})
    assert response.status_code == 201, response.text
    await sign_in(client)
    detail = (await client.get(ROOT + '/forms/' + row['id'])).json()
    update = await client.put(ROOT + '/forms/' + row['id'], json={'title': 'Changed schema', 'fields': [{'id': 'other', 'type': 'number', 'label': 'Age'}], 'expected_version': detail['record_version']})
    assert update.status_code == 200, update.text
    assert (await client.post(ROOT + '/forms/' + row['id'] + '/publish')).status_code == 200
    responses = (await client.get(ROOT + '/forms/' + row['id'] + '/responses')).json()
    assert responses['items'][0]['version_id'] == first_version
    assert 'name' in responses['items'][0]['values']
    exported = await client.get(ROOT + '/forms/' + row['id'] + '/export')
    assert exported.status_code == 200, exported.text
    assert "'=HYPERLINK" in exported.text
    await sign_in(client, 'assistant')
    assert (await client.post(ROOT + '/forms/' + row['id'] + '/publish')).status_code == 403
    await sign_in(client, 'student')
    assert (await client.get(ROOT + '/forms')).status_code == 403


def test_eligibility_and_transition_rules():
    assert evaluate({'minimum_cgpa': 7, 'maximum_active_backlogs': 0}, {'cgpa': 8, 'active_backlogs': 0})['outcome'] == 'eligible'
    assert evaluate({'minimum_cgpa': 7}, {})['outcome'] == 'ineligible'
    with pytest.raises(HTTPException):
        transition('eligible', 'offered', ['eligible', 'shortlisted', 'offered'], {'outcome': 'eligible'})
    assert safe_cell('  =SUM(1)') == "'  =SUM(1)"
    assert safe_cell(0) == '0'
    with pytest.raises(HTTPException):
        validate_values([{'id': 'age', 'type': 'number', 'label': 'Age', 'required': True}], {'age': True})


@pytest.mark.asyncio
async def test_scoped_college_approval_saved_views_and_filters(client, gateway):
    drive = await setup_drive(client)
    college = (await client.post(ROOT + '/colleges', json={'name': 'Partner', 'code': 'PARTNER'})).json()
    path = ROOT + '/drives/' + drive['id'] + '/colleges'
    approved = await client.put(path, json={'college_id': college['id'], 'status': 'approved', 'capacity': 10})
    assert approved.status_code == 200, approved.text
    saved = await client.post(ROOT + '/views', json={'module': 'external', 'name': 'Strong academics', 'filters': {'min_cgpa': 8, 'max_active_backlogs': 0}})
    assert saved.status_code == 200, saved.text
    views = await client.get(ROOT + '/views?module=external')
    assert len(views.json()) == 1
    filtered = await client.get(ROOT + '/external-candidates', params={'min_cgpa': 8, 'stage': 'eligible', 'verified': True})
    assert filtered.status_code == 200, filtered.text
    assert (await client.get(ROOT + '/external-candidates', params={'registered_after': '2026-01-01T00:00:00'})).status_code == 422
    assert (await client.get(ROOT + '/external-candidates', params={'reference': 'invalid-reference'})).status_code == 422
    await sign_in(client, 'assistant')
    assert (await client.put(path, json={'college_id': college['id'], 'status': 'approved'})).status_code == 403
    assert (await client.get(ROOT + '/views?module=external')).json() == []
    await sign_in(client, 'otherofficer')
    assert (await client.get(ROOT + '/forms/' + saved.json()['id'])).status_code == 404
    assert (await client.put(path, json={'college_id': college['id'], 'status': 'approved'})).status_code == 404


@pytest.mark.asyncio
async def test_response_deduplication_and_campaign_identity(client, gateway):
    await sign_in(client)
    form = (await client.post(ROOT + '/forms', json={'title': 'Email policy', 'fields': [{'id': 'email', 'type': 'email', 'label': 'Email', 'required': True}], 'settings': {'duplicate_policy': 'email'}})).json()
    assert (await client.post(ROOT + '/forms/' + form['id'] + '/publish')).status_code == 200
    campaign = await client.post(ROOT + '/campaigns', json={'form_id': form['id'], 'name': 'Partner college invitation'})
    assert campaign.status_code == 201, campaign.text
    client.headers.pop('Authorization')
    path = ROOT + '/public/forms/' + form['public_token'] + '/responses'
    payload = {'values': {'email': 'applicant@example.com'}, 'consent': True, 'campaign_token': campaign.json()['token']}
    submitted = await client.post(path, json=payload)
    assert submitted.status_code == 201, submitted.text
    assert (await client.post(path, json=payload)).status_code == 409
    payload['values']['email'] = 'someoneelse@example.com'
    payload['campaign_token'] = 'unrecognized-public-capability'
    assert (await client.post(path, json=payload)).status_code == 404
    await sign_in(client)
    response = (await client.get(ROOT + '/forms/' + form['id'] + '/responses')).json()['items'][0]
    assert response['campaign_id'] == campaign.json()['id']
    review = await client.post(ROOT + '/forms/' + form['id'] + '/review', json={'identities': [response['id']], 'status': 'approved', 'reason': 'Response checked'})
    assert review.status_code == 200, review.text

@pytest.mark.asyncio
async def test_drive_workspace_filters_and_summary(client):
    first = await setup_drive(client, 'FILTER-A')
    second = await setup_drive(client, 'FILTER-B')
    first_company = next(row['company_id'] for row in (await client.get(ROOT + '/drives')).json()['items'] if row['id'] == first['id'])
    listed = await client.get(ROOT + '/drives', params={'company_id': first_company, 'type': 'multi'})
    assert listed.status_code == 200, listed.text
    data = listed.json()
    assert data['total'] == 1
    assert data['items'][0]['id'] == first['id']
    assert data['items'][0]['applications'] == 0
    assert data['items'][0]['placed'] == 0
    assert data['partner_companies'] == 2
    assert (await client.get(ROOT + '/drives', params={'type': 'single'})).json()['total'] == 0
    assert (await client.get(ROOT + '/drives', params={'date_from': '2040-01-01'})).json()['total'] == 0
    assert (await client.get(ROOT + '/drives', params={'date_from': '2030-01-01', 'date_to': '2020-01-01'})).status_code == 422
    assert (await client.get(ROOT + '/drives', params={'company_id': ident('foreign-company')})).json()['total'] == 0
    by_company = await client.get(ROOT + '/drives', params={'q': 'Pool Employer FILTER-B'})
    assert [row['id'] for row in by_company.json()['items']] == [second['id']]
    await sign_in(client, 'otherofficer')
    assert (await client.get(ROOT + '/drives')).json()['total'] == 0


@pytest.mark.asyncio
async def test_staff_external_create_import_summary_and_isolation(client):
    await sign_in(client)
    college=(await client.post(ROOT+'/colleges',json={'name':'Demo Visiting Institute','code':'DEMO-X'})).json()
    payload={'full_name':'External Demo','email':'external.demo@example.invalid','college_id':college['id'],'profile':{'degree':'B.Tech','graduation_year':2027}}
    response=await client.post(ROOT+'/external-candidates',json=payload)
    assert response.status_code==201,response.text
    assert (await client.post(ROOT+'/external-candidates',json=payload)).status_code==409
    result=(await client.get(ROOT+'/external-candidates')).json()
    assert result['summary']['total']==1 and result['summary']['applied']==0
    assert result['courses']=={'B.Tech':1}
    assert result['items'][0]['college_name']=='Demo Visiting Institute'
    assert result['items'][0]['applications_count']==0
    assert (await client.get(ROOT+'/external-candidates',params={'applied':True})).json()['total']==0
    assert (await client.get(ROOT+'/external-candidates',params={'applied':False})).json()['total']==1
    template=await client.get(ROOT+'/external-template')
    assert template.status_code==200 and template.content.startswith(b'PK')
    csv='full_name,email,college_code,degree,graduation_year\nImported Student,imported@example.invalid,DEMO-X,MBA,2026\n'
    imported=await client.post(ROOT+'/external-import',files={'file':('students.csv',csv,'text/csv')})
    assert imported.status_code==201 and imported.json()['created']==1,imported.text
    assert (await client.post(ROOT+'/external-import',files={'file':('students.csv',csv,'text/csv')})).status_code==409
    bad=await client.post(ROOT+'/external-import',files={'file':('bad.xlsx',b'invalid workbook','application/octet-stream')})
    assert bad.status_code==422,bad.text
    assert (await client.get(ROOT+'/external-candidates')).json()['summary']['total']==2
    await sign_in(client,'student')
    assert (await client.post(ROOT+'/external-candidates',json={**payload,'email':'denied@example.invalid'})).status_code==403
    assert (await client.get(ROOT+'/external-candidates')).status_code==403


@pytest.mark.asyncio
async def test_application_dashboard_filters_exports_and_atomic_import(client,gateway):
    drive=await setup_drive(client,'APP-DASH')
    college=(await client.post(ROOT+'/colleges',json={'name':'Applications College','code':'APP-COL'})).json()
    people=[]
    for n in range(3):
        value=(await client.post(ROOT+'/external-candidates',json={'full_name':f'Dashboard Candidate {n}','email':f'app{n}@example.invalid','college_id':college['id'],'profile':{'cgpa':8.2,'active_backlogs':0}})).json()
        people.append(value)
    override=app.dependency_overrides[db]
    async for session in override():
        for value in people:
            row=await session.get(ExternalCandidate,value['id']);row.verified_at=now()
        await session.commit()
    result=await client.post(ROOT+'/applications',json={'drive_id':drive['id'],'external_id':people[0]['id']})
    assert result.status_code==201,result.text
    assert result.json()['stage']=='verification_pending'
    assert (await client.post(ROOT+'/applications',json={'drive_id':drive['id'],'external_id':people[0]['id']})).status_code==409
    listing=await client.get(ROOT+'/applications',params={'q':'Candidate 0','drive_id':drive['id'],'college_id':college['id'],'source':'external'})
    assert listing.status_code==200,listing.text
    value=listing.json()
    assert value['summary']['total']==value['summary']['pending']==1
    assert value['summary']['colleges']==1
    assert value['sources']=={'external':1,'internal':0}
    assert value['items'][0]['company_name'] and value['items'][0]['drive_title']
    assert value['trend'][0]['count']==1
    assert (await client.get(ROOT+'/applications',params={'q':'unmatched'})).json()['total']==0
    csv=await client.get(ROOT+'/applications',params={'format':'csv'})
    assert csv.status_code==200 and 'Dashboard Candidate 0' in csv.text
    excel=await client.get(ROOT+'/applications',params={'format':'xlsx'})
    assert excel.status_code==200 and excel.content.startswith(b'PK')
    assert (await client.get(ROOT+'/application-template')).content.startswith(b'PK')
    csv='drive_code,source,candidate_reference\nAPP-DASH,external,app1@example.invalid\nAPP-DASH,external,missing@example.invalid\n'
    bad=await client.post(ROOT+'/application-import',files={'file':('apps.csv',csv,'text/csv')})
    assert bad.status_code==422,bad.text
    assert (await client.get(ROOT+'/applications')).json()['total']==1
    csv='drive_code,source,candidate_reference\nAPP-DASH,external,app1@example.invalid\n'
    imported=await client.post(ROOT+'/application-import',files={'file':('apps.csv',csv,'text/csv')})
    assert imported.status_code==201 and imported.json()['created']==1,imported.text
    assert (await client.get(ROOT+'/applications')).json()['total']==2
    await sign_in(client,'student')
    assert (await client.get(ROOT+'/applications')).status_code==403
    assert (await client.post(ROOT+'/applications',json={'drive_id':drive['id'],'external_id':people[2]['id']})).status_code==403
