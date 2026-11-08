import time
from types import SimpleNamespace

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa

from backend.app import google_auth as google
from backend.app.core import settings
from backend.app.models import User, Institution, now
from datetime import timedelta
from .conftest import ident


@pytest.fixture
def identity(monkeypatch):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    monkeypatch.setattr(google.keys, 'get_signing_key_from_jwt', lambda token: SimpleNamespace(key=key.public_key()))

    def token(**changes):
        claims = dict(sub='firebase-test-user', email='student@test.local', email_verified=True,
                      aud=google.PROJECT, iss='https://securetoken.google.com/' + google.PROJECT,
                      exp=int(time.time()) + 300, iat=int(time.time()), auth_time=int(time.time()),
                      firebase={'sign_in_provider': 'google.com'})
        claims.update(changes)
        return jwt.encode(claims, key, algorithm='RS256', headers={'kid': 'test'})
    return token


@pytest.mark.parametrize('changes', [
    {'aud': 'another-project'}, {'iss': 'https://untrusted.example'},
    {'exp': lambda: int(time.time()) - 60}, {'email_verified': False},
    {'firebase': {'sign_in_provider': 'password'}}, {'auth_time': lambda: int(time.time()) - 600},
    {'auth_time': lambda: int(time.time()) + 600}, {'email': ''},
])
def test_identity_rejects_invalid_claims(identity, changes):
    changes = {key: value() if callable(value) else value for key, value in changes.items()}
    with pytest.raises(jwt.PyJWTError):
        google.verify_identity(identity(**changes))


def test_identity_rejects_forged_signature(identity, monkeypatch):
    token = identity()
    other = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    monkeypatch.setattr(google.keys, 'get_signing_key_from_jwt', lambda token: SimpleNamespace(key=other.public_key()))
    with pytest.raises(jwt.InvalidSignatureError):
        google.verify_identity(token)


@pytest.mark.asyncio
async def test_google_session_and_remember(client, identity):
    result = await client.post('/api/auth/google', json={'id_token': identity(), 'remember': False})
    assert result.status_code == 200, result.text
    assert 'Max-Age' not in result.headers['set-cookie']
    me = await client.get('/api/me', headers={'Authorization': 'Bearer ' + result.json()['access_token']})
    assert me.json()['email'] == 'student@test.local'
    assert (await client.post('/api/auth/refresh')).status_code == 200


@pytest.mark.asyncio
async def test_google_unknown_account_and_origin(client, identity):
    result = await client.post('/api/auth/google', json={'id_token': identity(email='unknown@example.com')})
    assert result.status_code == 403
    result = await client.post('/api/auth/google', headers={'Origin': 'https://evil.example'}, json={'id_token': identity()})
    assert result.status_code == 403
    result = await client.post('/api/auth/google', json={'id_token': 'invalid-token-value-12345'})
    assert result.status_code == 401


@pytest.mark.asyncio
@pytest.mark.parametrize('blocked', ['inactive', 'locked', 'college'])
async def test_google_respects_account_access(client, identity, blocked):
    from backend.app.core import db
    from backend.app.main import app
    async for session in app.dependency_overrides[db]():
        user = await session.get(User, ident('student'))
        if blocked == 'inactive': user.active = False
        if blocked == 'locked': user.locked_until = now() + timedelta(minutes=5)
        if blocked == 'college':
            college = await session.get(Institution, user.institution_id)
            college.status = 'suspended'
        await session.commit()
    result = await client.post('/api/auth/google', json={'id_token': identity()})
    assert result.status_code == 403


@pytest.mark.asyncio
async def test_google_staff_still_requires_mfa(client, identity, monkeypatch):
    from cryptography.fernet import Fernet
    from pydantic import SecretStr
    monkeypatch.setattr(settings(), 'require_staff_mfa', True)
    monkeypatch.setattr(settings(), 'mfa_encryption_key', SecretStr(Fernet.generate_key().decode()))
    result = await client.post('/api/auth/google', json={'id_token': identity(email='officer@test.local')})
    assert result.status_code == 200, result.text
    assert result.json()['mfa_required'] is True
    assert 'access_token' not in result.json()
    assert 'set-cookie' not in result.headers
