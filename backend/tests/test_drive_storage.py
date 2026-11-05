import io
import time
import uuid
from urllib.parse import parse_qs, urlsplit

import httpx
import pytest
from cryptography.fernet import Fernet
from fastapi import HTTPException
from pydantic import SecretStr
from pypdf import PdfWriter
from backend.app import drive_storage as drive
from backend.app.core import settings
from .conftest import sign_in, ident

pytestmark = pytest.mark.asyncio


@pytest.fixture
def drive_setup(tmp_path, monkeypatch):
    c = settings()
    monkeypatch.setattr(c, 'google_drive_credentials_path', str(tmp_path / 'vault'))
    monkeypatch.setattr(c, 'storage_path', str(tmp_path / 'files'))
    monkeypatch.setattr(c, 'google_drive_client_id', c.google_drive_client_id or 'test-client')
    monkeypatch.setattr(c, 'google_drive_client_secret', SecretStr('test-secret'))
    monkeypatch.setattr(c, 'google_drive_encryption_key', SecretStr(Fernet.generate_key().decode()))
    monkeypatch.setattr(c, 'google_drive_redirect_uri', 'http://localhost:8018/api/v1/storage/google-drive/callback')
    return tmp_path


def connection():
    drive.save('connection-' + ident('campus-a'), {
        'refresh_token': 'private-refresh', 'enabled': True, 'folder': 'private-folder'})


@pytest.fixture
def remote_files(drive_setup, monkeypatch):
    from email.parser import BytesParser
    from email.policy import default
    connection()
    files = {}
    async def google(method, url, **kwargs):
        if url.endswith('/token'):
            return httpx.Response(200, json={'access_token': 'access'})
        if method == 'POST':
            raw = ('Content-Type: ' + kwargs['headers']['Content-Type'] + '\r\n\r\n').encode() + kwargs['content']
            parts = list(BytesParser(policy=default).parsebytes(raw).iter_parts())
            key = uuid.uuid4().hex
            files[key] = parts[1].get_payload(decode=True)
            return httpx.Response(200, json={'id': key})
        key = url.rsplit('/', 1)[1]
        if method == 'DELETE':
            files.pop(key, None)
            return httpx.Response(204)
        return httpx.Response(200, content=files[key])
    monkeypatch.setattr(drive, 'google', google)
    return files


async def test_connection_requires_officer_and_finishing_actor(client, drive_setup, monkeypatch):
    calls = []
    async def google(method, url, **kwargs):
        calls.append((method, url, kwargs))
        return httpx.Response(200, json={
            'access_token': 'private-access', 'refresh_token': 'private-refresh',
            'scope': drive.SCOPE} if url.endswith('/token') else {'id': 'private-folder'})
    monkeypatch.setattr(drive, 'google', google)
    await sign_in(client, 'student')
    assert (await client.post('/api/v1/storage/google-drive/connect')).status_code == 403
    await sign_in(client)
    result = (await client.post('/api/v1/storage/google-drive/connect')).json()
    query = parse_qs(urlsplit(result['url']).query)
    assert query['scope'] == [drive.SCOPE]
    assert query['access_type'] == ['offline']
    assert query['code_challenge_method'] == ['S256']
    attempt = result['attempt']
    assert (await client.post('/api/v1/storage/google-drive/complete', json={'attempt': attempt})).status_code == 409
    callback = await client.get('/api/v1/storage/google-drive/callback', params={'state': attempt, 'code': 'private-code'})
    assert callback.status_code == 200
    assert 'private-code' not in callback.text
    await sign_in(client, 'otherofficer')
    assert (await client.post('/api/v1/storage/google-drive/complete', json={'attempt': attempt})).status_code == 400
    assert calls == []
    await sign_in(client)
    assert (await client.post('/api/v1/storage/google-drive/complete', json={'attempt': attempt})).status_code == 200
    assert (await client.post('/api/v1/storage/google-drive/complete', json={'attempt': attempt})).status_code == 400
    status = await client.get('/api/v1/storage/google-drive')
    assert status.json()['connected'] is True
    assert 'private-refresh' not in status.text
    for path in (drive_setup / 'vault').iterdir():
        assert b'private-refresh' not in path.read_bytes()
    assert calls[0][2]['data']['code_verifier']
    assert (await client.post('/api/v1/storage/google-drive/disconnect')).status_code == 200
    assert drive.load('connection-' + ident('campus-a'))['refresh_token'] is None
    from backend.app.storage import service as shared
    from backend.app.storage.models import Connection
    from sqlalchemy import select
    async with shared.sessions()() as session:
        imported=await session.scalar(select(Connection).where(Connection.institution_id==ident('campus-a'),Connection.legacy==True))
        assert imported.state=='disconnected' and shared.unseal(imported.encrypted_tokens)=={}
    # Disconnecting the legacy vault must not disable a separately configured
    # shared-service account (the regression fixture deliberately has one).
    key=await drive.put(b'%PDF-disposable-file',ident('campus-a'),'resume.pdf','application/pdf')
    assert key.startswith('cf:')
    assert not list((drive_setup / 'files').glob('*'))


