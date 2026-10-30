import pytest
from .conftest import sign_in

pytestmark = pytest.mark.asyncio

async def test_login_remember_option_survives_rotation(client):
    response=await client.post('/api/auth/login',json={'email':'officer@test.local','password':'TestPassword123!','remember':False})
    assert response.status_code==200
    assert all('max-age=' not in header.lower() for header in response.headers.get_list('set-cookie'))
    assert client.cookies.get('placement_remember')=='0'
    rotated=await client.post('/api/auth/refresh')
    assert rotated.status_code==200
    assert all('max-age=' not in header.lower() for header in rotated.headers.get_list('set-cookie'))
    await client.post('/api/auth/logout')
    assert client.cookies.get('placement_refresh') is None and client.cookies.get('placement_remember') is None
    persistent=await client.post('/api/auth/login',json={'email':'officer@test.local','password':'TestPassword123!','remember':True})
    assert persistent.status_code==200
    assert any('Max-Age=604800' in header for header in persistent.headers.get_list('set-cookie'))


async def test_anonymous_blocked(client):
    assert (await client.get('/api/students')).status_code == 401


async def test_student_cannot_read_peer_or_list(client):
    await sign_in(client, 'student')
    assert (await client.get('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d')).status_code == 200
    assert (await client.get('/api/students/2150576f-1d52-5110-98a1-dad3b17f4b78')).status_code == 404
    assert (await client.get('/api/students')).status_code == 403


async def test_institution_isolation(client):
    await sign_in(client)
    assert (await client.get('/api/students/ab620e49-2a33-548b-bb1a-a6e6c9146296')).status_code == 404
    response = await client.get('/api/students')
    assert {x['id'] for x in response.json()['items']} == {'4c16bdb6-6dca-538d-9bff-33e32523130d', '2150576f-1d52-5110-98a1-dad3b17f4b78'}


async def test_assistant_restricted_admin(client):
    await sign_in(client, 'assistant')
    assert (await client.put('/api/institution', json={'name': 'Hacked', 'code': 'X'})).status_code == 403
    assert (await client.post('/api/users', json={'name': 'Evil', 'email': 'evil@test.local', 'password': 'TestPassword123!', 'role': 'officer'})).status_code == 403
    assert (await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/archive')).status_code == 403


async def test_student_only_allowed_sections(client):
    await sign_in(client, 'student')
    assert (await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/sections/skills', json={'data': {'name': 'Python'}})).status_code == 403
    assert (await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/sections/guardians', json={'data': {'name': 'Private'}})).status_code == 403
    assert (await client.post('/api/students/2150576f-1d52-5110-98a1-dad3b17f4b78/sections/skills', json={'data': {'name': 'Python'}})).status_code == 404
    assert (await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/sections/certifications', json={'data': {'title': 'Test', 'verification': 'verified'}})).status_code == 422
    assert (await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/semesters', json={'number': 1, 'sgpa': 9})).status_code == 403


async def test_refresh_replay_revokes_family(client):
    await sign_in(client)
    old_cookie = client.cookies.get('placement_refresh')
    response = await client.post('/api/auth/refresh')
    assert response.status_code == 200
    new_token = response.json()['access_token']
    replay = await client.post('/api/auth/refresh', headers={'Cookie': 'placement_refresh='+old_cookie})
    assert replay.status_code == 401
    assert (await client.get('/api/me', headers={'Authorization': 'Bearer '+new_token})).status_code == 401


async def test_logout_revokes_access(client):
    await sign_in(client)
    assert (await client.post('/api/auth/logout')).status_code == 200
    assert (await client.get('/api/me')).status_code == 401


async def test_cross_origin_refresh_blocked(client):
    await sign_in(client)
    assert (await client.post('/api/auth/refresh', headers={'Origin': 'https://attacker.example'})).status_code == 403


async def test_lockout_after_five_failures(client):
    for _ in range(5):
        assert (await client.post('/api/auth/login', json={'email': 'officer@test.local', 'password': 'wrong'})).status_code == 401
    assert (await client.post('/api/auth/login', json={'email': 'officer@test.local', 'password': 'TestPassword123!'})).status_code == 401


async def test_documents_hidden_from_students(client):
    import io
    from pypdf import PdfWriter
    writer = PdfWriter(); writer.add_blank_page(width=72, height=72)
    buffer = io.BytesIO(); writer.write(buffer)
    await sign_in(client)
    response = await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/documents', files={'file': ('evidence.pdf', buffer.getvalue(), 'application/pdf')})
    assert response.status_code == 200
    assert 'storage_key' not in response.json()
    id = response.json()['id']
    await sign_in(client, 'student')
    assert (await client.get('/api/documents/'+id)).status_code == 403


async def test_reset_tokens_one_time_and_revoke_sessions(client, tmp_path, monkeypatch):
    import json
    from backend.app.core import settings
    monkeypatch.setattr(settings(), 'reset_outbox', str(tmp_path))
    await sign_in(client)
    assert (await client.post('/api/auth/reset-request', json={'email': 'officer@test.local'})).status_code == 200
    token = json.loads(next(tmp_path.glob('*.json')).read_text())['token']
    response = await client.post('/api/auth/reset-password', json={'token': token, 'password': 'ChangedPassword456!'})
    assert response.status_code == 200
    assert (await client.get('/api/me')).status_code == 401
    assert (await client.post('/api/auth/reset-password', json={'token': token, 'password': 'AnotherPassword789!'})).status_code == 400


async def test_officer_can_disable_assistant_but_not_self(client):
    await sign_in(client)
    assert (await client.patch('/api/users/6576a57f-5079-55e5-b1af-5cce6962425f', json={'role': 'student', 'active': False})).status_code == 422
    assert (await client.patch('/api/users/f2c1d9b8-f741-5c6a-b218-80244999e9be', json={'role': 'assistant', 'active': False})).status_code == 200
    assert (await client.post('/api/auth/login', json={'email': 'assistant@test.local', 'password': 'TestPassword123!'})).status_code == 401
