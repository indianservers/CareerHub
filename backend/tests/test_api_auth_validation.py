"""Authentication claims must fail before reaching UUID database lookups."""
from datetime import timedelta
from types import SimpleNamespace
from unittest.mock import AsyncMock

import jwt
import pytest
from fastapi import HTTPException
from starlette.requests import Request

from backend.app.core import settings
from backend.app.models import now
from backend.app.security import decode_access
from .conftest import ident, sign_in


def access_token(**overrides):
    claims = {'sub': ident('officer'), 'sid': ident('session'),
              'iss': settings().jwt_issuer, 'aud': settings().jwt_audience,
              'iat': now(), 'nbf': now(), 'exp': now() + timedelta(minutes=5),
              'jti': ident('token')}
    claims.update(overrides)
    return jwt.encode(claims, settings().jwt_secret, algorithm='HS256')


@pytest.mark.parametrize('field', ['sub', 'sid'])
@pytest.mark.parametrize('value', ['invalid', '', [], {}, 123, None])
def test_invalid_session_identifiers_are_rejected(field, value):
    with pytest.raises(jwt.InvalidTokenError):
        decode_access(access_token(**{field: value}))


def test_uuid_claims_are_normalized():
    claims = decode_access(access_token(sub=ident('officer').upper(), sid=ident('session').replace('-', '')))
    assert claims['sub'] == ident('officer')
    assert claims['sid'] == ident('session')


@pytest.mark.asyncio
async def test_invalid_signed_session_returns_unauthorized(client):
    response = await client.get('/api/me', headers={'Authorization': 'Bearer ' + access_token(sid=[])})
    assert response.status_code == 401


@pytest.mark.asyncio
async def test_self_access_changes_rejected_for_equivalent_uuid_spellings(client):
    await sign_in(client)
    own_id = ident('officer')
    for identifier in (own_id.upper(), own_id.replace('-', ''), own_id):
        response = await client.patch('/api/users/' + identifier,
                                      json={'active': False, 'role': 'assistant'})
        assert response.status_code == 422, response.text
        assert (await client.get('/api/me')).status_code == 200


@pytest.mark.asyncio
@pytest.mark.parametrize('scheme', ['Bearer', 'bearer', 'BEARER'])
async def test_separate_database_auth_accepts_case_insensitive_scheme(monkeypatch, scheme):
    from backend.app import database_security
    monkeypatch.setattr(database_security, 'settings', lambda: SimpleNamespace(
        student_database_url='student', auth_database_url='auth'))
    session = SimpleNamespace(get=AsyncMock(return_value=None))

    class Context:
        async def __aenter__(self):
            return session

        async def __aexit__(self, *args):
            pass

    monkeypatch.setattr(database_security, 'factory', lambda *args: Context)
    request = Request({'type': 'http', 'path': '/api/me',
                       'headers': [(b'authorization', (scheme + ' ' + access_token()).encode())]})
    # All schemes must reach live-session validation; this synthetic session is absent.
    with pytest.raises(HTTPException) as error:
        async with database_security.request_session(request):
            pytest.fail('Missing session must not authenticate')
    assert error.value.status_code == 401
    assert session.get.await_count == 2