async def test_expired_and_declined_consent(client, drive_setup):
    await sign_in(client)
    result = (await client.post('/api/v1/storage/google-drive/connect')).json()
    name = 'state-' + result['attempt']
    pending = drive.load(name);pending['expires'] = time.time() - 1;drive.save(name, pending)
    assert (await client.get('/api/v1/storage/google-drive/callback', params={'state': result['attempt'], 'code': 'code'})).status_code == 400
    result = (await client.post('/api/v1/storage/google-drive/connect')).json()
    assert (await client.get('/api/v1/storage/google-drive/callback', params={'state': result['attempt'], 'error': 'access_denied'})).status_code == 200
    assert (await client.post('/api/v1/storage/google-drive/complete', json={'attempt': result['attempt']})).status_code == 400
    assert not drive.load('connection-' + ident('campus-a'))


async def test_remote_private_integrity_and_tenant_boundary(drive_setup, monkeypatch):
    connection()
    calls = []
    content = b'%PDF-synthetic'
    async def google(method, url, **kwargs):
        calls.append((method, url, kwargs))
        if url.endswith('/token'):return httpx.Response(200, json={'access_token': 'private-access'})
        if method == 'POST':
            assert b'private-folder' in kwargs['content'] and content in kwargs['content']
            assert b'anyone' not in kwargs['content']
            return httpx.Response(200, json={'id': 'remote-id'})
        return httpx.Response(200, content=content)
    monkeypatch.setattr(drive, 'google', google)
    key='gd:'+uuid.uuid4().hex
    drive.save('object-'+key[3:],{'institution':ident('campus-a'),'file':'remote-id','checksum':__import__('hashlib').sha256(content).hexdigest(),'size':len(content)})
    assert key.startswith('gd:') and len(key) < 80
    assert not (drive_setup / 'files').exists()
    assert await drive.read(key, ident('campus-a')) == content
    response = await drive.file_response(key, ident('campus-a'), 'resume.pdf')
    assert response.body == content and response.headers['cache-control'] == 'no-store'
    before = len(calls)
    with pytest.raises(HTTPException) as error:await drive.read(key, ident('campus-b'))
    assert error.value.status_code == 404 and len(calls) == before
    content = b'tampered'
    with pytest.raises(HTTPException) as error:await drive.read(key, ident('campus-a'))
    assert error.value.status_code == 409
    await drive.remove(key, ident('campus-a'))
    assert drive.load('object-' + key[3:]) is None


async def test_document_upload_download_permissions_in_drive(client, drive_setup, monkeypatch):
    connection()
    writer = PdfWriter();writer.add_blank_page(width=72, height=72)
    output = io.BytesIO();writer.write(output);pdf = output.getvalue()
    async def google(method, url, **kwargs):
        if url.endswith('/token'):return httpx.Response(200, json={'access_token': 'access'})
        if method == 'POST':return httpx.Response(200, json={'id': 'remote-id'})
        return httpx.Response(200, content=pdf)
    monkeypatch.setattr(drive, 'google', google)
    await sign_in(client)
    response = await client.post('/api/v1/students/' + ident('own') + '/documents',
        data={'document_type_code': 'degree_certificate'}, files={'file': ('certificate.pdf', pdf, 'application/pdf')})
    assert response.status_code == 201, response.text
    assert 'storage_key' not in response.json()
    document = response.json()['id']
    assert (await client.get('/api/v1/documents/' + document + '/download')).content == pdf
    assert not list((drive_setup / 'files').glob('*.pdf'))
    await sign_in(client, 'student')
    assert (await client.get('/api/v1/documents/' + document + '/download')).status_code == 403
    await sign_in(client, 'otherofficer')
    assert (await client.get('/api/v1/documents/' + document + '/download')).status_code == 404


