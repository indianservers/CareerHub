"""Private, delegated provider adapters. No sharing-link API is used.

Uploads use a stable operation-specific remote name. An interrupted request is
reconciled by that name and checksum before retrying; existing business names are
never overwritten. Google uploads above 5 MB use its resumable transfer endpoint; bounded
retries reconcile/restart objects without permanent server staging.
"""
import asyncio
import logging
from contextvars import ContextVar
import hashlib
import json
import re
from urllib.parse import parse_qs, quote, urlencode, urlsplit
import uuid
import httpx
from fastapi import HTTPException
from ..core import settings

_private_http=ContextVar('private_storage_http',default=False)
class _PrivateTransportLogFilter(logging.Filter):
    def filter(self,record):
        # Download redirects contain bearer-capability URLs. Suppress transport
        # diagnostics for this request even when other HTTP logging is enabled.
        return not _private_http.get()
for _logger in ('httpx','httpcore','httpcore.connection','httpcore.http11','httpcore.http2','httpcore.proxy','httpcore.socks'):
    logging.getLogger(_logger).addFilter(_PrivateTransportLogFilter())


PROVIDERS = ('google_drive', 'onedrive', 'box', 'dropbox')
SCOPES = {
    'google_drive': 'https://www.googleapis.com/auth/drive.file',
    'onedrive': 'offline_access Files.ReadWrite.AppFolder',
    'box': 'root_readwrite',
    'dropbox': 'files.content.read files.content.write files.metadata.read files.metadata.write',
}
LABELS = {'google_drive': 'Google Drive', 'onedrive': 'OneDrive', 'box': 'Box', 'dropbox': 'Dropbox'}


class StorageError(HTTPException):
    def __init__(self, code, message, status=503):
        self.code = code
        super().__init__(status, message)


def config(provider):
    if provider not in PROVIDERS:
        raise StorageError('unknown_provider', 'Unknown storage provider', 422)
    c = settings()
    client = getattr(c, provider + '_client_id')
    secret = getattr(c, provider + '_client_secret')
    redirect = getattr(c, provider + '_redirect_uri')
    if redirect:
        parsed = urlsplit(redirect)
        local = parsed.scheme == 'http' and parsed.hostname in {'localhost', '127.0.0.1', '::1'}
        if (parsed.scheme != 'https' and not (local and c.environment != 'production')) or not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment:
            raise StorageError('callback_configuration', 'Storage OAuth callback configuration is invalid')
    return {'client_id': client, 'client_secret': secret.get_secret_value() if secret else '', 'redirect_uri': redirect}


def configured(provider):
    try:
        return all(config(provider).values()) and bool(settings().storage_encryption_key or settings().google_drive_encryption_key)
    except StorageError:
        return False


def endpoints(provider):
    tenant = quote(settings().onedrive_tenant, safe='')
    return {
        'google_drive': ('https://accounts.google.com/o/oauth2/v2/auth', 'https://oauth2.googleapis.com/token'),
        'onedrive': (f'https://login.microsoftonline.com/{tenant}/oauth2/v2.0/authorize', f'https://login.microsoftonline.com/{tenant}/oauth2/v2.0/token'),
        'box': ('https://account.box.com/api/oauth2/authorize', 'https://api.box.com/oauth2/token'),
        'dropbox': ('https://www.dropbox.com/oauth2/authorize', 'https://api.dropboxapi.com/oauth2/token'),
    }[provider]


def authorization_url(provider, state, challenge):
    cfg = config(provider)
    params = {'client_id': cfg['client_id'], 'redirect_uri': cfg['redirect_uri'], 'response_type': 'code', 'state': state, 'scope': SCOPES[provider]}
    if provider != 'box':
        params.update(code_challenge=challenge, code_challenge_method='S256')
    if provider == 'google_drive': params.update(access_type='offline', prompt='consent')
    if provider == 'dropbox': params.update(token_access_type='offline')
    return endpoints(provider)[0] + '?' + urlencode(params)


