import time,base64
import pytest
from cryptography.fernet import Fernet
from .conftest import sign_in,ident
from .test_student360 import post
pytestmark=pytest.mark.asyncio

async def test_atomic_onboarding_rolls_back_retries_and_versions(client):
    await sign_in(client)
    data={'company':{'name':'Atomic Company'},'contacts':[{'full_name':'First HR','official_email':'first@example.com'},{'full_name':'Second HR','official_email':'bad'}],'request_key':'atomic-request-1'}
    response=await client.post('/api/v1/crm/onboarding',json=data)
    assert response.status_code==422,response.text
    assert response.json()['detail']['contact_index']==1
    companies=(await client.post('/api/v1/crm/companies/query',json={'q':'Atomic Company'})).json()
    assert companies['total']==0
    data['contacts'][1]['official_email']='second@example.com'
    result=await post(client,'/api/v1/crm/onboarding',data)
    assert len(result['contacts'])==2
    replay=await post(client,'/api/v1/crm/onboarding',data)
    assert replay==result
    changed={**data,'company':{'name':'Different'}}
    assert (await client.post('/api/v1/crm/onboarding',json=changed)).status_code==409
    update={**data,'company_id':result['company']['id'],'expected_version':result['company']['record_version'],'request_key':'atomic-request-2','contacts':[{'id':result['contacts'][0]['id'],'expected_version':1,'full_name':'Updated HR'}]}
    updated=await post(client,'/api/v1/crm/onboarding',update)
    assert updated['contacts'][0]['full_name']=='Updated HR'
    assert (await client.post('/api/v1/crm/onboarding',json={**update,'request_key':'stale-request-key'})).status_code==409

async def test_private_versioned_drafts_and_search_pagination(client):
    await sign_in(client)
    saved=await client.put('/api/v1/crm/onboarding/drafts/new',json={'company':{'name':'Draft'},'contacts':[]})
    assert saved.status_code==200,saved.text
    assert (await client.put('/api/v1/crm/onboarding/drafts/new',json={'company':{},'expected_version':99})).status_code==409
    await sign_in(client,'assistant')
    assert (await client.get('/api/v1/crm/onboarding/drafts/new')).json()['draft'] is None
    await sign_in(client)
    for n in range(3):
        await post(client,'/api/v1/crm/onboarding',{'company':{'name':f'Searchable Company {n}'},'contacts':[{'full_name':f'Searchable HR {n}'}],'request_key':f'search-request-{n}'})
    pages=[(await client.get('/api/v1/grids/search/global',params={'q':'Searchable','size':2,'page':n})).json() for n in [1,2,3]]
    assert pages[0]['total']==6
    assert len({r['id'] for p in pages for r in p['items']})==6
    assert any(r['module']=='contacts' and '/contacts?selected=' in r['path'] for p in pages for r in p['items'])
    await sign_in(client,'student')
    assert not (await client.get('/api/v1/grids/search/global',params={'q':'Searchable'})).json()['items']

