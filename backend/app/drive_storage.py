"""Institution-scoped Drive storage. Only opaque references enter business tables.

The encrypted vault contains credentials and remote object metadata, never file
contents. Keep it on a private persistent volume shared by API and workers.
"""
import base64
import hashlib
import json
import os
import re
import secrets
import time
import uuid
from pathlib import Path
from urllib.parse import urlencode

import httpx
from cryptography.fernet import Fernet
from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import HTMLResponse, Response, FileResponse
from pydantic import BaseModel, Field
from .core import settings
from .private_files import private_path
from .security import require

router = APIRouter(prefix='/api/v1/storage/google-drive', tags=['Google Drive storage'])
SCOPE = 'https://www.googleapis.com/auth/drive.file'
API = 'https://www.googleapis.com/drive/v3/files'


def configured():
    c = settings()
    return bool(c.google_drive_client_id and c.google_drive_client_secret and
                c.google_drive_redirect_uri and c.google_drive_encryption_key)


def vault_path(name):
    if not re.fullmatch(r'[a-z]+-[a-f0-9-]+', name):
        raise HTTPException(404, 'Storage reference unavailable')
    root = Path(settings().google_drive_credentials_path)
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    return root / name


def cipher():
    key = settings().google_drive_encryption_key
    if not key:
        raise HTTPException(503, 'Google Drive encryption is not configured')
    return Fernet(key.get_secret_value().encode())


def load(name):
    path = vault_path(name)
    if not path.is_file():
        return None
    try:
        return json.loads(cipher().decrypt(path.read_bytes()))
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(503, 'Google Drive connection cannot be read') from None


def save(name, value):
    path = vault_path(name)
    temporary = path.with_name(path.name + '.' + uuid.uuid4().hex)
    try:
        with temporary.open('xb') as stream:
            os.chmod(temporary, 0o600)
            stream.write(cipher().encrypt(json.dumps(value).encode()))
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    finally:
        temporary.unlink(missing_ok=True)


async def google(method, url, max_bytes=1_000_000, **kwargs):
    try:
        async with httpx.AsyncClient(timeout=45, follow_redirects=False) as client:
            async with client.stream(method, url, **kwargs) as stream:
                if stream.status_code not in {200, 201, 204}:
                    status = 404 if stream.status_code == 404 else 503
                    raise HTTPException(status, 'Google Drive request failed; check connection, permissions and available storage')
                chunks = []
                size = 0
                async for chunk in stream.aiter_bytes():
                    size += len(chunk)
                    if size > max_bytes:
                        raise HTTPException(409, 'Stored file exceeds its recorded size')
                    chunks.append(chunk)
                response = httpx.Response(stream.status_code, content=b''.join(chunks))
    except httpx.HTTPError:
        raise HTTPException(503, 'Google Drive is unavailable; try again later') from None
    return response


async def token(connection):
    if not configured() or not connection.get('refresh_token'):
        raise HTTPException(503, 'Google Drive connection is not configured; reconnect the institution account')
    response = await google('POST', 'https://oauth2.googleapis.com/token', data={
        'client_id': settings().google_drive_client_id,
        'client_secret': settings().google_drive_client_secret.get_secret_value(),
        'refresh_token': connection['refresh_token'], 'grant_type': 'refresh_token'})
    return response.json()['access_token']


@router.get('')
async def status(actor=Depends(require('admin.write'))):
    has_connection = vault_path('connection-' + actor.institution_id).is_file()
    connection = load('connection-' + actor.institution_id) if configured() else None
    return {'configured': configured(), 'connected': bool(connection and connection.get('enabled')),
            'provider': 'google_drive' if has_connection else 'local',
            'folder_name': 'Placement Officer documents' if connection else None}