def classify(response):
    status = response.status_code
    # Inspect provider machine codes only; never return provider response bodies,
    # which can include account identifiers, capability URLs or credentials.
    body = response.text[:8000].lower()
    if status == 401 or status == 400 and any(code in body for code in ['invalid_grant', 'invalid_token']):
        return StorageError('reconnect_required', 'Storage authorization expired or was revoked. Ask your placement officer to reconnect.', 503)
    if status == 507 or any(code in body for code in ['storagequotaexceeded', 'quota_limit', 'insufficient_space', 'storage_limit_exceeded', 'quota_exceeded']):
        return StorageError('quota_exceeded', 'Cloud storage is full. Free space or choose another configured destination.', 507)
    if status == 403: return StorageError('permission_denied', 'Cloud storage permission is missing. Ask your placement officer to review the connection.', 503)
    if status == 404: return StorageError('remote_missing', 'Cloud file or folder is unavailable.', 404)
    if status == 429: return StorageError('rate_limited', 'Cloud storage is rate limited. Retry shortly.', 503)
    if status == 409: return StorageError('remote_conflict', 'Cloud storage has a conflicting file or folder. Review the destination.', 409)
    if status in {405, 501} or 'notsupported' in body or 'not_supported' in body: return StorageError('operation_unsupported', 'This operation is not supported for this provider account.', 409)
    return StorageError('provider_unavailable', 'Cloud storage could not complete the request. Retry without changing the connection.')


async def _http(method, url, *, limit=2_000_000, retry=False, redirects=False, **kwargs):
    attempts = 3 if retry else 1
    for attempt in range(attempts):
        try:
            async with httpx.AsyncClient(timeout=45, follow_redirects=False) as client:
                async with client.stream(method, url, **kwargs) as response:
                    chunks, size = [], 0
                    async for chunk in response.aiter_bytes():
                        size += len(chunk)
                        if size > (limit if 200 <= response.status_code < 300 else 2_000_000): raise StorageError('size_mismatch', 'Cloud response exceeds its recorded size.', 409)
                        chunks.append(chunk)
                    result = httpx.Response(response.status_code, headers=response.headers, content=b''.join(chunks))
            if redirects and result.status_code in {301, 302, 303, 307, 308}:
                target = result.headers.get('location', '')
                parsed = urlsplit(target)
                allowed = ('boxcloud.com', 'box.com', 'sharepoint.com', 'sharepoint-df.com', '1drv.com', 'storage.live.com', 'onedrive.live.com', 'googleusercontent.com')
                if parsed.scheme != 'https' or parsed.username or parsed.password or not any(parsed.hostname == host or (parsed.hostname or '').endswith('.' + host) for host in allowed):
                    raise StorageError('unsafe_redirect', 'Cloud download returned an unexpected destination.')
                # Capability URLs are backend-only, never logged or sent to the
                # frontend. Do not forward the OAuth Authorization header.
                return await http('GET', target, limit=limit, retry=retry, redirects=False)
            if result.status_code < 400: return result
            if retry and result.status_code in {429, 500, 502, 503, 504} and attempt + 1 < attempts:
                delay = result.headers.get('retry-after', '1')
                if delay.isdigit() and int(delay) <= 2:
                    await asyncio.sleep(int(delay)); continue
            raise classify(result)
        except httpx.HTTPError:
            if retry and attempt + 1 < attempts:
                await asyncio.sleep(attempt + 1); continue
            raise StorageError('upload_interrupted' if method in {'POST', 'PUT'} else 'provider_unavailable', 'Cloud request was interrupted. Retry the file; it was not saved permanently on the server.') from None


async def http(method,url,**kwargs):
    token=_private_http.set(True)
    try:
        async with asyncio.timeout(90):
            return await _http(method,url,**kwargs)
    except TimeoutError:
        raise StorageError('upload_interrupted' if method in {'POST','PUT'} else 'provider_unavailable','Cloud request timed out. Retry; the server has not kept a permanent attachment copy.') from None
    finally:
        _private_http.reset(token)