async def test_totp_rfc_vector_and_enrollment_replay(client,monkeypatch):
    from backend.app.core import settings
    from backend.app.mfa import totp
    secret=base64.b32encode(b'12345678901234567890').decode()
    assert totp(secret,59//30,8)=='94287082'
    monkeypatch.setattr(settings(),'mfa_encryption_key',__import__('pydantic').SecretStr(Fernet.generate_key().decode()))
    await sign_in(client)
    enrollment=await post(client,'/api/auth/mfa/enroll',{'password':'TestPassword123!'})
    code=totp(enrollment['enrollment_secret'],int(time.time())//30)
    result=await post(client,'/api/auth/mfa/verify',{'challenge':enrollment['challenge'],'code':code})
    assert len(result['recovery_codes'])==10
    assert (await client.post('/api/auth/mfa/verify',json={'challenge':enrollment['challenge'],'code':code})).status_code==401
    login=await post(client,'/api/auth/login',{'email':'officer@test.local','password':'TestPassword123!'})
    assert login['mfa_required'] and login['enrollment_secret'] is None
    assert (await client.post('/api/auth/mfa/verify',json={'challenge':login['challenge'],'code':code})).status_code==401
    recovered=await post(client,'/api/auth/mfa/verify',{'challenge':login['challenge'],'code':result['recovery_codes'][0]})
    assert recovered['access_token']
    assert (await client.post('/api/auth/mfa/verify',json={'challenge':login['challenge'],'code':result['recovery_codes'][0]})).status_code==401

async def test_reports_include_operational_datasets_and_private_schedules(client):
    from datetime import datetime,timedelta,timezone
    await sign_in(client)
    catalog=(await client.get('/api/v1/custom-reports/catalog')).json()
    assert {'contacts','follow-ups','communications','applications'} <= {r['id'] for r in catalog['items']}
    report={'dataset':'students','columns':['name'],'format':'csv'}
    schedule=await post(client,'/api/v1/report-schedules',{'name':'Daily report','report':report,'interval_minutes':1440,'next_run':(datetime.now(timezone.utc)+timedelta(days=1)).isoformat()})
    assert schedule['name']=='Daily report'
    await sign_in(client,'assistant')
    assert not (await client.get('/api/v1/report-schedules')).json()['items']
    assert (await client.post('/api/v1/report-schedules/'+schedule['id']+'/disable')).status_code==404


async def test_scheduled_report_worker_and_permission_revocation(client):
    from datetime import timedelta
    from sqlalchemy import select,delete
    from backend.app.main import app
    from backend.app.core import db
    from backend.app.models import now,UserRole
    from backend.app.grids.schedules import ReportSchedule,ReportRun,process_schedules
    await sign_in(client)
    async for session in app.dependency_overrides[db]():
        schedule=ReportSchedule(institution_id=ident('campus-a'),user_id=ident('officer'),name='Due report',report={'dataset':'students','columns':['name'],'format':'csv'},interval_minutes=60,next_run=now()-timedelta(minutes=1))
        session.add(schedule);await session.commit();schedule_id=schedule.id
        assert await process_schedules(session)==1
        run=await session.scalar(select(ReportRun).where(ReportRun.schedule_id==schedule_id))
        assert run.status=='available';run_id=run.id
        assert await process_schedules(session)==0
    downloaded=await client.get('/api/v1/report-schedules/runs/'+run_id+'/download')
    assert downloaded.status_code==200 and 'Own Student' in downloaded.text
    async for session in app.dependency_overrides[db]():
        await session.execute(delete(UserRole).where(UserRole.user_id==ident('officer')));await session.commit()
    assert (await client.get('/api/v1/report-schedules/runs/'+run_id+'/download')).status_code==403

async def test_external_dispatch_commits_intent_and_does_not_retry_uncertain_sends(client,monkeypatch):
    from backend.app.main import app
    from backend.app.core import db,settings
    from backend.app.communications.models import MessageDelivery,CommunicationConsent,ChannelConfiguration
    from backend.app.communications.worker import process_external
    from backend.app.communications.providers import SMTPAdapter
    monkeypatch.setattr(settings(),'external_delivery_enabled',True)
    sent=[]
    async def uncertain(self,*args,**kwargs):sent.append(kwargs['delivery_id']);raise TimeoutError()
    monkeypatch.setattr(SMTPAdapter,'send',uncertain)
    async for session in app.dependency_overrides[db]():
        session.add(ChannelConfiguration(institution_id=ident('campus-a'),channel='email',mode='external',enabled=True))
        session.add(CommunicationConsent(institution_id=ident('campus-a'),student_id=ident('own'),channel='email',allowed=True,source='Synthetic explicit consent',changed_by=ident('officer')))
        delivery=MessageDelivery(institution_id=ident('campus-a'),student_id=ident('own'),user_id=ident('student'),channel='email',subject='Synthetic',body='Test',status='queued')
        session.add(delivery);await session.commit();id=delivery.id
        assert await process_external(session)==1
        assert (await session.get(MessageDelivery,id)).status=='reconciliation_required'
        assert await process_external(session)==0
        assert sent==[id]

async def test_backup_encryption_authenticates_tampering(tmp_path,monkeypatch):
    import os
    from scripts.recovery_bundle import encrypt,decrypt
    monkeypatch.setenv('BACKUP_ENCRYPTION_KEY',base64.urlsafe_b64encode(os.urandom(32)).decode())
    original=tmp_path/'plain';encrypted=tmp_path/'encrypted';restored=tmp_path/'restored'
    original.write_bytes(b'synthetic private archive'*100000)
    encrypt(original,encrypted);decrypt(encrypted,restored)
    assert restored.read_bytes()==original.read_bytes()
    content=bytearray(encrypted.read_bytes());content[100]^=1;encrypted.write_bytes(content)
    with pytest.raises(Exception):decrypt(encrypted,tmp_path/'tampered')


async def test_mfa_challenges_are_required_and_origin_guarded(client):
    client.headers.pop('Authorization',None)
    proof={'challenge':'forged-challenge','code':'000000'}
    assert (await client.post('/api/auth/mfa/verify',json=proof)).status_code==401
    assert (await client.post('/api/auth/mfa/verify',json=proof,headers={'Origin':'https://untrusted.example'})).status_code==403

async def test_report_clock_and_local_time_resolution(client):
    await sign_in(client)
    clock=(await client.get('/api/v1/report-schedules/clock')).json()
    assert clock['timezone']=='Asia/Kolkata'
    resolved=await post(client,'/api/v1/report-schedules/resolve-time',{'local':'2026-11-01T09:00'})
    assert resolved['utc'].startswith('2026-11-01T03:30')


async def test_reconciliation_requires_officer_evidence_and_current_status(client):
    from backend.app.main import app
    from backend.app.core import db
    from backend.app.communications.models import MessageDelivery
    async for session in app.dependency_overrides[db]():
        row=MessageDelivery(institution_id=ident('campus-a'),student_id=ident('own'),channel='email',subject='Synthetic',body='Test',status='reconciliation_required',attempts=1)
        session.add(row);await session.commit();id=row.id
    body={'expected_status':'reconciliation_required','outcome':'not_sent','evidence':'Provider logs confirm request was never accepted'}
    await sign_in(client,'assistant')
    assert (await client.post('/api/v1/communications/deliveries/'+id+'/reconcile',json=body)).status_code==403
    await sign_in(client)
    assert (await post(client,'/api/v1/communications/deliveries/'+id+'/reconcile',body))['status']=='queued'
    assert (await client.post('/api/v1/communications/deliveries/'+id+'/reconcile',json=body)).status_code==409


async def test_enforcing_mfa_invalidates_old_sessions_and_preserves_verified_refresh(client,monkeypatch):
    from backend.app.core import settings
    from backend.app.mfa import totp
    await sign_in(client)
    monkeypatch.setattr(settings(),'require_staff_mfa',True)
    monkeypatch.setattr(settings(),'mfa_encryption_key',__import__('pydantic').SecretStr(Fernet.generate_key().decode()))
    assert (await client.get('/api/me')).status_code==401
    challenge=await post(client,'/api/auth/login',{'email':'officer@test.local','password':'TestPassword123!'})
    result=await post(client,'/api/auth/mfa/verify',{'challenge':challenge['challenge'],'code':totp(challenge['enrollment_secret'],int(time.time())//30)})
    client.headers['Authorization']='Bearer '+result['access_token']
    assert (await client.get('/api/me')).status_code==200
    refreshed=await post(client,'/api/auth/refresh',{})
    client.headers['Authorization']='Bearer '+refreshed['access_token']
    assert (await client.get('/api/me')).status_code==200


async def test_postgresql_query_timeout_cancels_expensive_reads(client,monkeypatch):
    from sqlalchemy import text
    from sqlalchemy.exc import DBAPIError
    from backend.app.main import app
    from backend.app.core import db,settings
    async for session in app.dependency_overrides[db]():
        if session.bind.dialect.name!='postgresql':pytest.skip('PostgreSQL timeout acceptance requires isolated PostgreSQL runner')
        monkeypatch.setattr(settings(),'database_statement_timeout_ms',50)
        with pytest.raises(DBAPIError):await session.execute(text('SELECT pg_sleep(0.2)'))
        await session.rollback()
        monkeypatch.setattr(settings(),'database_statement_timeout_ms',60000)
        assert await session.scalar(text('SELECT 1'))==1


async def test_report_email_requires_deployment_configuration(client):
    from datetime import datetime,timedelta,timezone
    await sign_in(client)
    response=await client.post('/api/v1/report-schedules',json={'name':'Daily','report':{'dataset':'students','columns':['name'],'format':'csv'},'interval_minutes':1440,'next_run':(datetime.now(timezone.utc)+timedelta(days=1)).isoformat(),'email_owner':True})
    assert response.status_code==409
    assert 'workspace downloads' in response.json()['detail']