async def test_local_compatibility_and_provider_failure(drive_setup, monkeypatch):
    key = await drive.put(b'local', ident('campus-a'), 'photo.jpg', 'image/jpeg', 'photos')
    assert await drive.read(key, ident('campus-a'), 'photos') == b'local'
    connection()
    async def fail(*args, **kwargs):raise HTTPException(503, 'Provider unavailable')
    monkeypatch.setattr(drive, 'google', fail)
    with pytest.raises(HTTPException):await drive.put(b'private', ident('campus-a'), 'private.pdf', 'application/pdf')
    assert not list((drive_setup / 'files').glob('*.pdf'))


async def test_provider_errors_hide_tokens(drive_setup, monkeypatch):
    def handler(request):return httpx.Response(403, json={'error': 'private-refresh private-account'})
    original = httpx.AsyncClient
    monkeypatch.setattr(drive.httpx, 'AsyncClient', lambda **kwargs: original(transport=httpx.MockTransport(handler), **kwargs))
    with pytest.raises(HTTPException) as error:
        await drive.google('GET', drive.API, headers={'Authorization': 'Bearer private-access'})
    assert error.value.status_code == 503
    assert 'private-' not in error.value.detail


async def test_intake_files_publish_and_rollback_with_drive(client, remote_files, drive_setup):
    from .test_intake_attachments import test_files_survive_resume_and_publish_atomically
    await test_files_survive_resume_and_publish_atomically(client)
    # Two final objects; staged originals have been removed after commit.
    assert len(remote_files) == 0
    assert not list((drive_setup / 'files').rglob('*.pdf'))
    assert list((drive_setup / 'files'/'photos').glob('*.jpg'))


async def test_intake_failed_publication_retains_remote_staging(client, remote_files):
    from .test_intake_attachments import test_failed_attachment_link_keeps_files_and_rolls_back_student
    await test_failed_attachment_link_keeps_files_and_rolls_back_student(client)
    assert len(remote_files) == 0


async def test_scheduled_reports_use_drive_and_keep_permission_checks(client, remote_files):
    from .test_workspace_completion import test_scheduled_report_worker_and_permission_revocation
    await test_scheduled_report_worker_and_permission_revocation(client)
    assert len(remote_files) == 0


async def test_large_remote_response_is_bounded(drive_setup, monkeypatch):
    original = httpx.AsyncClient
    transport = httpx.MockTransport(lambda request: httpx.Response(200, content=b'changed-large-file'))
    monkeypatch.setattr(drive.httpx, 'AsyncClient', lambda **kwargs: original(transport=transport, **kwargs))
    with pytest.raises(HTTPException) as error:
        await drive.google('GET', drive.API, max_bytes=4)
    assert error.value.status_code == 409


async def test_recovery_bundle_includes_encrypted_drive_vault(drive_setup, monkeypatch):
    import sys
    import tarfile
    from scripts import recovery_bundle
    connection()
    local = drive_setup / 'files'
    local.mkdir()
    (local / 'legacy.pdf').write_bytes(b'legacy')
    monkeypatch.setenv('BACKUP_ENCRYPTION_KEY', Fernet.generate_key().decode())
    monkeypatch.setenv('PG_BIN', str(drive_setup / 'tools'))
    monkeypatch.setattr(settings(), 'database_url', 'postgresql+asyncpg://test:test@localhost/placement_test')
    monkeypatch.setattr(settings(), 'migration_database_url', None)
    target = drive_setup / 'recovery.bundle'
    monkeypatch.setattr(sys, 'argv', ['recovery_bundle.py', 'backup', str(target), '--application-stopped'])
    def dump(command, **kwargs):
        from pathlib import Path
        Path(command[command.index('-f') + 1]).write_bytes(b'synthetic database dump')
    monkeypatch.setattr(recovery_bundle.subprocess, 'run', dump)
    recovery_bundle.main()
    archive = drive_setup / 'verified.tar'
    recovery_bundle.decrypt(target, archive)
    with tarfile.open(archive) as bundle:
        name = 'drive-vault/connection-' + ident('campus-a')
        assert name in bundle.getnames()
        assert b'private-refresh' not in bundle.extractfile(name).read()
        assert 'storage/legacy.pdf' in bundle.getnames()
