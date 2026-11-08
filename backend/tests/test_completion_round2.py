import hashlib,time
from datetime import timedelta
import pytest
from cryptography.fernet import Fernet
from pydantic import SecretStr
from sqlalchemy import select
from .conftest import sign_in,ident
from .test_student360 import post
from backend.app.core import db,settings
from backend.app.main import app
from backend.app.models import PasswordReset,now
pytestmark=pytest.mark.asyncio

async def test_report_schedule_edit_pause_resume_and_run_now_use_versions(client):
    await sign_in(client)
    root='/api/v1/report-schedules'
    row=await post(client,root,{'name':'Daily','report':{'dataset':'students','columns':['name'],'format':'csv'},'interval_minutes':1440,'next_run':(now()+timedelta(days=1)).isoformat()})
    id=row['id'];version=row['record_version']
    changed=await client.patch(root+'/'+id,json={'name':'Weekly','interval_minutes':10080,'enabled':False,'expected_version':version})
    assert changed.status_code==200,changed.text
    row=changed.json();assert row['name']=='Weekly' and not row['enabled']
    assert (await client.patch(root+'/'+id,json={'name':'Stale','expected_version':version})).status_code==409
    assert (await client.post(root+'/'+id+'/run-now',json={'expected_version':row['record_version']})).status_code==409
    resumed=await client.patch(root+'/'+id,json={'enabled':True,'expected_version':row['record_version']})
    assert resumed.status_code==200
    queued=await post(client,root+'/'+id+'/run-now',{'expected_version':resumed.json()['record_version']})
    from backend.app.grids.schedules import process_schedules
    async for session in app.dependency_overrides[db]():assert await process_schedules(session)==1
    assert (await client.patch(root+'/'+id,json={'name':'Raced worker','expected_version':queued['record_version']})).status_code==409
    await sign_in(client,'otherofficer')
    assert (await client.patch(root+'/'+id,json={'enabled':False,'expected_version':99})).status_code==404

async def enroll(client,monkeypatch):
    from backend.app.mfa import totp
    monkeypatch.setattr(settings(),'mfa_encryption_key',SecretStr(Fernet.generate_key().decode()))
    await sign_in(client)
    challenge=await post(client,'/api/auth/mfa/enroll',{'password':'TestPassword123!'})
    result=await post(client,'/api/auth/mfa/verify',{'challenge':challenge['challenge'],'code':totp(challenge['enrollment_secret'],int(time.time())//30)})
    client.headers['Authorization']='Bearer '+result['access_token']
    return result['recovery_codes']

async def test_mfa_recovery_renewal_invalidates_old_codes_and_disable_revokes_sessions(client,monkeypatch):
    codes=await enroll(client,monkeypatch)
    fresh=await post(client,'/api/auth/mfa/recovery-codes',{'password':'TestPassword123!','code':codes[0]})
    assert len(fresh['recovery_codes'])==10
    assert (await client.post('/api/auth/mfa/disable',json={'password':'TestPassword123!','code':codes[1]})).status_code==401
    response=await post(client,'/api/auth/mfa/disable',{'password':'TestPassword123!','code':fresh['recovery_codes'][0]})
    assert response['sign_in_required']
    assert (await client.get('/api/me')).status_code==401
    result=await post(client,'/api/auth/login',{'email':'officer@test.local','password':'TestPassword123!'})
    assert result['access_token']

async def test_required_staff_mfa_cannot_be_disabled(client,monkeypatch):
    codes=await enroll(client,monkeypatch);monkeypatch.setattr(settings(),'require_staff_mfa',True)
    assert (await client.post('/api/auth/mfa/disable',json={'password':'TestPassword123!','code':codes[0]})).status_code==403
    status=(await client.get('/api/auth/mfa/status')).json()
    assert not status['can_disable'] and status['recovery_codes_remaining']==10

async def test_optional_mfa_allows_password_login_but_preserves_enrolled_factor(client,monkeypatch):
    monkeypatch.setattr(settings(),'require_staff_mfa',False)
    credentials={'email':'officer@test.local','password':'TestPassword123!'}
    login=await post(client,'/api/auth/login',credentials)
    assert login['access_token'] and not login.get('mfa_required')
    await enroll(client,monkeypatch)
    login=await post(client,'/api/auth/login',credentials)
    assert login['mfa_required'] and not login.get('enrollment_secret')
    assert 'access_token' not in login

async def test_production_supports_optional_mfa_with_encryption_key():
    from backend.app.core import Settings
    data=settings().model_dump()
    data.update(environment='production',cookie_secure=True,cors_origins=['https://campus.example.org'],
                require_staff_mfa=False,mfa_encryption_key=SecretStr(Fernet.generate_key().decode()))
    for n,key in enumerate(['database_url','auth_database_url','student_database_url',
                            'student_write_database_url','worker_database_url','migration_database_url']):
        data[key]=f'postgresql+asyncpg://role{n}:test@127.0.0.1/placement'
    assert Settings(**data).require_staff_mfa is False
    data['mfa_encryption_key']=None
    with pytest.raises(ValueError,match='MFA_ENCRYPTION_KEY'):
        Settings(**data)

async def test_recovery_email_is_committed_before_transport_and_uncertain_sends_are_not_retried(client,monkeypatch):
    from backend.app.communications.providers import SMTPAdapter
    from backend.app.recovery import process
    monkeypatch.setattr(settings(),'recovery_email_enabled',True);monkeypatch.setattr(settings(),'external_delivery_enabled',True)
    monkeypatch.setattr(settings(),'smtp_host','synthetic.example.test');monkeypatch.setattr(settings(),'mfa_encryption_key',SecretStr(Fernet.generate_key().decode()))
    calls=[]
    async def uncertain(self,*args,**kwargs):calls.append(args);raise TimeoutError()
    monkeypatch.setattr(SMTPAdapter,'send',uncertain)
    response=await client.post('/api/auth/reset-request',json={'email':'officer@test.local'})
    assert response.status_code==200 and not calls
    async for session in app.dependency_overrides[db]():
        row=await session.scalar(select(PasswordReset).where(PasswordReset.user_id==ident('officer')))
        assert row.delivery_status=='queued' and row.encrypted_token and row.encrypted_token not in response.text
        assert await process(session)==1
        await session.refresh(row);assert row.delivery_status=='reconciliation_required'
        assert await process(session)==0 and len(calls)==1

async def test_readiness_is_officer_only_and_never_returns_secrets(client):
    await sign_in(client,'assistant');assert (await client.get('/api/v1/system/readiness')).status_code==403
    await sign_in(client)
    result=(await client.get('/api/v1/system/readiness')).json()
    assert len(result['checks'])>=8 and not result['production_acceptance_complete']
    assert settings().jwt_secret not in str(result)
    if settings().mfa_encryption_key:assert settings().mfa_encryption_key.get_secret_value() not in str(result)
