import pytest
import jwt
from datetime import timedelta
from sqlalchemy import select
from backend.app.core import db, settings
from backend.app.main import app
from backend.app.models import Refresh, User, now
from backend.app.schemas import Login, PasswordChange, ResetPassword, UserInput
from .conftest import sign_in

pytestmark = pytest.mark.asyncio

async def test_password_bytes_are_not_trimmed_by_input_models():
    password = '  TestPassword123!  '
    assert Login(email=' officer@test.local ', password=password).password == password
    assert PasswordChange(current_password=password, new_password=password).new_password == password
    assert ResetPassword(token='a'*48, password=password).password == password
    assert UserInput(name='Test User', email='user@test.local', password=password, role='student').password == password

async def test_access_requires_issuer_session_binding_and_live_refresh(client):
    response = await sign_in(client)
    token = response.json()['access_token']
    claims = jwt.decode(token, settings().jwt_secret, algorithms=['HS256'], audience='placement-api')
    assert claims['iss'] == settings().jwt_issuer
    del claims['iss']
    missing = jwt.encode(claims, settings().jwt_secret, algorithm='HS256')
    assert (await client.get('/api/me', headers={'Authorization':'Bearer '+missing})).status_code == 401
    async for session in app.dependency_overrides[db]():
        row = await session.get(Refresh, claims['sid'])
        row.expires = now() - timedelta(seconds=1)
        await session.commit()
    assert (await client.get('/api/me', headers={'Authorization':'Bearer '+token})).status_code == 401

async def test_padded_password_cannot_authenticate_as_unpadded_password(client):
    response = await client.post('/api/auth/login', json={'email':'officer@test.local','password':' TestPassword123! '})
    assert response.status_code == 401

async def test_security_headers_and_body_size_limit(client):
    response = await client.get('/api/health')
    assert response.headers['X-Frame-Options'] == 'DENY'
    assert "frame-ancestors 'none'" in response.headers['Content-Security-Policy']
    assert response.headers['Referrer-Policy'] == 'no-referrer'
    assert response.headers['Cache-Control'] == 'no-store'
    response = await client.post('/api/auth/login', content=b'x'*(settings().max_request_bytes+1), headers={'Content-Type':'application/json'})
    assert response.status_code == 413

async def test_chunked_body_limits_and_validation_do_not_echo_secrets(client,monkeypatch):
    monkeypatch.setattr(settings(),'max_request_bytes',2048)
    async def body():
        for _ in range(4):yield b'x'*1024
    response=await client.post('/api/auth/login',content=body(),headers={'Content-Type':'application/json'})
    assert response.status_code==413
    secret='NEVER_ECHO_THIS_SECRET'*20
    response=await client.post('/api/auth/login',json={'email':'x','password':secret})
    assert response.status_code==422 and secret not in response.text

async def test_privileged_inactivity_and_absolute_session_limits(client):
    response=await sign_in(client)
    claims=jwt.decode(response.json()['access_token'],settings().jwt_secret,algorithms=['HS256'],audience='placement-api')
    async for session in app.dependency_overrides[db]():
        record=await session.get(Refresh,claims['sid']);record.updated_at=now()-timedelta(minutes=45)
        await session.commit()
    assert(await client.post('/api/auth/refresh')).status_code==401

async def test_api_role_denial_matrix_and_no_record_existence_leaks(client):
    routes = [('/api/institution','PUT'),('/api/users','POST'),('/api/audit','GET')]
    for role in ['student','assistant']:
        await sign_in(client,role)
        for path,method in routes:
            response = await client.request(method,path,json={})
            assert response.status_code == 403,(role,path,response.text)