@router.post('/connect')
async def connect(actor=Depends(require('admin.write'))):
    if not configured():
        raise HTTPException(503, 'Configure Google Drive OAuth and encryption on the server first')
    attempt = uuid.uuid4().hex
    verifier = secrets.token_urlsafe(48)
    save('state-' + attempt, {'actor': actor.id, 'institution': actor.institution_id,
                             'expires': time.time() + 600, 'verifier': verifier})
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b'=').decode()
    return {'attempt': attempt, 'url': 'https://accounts.google.com/o/oauth2/v2/auth?' + urlencode({
        'client_id': settings().google_drive_client_id, 'redirect_uri': settings().google_drive_redirect_uri,
        'response_type': 'code', 'scope': SCOPE, 'access_type': 'offline', 'prompt': 'consent',
        'state': attempt, 'code_challenge': challenge, 'code_challenge_method': 'S256'})}


@router.get('/callback', response_class=HTMLResponse)
async def callback(state: str = '', code: str = '', error: str = ''):
    if not re.fullmatch(r'[a-f0-9]{32}', state):
        raise HTTPException(400, 'Invalid connection attempt')
    pending = load('state-' + state)
    if not pending or pending['expires'] < time.time() or pending.get('code') or pending.get('error'):
        raise HTTPException(400, 'Connection attempt expired or already received')
    if not code and not error:
        raise HTTPException(400, 'Google did not return an authorization code')
    pending.update({'code': code[:4096], 'error': bool(error)})
    save('state-' + state, pending)
    return HTMLResponse('<p>Return to Institution settings and click Finish connection.</p>',
                        headers={'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer',
                                 'Content-Security-Policy': "default-src 'none'; frame-ancestors 'none'"})


class Complete(BaseModel):
    attempt: str = Field(pattern=r'^[a-f0-9]{32}$')


@router.post('/complete')
async def complete(data: Complete, actor=Depends(require('admin.write'))):
    if not configured():
        raise HTTPException(503, 'Google Drive server configuration is incomplete')
    name = 'state-' + data.attempt
    pending = load(name)
    if not pending or pending['expires'] < time.time() or pending['actor'] != actor.id or pending['institution'] != actor.institution_id:
        raise HTTPException(400, 'Connection attempt expired or belongs to another officer')
    if pending.get('error'):
        vault_path(name).unlink(missing_ok=True)
        raise HTTPException(400, 'Google Drive permission was declined')
    if not pending.get('code'):
        raise HTTPException(409, 'Complete Google consent in the browser first')
    # Claim once across processes; the callback alone cannot replace credentials.
    try:
        vault_path(name).rename(vault_path('claimed-' + data.attempt))
    except (FileNotFoundError, FileExistsError):
        raise HTTPException(409, 'Connection attempt already completed') from None
    try:
        result = (await google('POST', 'https://oauth2.googleapis.com/token', data={
            'client_id': settings().google_drive_client_id,
            'client_secret': settings().google_drive_client_secret.get_secret_value(),
            'redirect_uri': settings().google_drive_redirect_uri, 'code': pending['code'],
            'code_verifier': pending['verifier'], 'grant_type': 'authorization_code'})).json()
        if not result.get('refresh_token') or SCOPE not in result.get('scope', '').split():
            raise HTTPException(400, 'Google did not grant offline file access; connect again')
        headers = {'Authorization': 'Bearer ' + result['access_token']}
        old = load('connection-' + actor.institution_id)
        if old:
            # Reconnect must retain access to the original folder and documents.
            await google('GET', API + '/' + old['folder'], headers=headers,
                         params={'fields': 'id', 'supportsAllDrives': 'true'})
            folder = old['folder']
        else:
            folder = (await google('POST', API, headers=headers, params={'fields': 'id'}, json={
                'name': 'Placement Officer documents', 'mimeType': 'application/vnd.google-apps.folder'})).json()['id']
        save('connection-' + actor.institution_id, {'refresh_token': result['refresh_token'],
             'folder': folder, 'enabled': True, 'connected_by': actor.id})
    finally:
        vault_path('claimed-' + data.attempt).unlink(missing_ok=True)
    return {'connected': True}


@router.post('/disconnect')
async def disconnect(actor=Depends(require('admin.write'))):
    connection = load('connection-' + actor.institution_id)
    if connection:
        # Retain folder identity so reconnect cannot silently strand old files.
        connection['refresh_token'] = None
        connection['enabled'] = False
        save('connection-' + actor.institution_id, connection)
    return {'connected': False}