async def exchange(provider, *, code=None, verifier=None, refresh_token=None):
    cfg = config(provider)
    data = {'client_id': cfg['client_id'], 'client_secret': cfg['client_secret'], 'grant_type': 'refresh_token' if refresh_token else 'authorization_code'}
    if refresh_token: data['refresh_token'] = refresh_token
    else:
        data.update(code=code, redirect_uri=cfg['redirect_uri'])
        if provider != 'box': data['code_verifier'] = verifier
    # Box refresh tokens are single-use. Never automatically replay an uncertain
    # refresh response; the service serializes refreshes in a database row lock.
    result = (await http('POST', endpoints(provider)[1], data=data)).json()
    if not result.get('access_token'):
        raise StorageError('oauth_response', 'The provider did not return an access token. Reconnect.')
    if not refresh_token and not result.get('refresh_token'):
        raise StorageError('offline_access_missing', 'Offline access was not granted. Reconnect and approve offline file access.')
    returned = set(result.get('scope', '').split())
    required = set(SCOPES[provider].split()) - {'offline_access'}
    if returned and not required <= returned:
        raise StorageError('scope_missing', 'The provider did not grant the required file permissions.')
    return result


class Adapter:
    def __init__(self, provider, access_token):
        self.provider = provider
        self.headers = {'Authorization': 'Bearer ' + access_token}

    async def request(self, method, url, **kwargs):
        headers = {**self.headers, **kwargs.pop('headers', {})}
        return await http(method, url, headers=headers, **kwargs)

    def graph(self, item): return 'https://graph.microsoft.com/v1.0/me/drive/items/' + quote(item, safe='')
    def drive(self, item): return 'https://www.googleapis.com/drive/v3/files/' + quote(item, safe='')
    def box(self, kind, item): return 'https://api.box.com/2.0/' + kind + '/' + quote(item, safe='')

    async def dropbox(self, operation, body, **kwargs):
        return await self.request('POST', 'https://api.dropboxapi.com/2/' + operation, json=body, **kwargs)

    async def identity(self, oauth):
        if self.provider == 'google_drive':
            user = (await self.request('GET', 'https://www.googleapis.com/drive/v3/about', params={'fields': 'user(permissionId,displayName,emailAddress)'}, retry=True)).json()['user']
            return user['permissionId'], user.get('emailAddress') or user.get('displayName') or 'Google Drive account', 'root'
        if self.provider == 'onedrive':
            root = (await self.request('GET', 'https://graph.microsoft.com/v1.0/me/drive/special/approot', retry=True)).json()
            return root.get('parentReference', {}).get('driveId') or root['id'], 'OneDrive account · '+(root.get('parentReference', {}).get('driveId') or root['id'])[-8:], root['id']
        if self.provider == 'box':
            user = (await self.request('GET', self.box('users', 'me'), params={'fields': 'id,name,login'}, retry=True)).json()
            return user['id'], user.get('login') or user.get('name') or 'Box account', '0'
        account = oauth.get('account_id')
        if not account: raise StorageError('account_identity_missing', 'Dropbox did not return an account identity. Reconnect.')
        return account, 'Dropbox app folder · ' + account[-6:], ''

    async def folder(self, folder_id):
        if self.provider == 'dropbox' and folder_id == '':
            return {'id':'', 'name':'App folder', 'parent':None, 'path':'', 'folder':True}
        if self.provider == 'google_drive':
            data = (await self.request('GET', self.drive(folder_id), params={'fields': 'id,name,parents,mimeType,trashed', 'supportsAllDrives': 'true'}, retry=True)).json()
            return {'id': data['id'], 'name': data.get('name', ''), 'parent': (data.get('parents') or [None])[0], 'folder': data.get('mimeType') == 'application/vnd.google-apps.folder' and not data.get('trashed')}
        if self.provider == 'onedrive':
            data = (await self.request('GET', self.graph(folder_id), params={'$select': 'id,name,parentReference,folder'}, retry=True)).json()
            return {'id': data['id'], 'name': data.get('name', ''), 'parent': data.get('parentReference', {}).get('id'), 'folder': 'folder' in data}
        if self.provider == 'box':
            data = (await self.request('GET', self.box('folders', folder_id), params={'fields': 'id,name,parent,type'}, retry=True)).json()
            return {'id': data['id'], 'name': data.get('name', ''), 'parent': (data.get('parent') or {}).get('id'), 'folder': data.get('type') == 'folder'}
        data = (await self.dropbox('files/get_metadata', {'path': folder_id})).json()
        path = data.get('path_lower', '')
        return {'id': data['id'], 'name': data.get('name', ''), 'parent': path.rsplit('/', 1)[0] or None, 'path': path, 'folder': data.get('.tag') == 'folder'}

    async def contains(self, root_id, folder_id):
        if self.provider == 'dropbox':
            root, candidate = await self.folder(root_id), await self.folder(folder_id)
            if not candidate['folder'] or not (candidate['id'] == root['id'] or candidate['path'].startswith(root['path'] + '/')):
                raise StorageError('folder_outside_root', 'Choose a folder inside this college connection.', 422)
            return candidate
        current, seen = folder_id, set()
        original = None
        for _ in range(32):
            if not current or current in seen: break
            seen.add(current)
            item = await self.folder(current)
            original = original or item
            if not item['folder']: break
            if item['id'] == root_id: return original
            current = item['parent']
        raise StorageError('folder_outside_root', 'Choose a folder inside this college connection.', 422)

    async def create_folder(self, parent, name):
        if self.provider == 'google_drive':
            data = (await self.request('POST', 'https://www.googleapis.com/drive/v3/files', params={'fields': 'id,name', 'supportsAllDrives': 'true'}, json={'name': name, 'parents': [parent], 'mimeType': 'application/vnd.google-apps.folder'})).json()
        elif self.provider == 'onedrive':
            data = (await self.request('POST', self.graph(parent) + '/children', json={'name': name, 'folder': {}, '@microsoft.graph.conflictBehavior': 'fail'})).json()
        elif self.provider == 'box':
            data = (await self.request('POST', 'https://api.box.com/2.0/folders', json={'name': name, 'parent': {'id': parent}})).json()
        else:
            path = (await self.folder(parent))['path'] if parent else ''
            data = (await self.dropbox('files/create_folder_v2', {'path': path + '/' + name, 'autorename': False})).json()['metadata']
        return {'id': data['id'], 'name': data.get('name', name)}

    async def folders(self, parent, cursor=''):
        if self.provider == 'google_drive':
            safe = parent.replace("'", "\\'")
            data = (await self.request('GET', 'https://www.googleapis.com/drive/v3/files', params={'q': f"'{safe}' in parents and trashed=false and mimeType='application/vnd.google-apps.folder'", 'fields': 'nextPageToken,files(id,name)', 'pageSize': 100, **({'pageToken': cursor} if cursor else {})}, retry=True)).json()
            return {'items': data.get('files', []), 'next_cursor': data.get('nextPageToken')}
        if self.provider == 'onedrive':
            data = (await self.request('GET', self.graph(parent) + '/children', params={'$select': 'id,name,folder', '$top': 100, **({'$skiptoken': cursor} if cursor else {})}, retry=True)).json()
            next_cursor = parse_qs(urlsplit(data.get('@odata.nextLink', '')).query).get('$skiptoken', [None])[0]
            return {'items': [{'id': r['id'], 'name': r['name']} for r in data.get('value', []) if 'folder' in r], 'next_cursor': next_cursor}
        if self.provider == 'box':
            if cursor and not cursor.isdigit(): raise StorageError('invalid_cursor', 'Invalid folder page.', 422)
            offset = int(cursor or 0)
            data = (await self.request('GET', self.box('folders', parent) + '/items', params={'fields': 'id,name,type', 'limit': 100, 'offset': offset}, retry=True)).json()
            return {'items': [{'id': r['id'], 'name': r['name']} for r in data.get('entries', []) if r.get('type') == 'folder'], 'next_cursor': str(offset + 100) if offset + 100 < data.get('total_count', 0) else None}
        data = (await self.dropbox('files/list_folder/continue', {'cursor': cursor}) if cursor else await self.dropbox('files/list_folder', {'path': parent, 'recursive': False, 'limit': 100})).json()
        return {'items': [{'id': r['id'], 'name': r['name']} for r in data.get('entries', []) if r.get('.tag') == 'folder'], 'next_cursor': data.get('cursor') if data.get('has_more') else None}

    async def find(self, parent, name):
        if self.provider == 'google_drive':
            p, n = parent.replace("'", "\\'"), name.replace("'", "\\'")
            data = (await self.request('GET', 'https://www.googleapis.com/drive/v3/files', params={'q': f"'{p}' in parents and name='{n}' and trashed=false", 'fields': 'files(id,name)', 'pageSize': 2}, retry=True)).json().get('files', [])
            return data[0] if data else None
        if self.provider == 'onedrive':
            url = self.graph(parent) + ':/' + quote(name, safe='')
            try: return (await self.request('GET', url, retry=True)).json()
            except StorageError as error:
                if error.status_code == 404: return None
                raise
        if self.provider == 'box':
            offset = 0
            while True:
                data = (await self.request('GET', self.box('folders', parent) + '/items', params={'fields': 'id,name,type', 'limit': 1000, 'offset': offset}, retry=True)).json()
                found = next((r for r in data.get('entries', []) if r.get('type') == 'file' and r.get('name') == name), None)
                if found: return found
                offset += 1000
                if offset >= data.get('total_count', 0): return None
        path = (await self.folder(parent))['path'] + '/' + name
        try: return (await self.dropbox('files/get_metadata', {'path': path})).json()
        except StorageError as error:
            # Dropbox uses 409 path/not_found rather than HTTP 404.
            if error.status_code in {404, 409}: return None
            raise

    async def ensure_folder(self, parent, name):
        """Called under the connection lock to serialize hierarchy creation."""
        cursor = None
        while True:
            page = await self.folders(parent, cursor)
            matches = sorted((item for item in page['items'] if item['name'] == name), key=lambda item: item['id'])
            if matches:
                return matches[0]['id']
            cursor = page.get('next_cursor')
            if not cursor:
                return (await self.create_folder(parent, name))['id']

    async def upload(self, parent, operation_id, name, mime, content):
        safe_name=re.sub(r'[<>:"/\\|?*\x00-\x1f]','_',name).rstrip(' .') or 'attachment'
        safe_name=safe_name.encode('utf-8')[:220].decode('utf-8','ignore')
        remote_name = operation_id.replace('-', '') + '_' + safe_name
        existing = await self.find(parent, remote_name)
        if existing:
            downloaded = await self.download(existing['id'], len(content))
            if hashlib.sha256(downloaded).digest() != hashlib.sha256(content).digest():
                raise StorageError('remote_conflict', 'Interrupted upload conflicts with different cloud content.', 409)
            return existing
        if self.provider == 'google_drive':
            if len(content)>5_000_000:
                metadata={'name':remote_name,'parents':[parent],'appProperties':{'campus_file_id':operation_id}}
                started=await self.request('POST','https://www.googleapis.com/upload/drive/v3/files',params={'uploadType':'resumable','fields':'id','supportsAllDrives':'true'},headers={'X-Upload-Content-Type':mime,'X-Upload-Content-Length':str(len(content))},json=metadata)
                destination=started.headers.get('location','');parsed=urlsplit(destination)
                if parsed.scheme!='https' or parsed.hostname!='www.googleapis.com' or parsed.port not in {None,443} or parsed.username or parsed.password or not parsed.path.startswith('/upload/drive/v3/files'):
                    raise StorageError('unsafe_upload_destination','Google returned an unexpected upload destination.')
                completed=await self.request('PUT',destination,headers={'Content-Type':mime,'Content-Range':f'bytes 0-{len(content)-1}/{len(content)}'},content=content)
                if completed.status_code!=200 and completed.status_code!=201:
                    raise StorageError('upload_interrupted','Cloud upload is incomplete. Retry the attachment.')
                return completed.json()
            boundary = uuid.uuid4().hex
            metadata = json.dumps({'name': remote_name, 'parents': [parent], 'appProperties': {'campus_file_id': operation_id}}).encode()
            body = (f'--{boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'.encode() + metadata + f'\r\n--{boundary}\r\nContent-Type: {mime}\r\n\r\n'.encode() + content + f'\r\n--{boundary}--\r\n'.encode())
            return (await self.request('POST', 'https://www.googleapis.com/upload/drive/v3/files', params={'uploadType': 'multipart', 'fields': 'id', 'supportsAllDrives': 'true'}, headers={'Content-Type': 'multipart/related; boundary=' + boundary}, content=body)).json()
        if self.provider == 'onedrive':
            return (await self.request('PUT', self.graph(parent) + ':/' + quote(remote_name, safe='') + ':/content', headers={'Content-Type': mime}, content=content)).json()
        if self.provider == 'box':
            data = (await self.request('POST', 'https://upload.box.com/api/2.0/files/content', data={'attributes': json.dumps({'name': remote_name, 'parent': {'id': parent}})}, files={'file': (remote_name, content, mime)})).json()
            return data['entries'][0]
        path = (await self.folder(parent))['path'] + '/' + remote_name
        return (await self.request('POST', 'https://content.dropboxapi.com/2/files/upload', headers={'Content-Type': 'application/octet-stream', 'Dropbox-API-Arg': json.dumps({'path': path, 'mode': 'add', 'autorename': False, 'mute': True, 'strict_conflict': True}, ensure_ascii=True)}, content=content)).json()

    async def download(self, file_id, size):
        if self.provider == 'google_drive':
            return (await self.request('GET', self.drive(file_id), params={'alt': 'media', 'supportsAllDrives': 'true'}, limit=size, retry=True, redirects=True)).content
        if self.provider == 'onedrive':
            return (await self.request('GET', self.graph(file_id) + '/content', limit=size, retry=True, redirects=True)).content
        if self.provider == 'box':
            return (await self.request('GET', self.box('files', file_id) + '/content', limit=size, retry=True, redirects=True)).content
        return (await self.request('POST', 'https://content.dropboxapi.com/2/files/download', headers={'Dropbox-API-Arg': json.dumps({'path': file_id})}, limit=size)).content

    async def trash(self, file_id):
        if self.provider == 'google_drive':
            await self.request('PATCH', self.drive(file_id), params={'supportsAllDrives': 'true'}, json={'trashed': True})
        elif self.provider == 'onedrive': await self.request('DELETE', self.graph(file_id))
        elif self.provider == 'box': await self.request('DELETE', self.box('files', file_id))
        else: await self.dropbox('files/delete_v2', {'path': file_id})

    async def active(self, file_id):
        """Recognize files restored through the provider's own recycle bin."""
        try:
            if self.provider=='google_drive':
                data=(await self.request('GET',self.drive(file_id),params={'fields':'id,trashed','supportsAllDrives':'true'},retry=True)).json()
                return not data.get('trashed',False)
            if self.provider=='onedrive':
                data=(await self.request('GET',self.graph(file_id),params={'$select':'id,deleted'},retry=True)).json()
                return 'deleted' not in data
            if self.provider=='box':
                data=(await self.request('GET',self.box('files',file_id),params={'fields':'id,item_status'},retry=True)).json()
                return data.get('item_status')=='active'
            data=(await self.dropbox('files/get_metadata',{'path':file_id,'include_deleted':True})).json()
            return data.get('.tag')=='file'
        except StorageError as error:
            if error.code in {'remote_missing','remote_conflict'}: return False
            raise

    async def restore(self, row):
        if self.provider == 'google_drive':
            return (await self.request('PATCH', self.drive(row.cloud_file_id), params={'supportsAllDrives': 'true'}, json={'trashed': False})).json()
        if self.provider == 'onedrive':
            try: return (await self.request('POST', self.graph(row.cloud_file_id) + '/restore', json={})).json()
            except StorageError as error:
                if error.code in {'permission_denied','operation_unsupported'}:
                    raise StorageError('restore_unavailable','Restore the file in OneDrive’s recycle bin, then select Restore here to verify and reconnect the file.',409) from None
                raise
        if self.provider == 'box':
            return (await self.request('POST', self.box('files', row.cloud_file_id), json={})).json()
        if not row.cloud_path or not row.provider_revision:
            raise StorageError('restore_unavailable', 'This file has no restorable Dropbox revision.', 409)
        try:
            active = (await self.dropbox('files/get_metadata', {'path': row.cloud_path})).json()
            if active.get('.tag') == 'file':
                raise StorageError('restore_conflict', 'Another file occupies the original path. Restore it through the provider without overwriting.', 409)
        except StorageError as error:
            if error.code not in {'remote_conflict', 'remote_missing'}: raise
        return (await self.dropbox('files/restore', {'path': row.cloud_path, 'rev': row.provider_revision})).json()