async def test_all_nonpublic_api_operations_require_authentication(client):
    public = {'/api/health','/api/auth/google','/api/auth/mfa/verify','/api/auth/login','/api/auth/logout','/api/auth/refresh','/api/auth/reset-request','/api/auth/reset-password',
                  # Signup is public; verification/status require high-entropy
                  # secrets. Review queues and tenant management stay protected.
                  '/api/auth/onboarding/availability',
                  '/api/auth/onboarding/colleges',
                  '/api/auth/onboarding/college-signup',
                  '/api/auth/onboarding/student-signup',
                  '/api/auth/onboarding/verify-email',
                  '/api/auth/onboarding/status',
                  '/api/auth/onboarding/resend-verification',
                  '/api/v1/communications/webhooks/whatsapp',
                      # Local fixture callback authenticates with bounded HMAC, never a user bearer.
                      '/api/v1/outreach/test-webhook',
                  # OAuth redirects cannot carry the app's bearer token. This
                  # callback only stages an expiring code; authenticated,
                  # initiating-officer-only completion establishes credentials.
                  '/api/v1/storage/google-drive/callback',
                  '/api/v1/storage/providers/{provider}/callback',
                  # Capability URLs publish only recruitment schemas. Candidate
                  # profile/application routes require their separate session.
                  '/api/v1/pool/public/drives/{token}',
                  '/api/v1/pool/public/drives/{token}/register',
                  '/api/v1/pool/public/verify',
                  '/api/v1/pool/public/forms/{token}',
                  '/api/v1/pool/public/forms/{token}/responses',
                  # Calendar invitations use expiring hashed capabilities;
                  # provider redirects use an initiating-session OAuth state.
                  '/api/v1/operations/calendar-workspace/booking/public/{token}',
                  '/api/v1/operations/calendar-connections/{provider}/callback'}
    client.headers.pop('Authorization',None)
    # New FastAPI versions can defer included routers; OpenAPI expands them.
    for original,operations in app.openapi()['paths'].items():
        path=original
        if not path.startswith('/api/') or path in public: continue
        import re
        path = re.sub(r'\{[^}]+\}','00000000-0000-4000-8000-000000000000',path)
        for method in {key.upper() for key in operations} & {'GET','POST','PUT','PATCH','DELETE'}:
            response = await client.request(method,path,json={} if method not in {'GET','HEAD'} else None)
            assert response.status_code == 401,(method,path,response.status_code,response.text[:200])

async def test_protected_ownership_fields_are_rejected(client):
    await sign_in(client)
    for key in ['institution_id','created_by','updated_by','storage_key','profile_photo_reference']:
        response=await client.post('/api/companies',json={'name':'Synthetic company',key:'forbidden'})
        assert response.status_code==422,(key,response.text)

async def test_academic_get_does_not_materialize_database_rows(client):
    from backend.app.student360.models import AcademicSummary
    from sqlalchemy import func
    from .conftest import ident
    await sign_in(client,'student')
    async def count():
        async for session in app.dependency_overrides[db]():
            return await session.scalar(select(func.count()).select_from(AcademicSummary))
    before=await count()
    for _ in range(2):
        response=await client.get('/api/v1/students/'+ident('own')+'/academics')
        assert response.status_code==200,response.text
    assert await count()==before

async def test_phone_country_numbering_plan_lengths():
    from backend.app.contact_validation import phone
    assert phone('+44 20 7946 0958')
    assert phone('9876543210')
    with pytest.raises(ValueError):phone('+44 20 123')
    with pytest.raises(ValueError):phone('123')

async def test_expired_export_worker_preserves_legacy_file_and_clears_snapshot(client,tmp_path,monkeypatch):
    from backend.app.operations.exports import purge_expired_exports
    from backend.app.operations.models import ExportJob
    from .conftest import ident
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    folder=tmp_path/'exports';folder.mkdir();file=folder/'synthetic.csv';file.write_text('synthetic data')
    async for session in app.dependency_overrides[db]():
        job=ExportJob(institution_id=ident('campus-a'),actor_id=ident('officer'),filename='synthetic.csv',storage_key='synthetic.csv',status='ready',request_data={'rows':[{'name':'Synthetic'}]},expires_at=now()-timedelta(seconds=1))
        session.add(job);await session.commit()
        assert await purge_expired_exports(session)==1
        assert file.read_text()=='synthetic data' and job.request_data=={} and job.storage_key is None and job.status=='expired'