async def put(content, institution, filename, mime, subdirectory=''):
    connection = load('connection-' + str(institution))
    if connection and not configured():
        raise HTTPException(503, 'Google Drive server configuration is incomplete')
    if not connection:
        key = str(uuid.uuid4()) + Path(filename).suffix
        path = private_path(key, subdirectory)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        return key
    if not connection.get('enabled'):
        raise HTTPException(503, 'Reconnect the institution Google Drive before uploading files')
    access = await token(connection)
    boundary = uuid.uuid4().hex
    metadata = json.dumps({'name': filename, 'parents': [connection['folder']]}).encode()
    body = (f'--{boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'.encode() + metadata +
            f'\r\n--{boundary}\r\nContent-Type: {mime}\r\n\r\n'.encode() + content + f'\r\n--{boundary}--\r\n'.encode())
    remote = (await google('POST', 'https://www.googleapis.com/upload/drive/v3/files',
        params={'uploadType': 'multipart', 'fields': 'id', 'supportsAllDrives': 'true'},
        headers={'Authorization': 'Bearer ' + access, 'Content-Type': 'multipart/related; boundary=' + boundary},
        content=body)).json()['id']
    key = 'gd:' + uuid.uuid4().hex
    try:
        save('object-' + key[3:], {'institution': str(institution), 'file': remote,
                                 'checksum': hashlib.sha256(content).hexdigest(), 'size': len(content)})
    except Exception:
        # A failed local metadata write must not knowingly leave an orphan.
        try:
            await google('DELETE', API + '/' + remote, headers={'Authorization': 'Bearer ' + access},
                         params={'supportsAllDrives': 'true'})
        except HTTPException:
            pass
        raise
    return key


def remote_object(key, institution):
    if not re.fullmatch(r'gd:[a-f0-9]{32}', key):
        raise HTTPException(404, 'File unavailable')
    obj = load('object-' + key[3:])
    if not obj or obj['institution'] != str(institution):
        raise HTTPException(404, 'File unavailable')
    connection = load('connection-' + str(institution))
    if not connection or not connection.get('enabled'):
        raise HTTPException(503, 'Reconnect the institution Google Drive to access this file')
    return obj, connection


async def read(key, institution, subdirectory=''):
    if not key.startswith('gd:'):
        path = private_path(key, subdirectory)
        if not path.is_file():
            raise HTTPException(404, 'File unavailable')
        return path.read_bytes()
    obj, connection = remote_object(key, institution)
    access = await token(connection)
    response = await google('GET', API + '/' + obj['file'], headers={'Authorization': 'Bearer ' + access},
                            params={'alt': 'media', 'supportsAllDrives': 'true'}, max_bytes=obj['size'])
    content = response.content
    if len(content) != obj['size'] or hashlib.sha256(content).hexdigest() != obj['checksum']:
        raise HTTPException(409, 'Stored file changed outside the app; upload a new version')
    return content


async def remove(key, institution, subdirectory=''):
    if not key.startswith('gd:'):
        private_path(key, subdirectory).unlink(missing_ok=True)
        return
    obj, connection = remote_object(key, institution)
    access = await token(connection)
    try:
        await google('DELETE', API + '/' + obj['file'], headers={'Authorization': 'Bearer ' + access},
                     params={'supportsAllDrives': 'true'})
    except HTTPException as error:
        if error.status_code != 404:
            raise
    vault_path('object-' + key[3:]).unlink(missing_ok=True)


async def file_response(key, institution, filename=None, media_type='application/pdf', subdirectory='', headers=None):
    headers = {'Cache-Control': 'no-store', 'Content-Security-Policy': "sandbox; default-src 'none'", **(headers or {})}
    if not key.startswith('gd:'):
        path = private_path(key, subdirectory)
        if not path.is_file():
            raise HTTPException(404, 'File unavailable')
        return FileResponse(path, filename=filename, media_type=media_type, headers=headers)
    content = await read(key, institution)
    if filename:
        from urllib.parse import quote
        headers['Content-Disposition'] = "attachment; filename*=UTF-8''" + quote(filename, safe='')
    return Response(content, media_type=media_type, headers=headers)
