"""Shared private storage. Call only after authorizing the owning business record."""
import hashlib
import json
import time
import uuid
from pathlib import Path
from urllib.parse import quote
from cryptography.fernet import Fernet, InvalidToken
from fastapi import HTTPException
from fastapi.responses import Response
from sqlalchemy import select, text
from ..core import settings
from ..private_files import private_path
from ..models import now
from .models import Connection, Policy, StoredFile
from .providers import Adapter, StorageError, config, exchange


def sessions():
    from ..database_security import factory
    c = settings()
    return factory(c.auth_database_url or c.database_url)


def seal(value):
    key = settings().storage_encryption_key or settings().google_drive_encryption_key
    if not key: raise StorageError('encryption_configuration', 'Storage encryption is not configured.')
    try: return Fernet(key.get_secret_value().encode()).encrypt(json.dumps(value).encode()).decode()
    except ValueError: raise StorageError('encryption_configuration','The server storage encryption key is invalid.') from None


def unseal(value):
    key = settings().storage_encryption_key or settings().google_drive_encryption_key
    try: return json.loads(Fernet(key.get_secret_value().encode()).decrypt(value.encode()))
    except (InvalidToken, AttributeError, ValueError):
        raise StorageError('encryption_configuration', 'Stored authorization cannot be decrypted. Review the server encryption configuration.') from None


async def adapter(connection_id, institution, force=False):
    async with sessions()() as session:
        row = await session.scalar(select(Connection).where(Connection.id == connection_id, Connection.institution_id == institution).with_for_update())
        if not row or row.state != 'connected':
            raise StorageError('connection_required', 'Ask your placement officer to connect the college storage account in Settings → Files & Storage.')
        if row.client_id != config(row.provider)['client_id']:
            raise StorageError('client_changed', 'The storage OAuth application changed. Restore its configuration or reconnect explicitly.')
        tokens = unseal(row.encrypted_tokens)
        if force or tokens.get('expires_at', 0) <= time.time() + 90:
            try:
                if not tokens.get('refresh_token'): raise StorageError('reconnect_required','Offline authorization is missing. Ask your placement officer to reconnect.')
                updated = await exchange(row.provider, refresh_token=tokens['refresh_token'])
                tokens.update(updated)
                tokens['expires_at'] = time.time() + int(updated.get('expires_in', 3600))
                row.encrypted_tokens = seal(tokens)
                row.last_error = None
                await session.commit()
            except StorageError as error:
                row.last_error = error.code
                await session.commit()
                raise
        return Adapter(row.provider, tokens['access_token'])


async def import_legacy_connection(institution):
    """Import encrypted connection metadata only; never move existing files."""
    from .. import drive_storage as legacy
    if not legacy.vault_path('connection-'+str(institution)).is_file(): return
    async with sessions()() as session:
        if await session.scalar(select(Connection.id).where(Connection.institution_id==institution,Connection.legacy==True)): return
        old=legacy.load('connection-'+str(institution))
        if not old or not old.get('connected_by'): return
        session.add(Connection(institution_id=institution,provider='google_drive',account_id='legacy-'+str(institution),label='Existing college Google Drive',root_id=old['folder'],root_name='Existing college folder',client_id=settings().google_drive_client_id,encrypted_tokens=seal({'refresh_token':old.get('refresh_token'),'expires_at':0}),state='connected' if old.get('enabled') and old.get('refresh_token') else 'disconnected',connected_by=old['connected_by'],legacy=True))
        await session.commit()


async def synchronize_legacy_connection(institution):
    """Honor reconnect/disconnect requests from retained Google-only clients."""
    from .. import drive_storage as legacy
    await import_legacy_connection(institution)
    old=legacy.load('connection-'+str(institution))
    if not old: return
    async with sessions()() as session:
        row=await session.scalar(select(Connection).where(Connection.institution_id==institution,Connection.legacy==True).with_for_update())
        if not row: return
        enabled=bool(old.get('enabled') and old.get('refresh_token'))
        row.state='connected' if enabled else 'disconnected'
        row.encrypted_tokens=seal({'refresh_token':old['refresh_token'],'expires_at':0} if enabled else {})
        row.client_id=settings().google_drive_client_id
        row.last_error=None
        await session.commit()


async def destination(institution, module, required_provider=None):
    await import_legacy_connection(institution)
    async with sessions()() as session:
        policies = (await session.scalars(select(Policy).where(Policy.institution_id == institution, Policy.module.in_([module, '*'])))).all()
        policy = next((p for p in policies if p.module == module), next(iter(policies), None))
        if required_provider and policy and policy.provider != required_provider:
            policy = None
        provider = required_provider or (policy.provider if policy else 'google_drive')
        query = select(Connection).where(Connection.institution_id == institution, Connection.provider == provider, Connection.state == 'connected')
        if policy and policy.connection_id: query = query.where(Connection.id == policy.connection_id)
        connections = (await session.scalars(query)).all()
        if len(connections) != 1:
            raise StorageError('connection_required', 'Ask your placement officer to connect a storage account and select a destination in Settings → Files & Storage.')
        connection = connections[0]
        return connection, policy.folder_id if policy and policy.folder_id is not None else connection.root_id


async def put(content, institution_id, filename, media_type, subdirectory='', **context):
    if subdirectory == 'photos':
        return await _put(content, institution_id, filename, media_type, subdirectory, **context)
    # A transaction-scoped advisory lock survives inner metadata commits and
    # releases even if a worker dies. It serializes retries across API processes.
    async with sessions()() as lock:
        if lock.bind.dialect.name == 'postgresql':
            scope = json.dumps([str(institution_id), context.get('module'), context.get('record_id') or filename])
            lock_id = int.from_bytes(hashlib.sha256(('placement-storage:' + scope).encode()).digest()[:8], 'big', signed=True)
            acquired = await lock.scalar(text('SELECT pg_try_advisory_xact_lock(:key)'), {'key': lock_id})
            if not acquired:
                raise StorageError('upload_busy', 'This record already has a document saving. Retry shortly.')
        return await _put(content, institution_id, filename, media_type, subdirectory, **context)


async def _put(content, institution_id, filename, media_type, subdirectory='', *, module=None, record_type='', record_id=None, uploaded_by=None, document_category=None, student_id=None, company_id=None, offer_id=None, placement_drive_id=None, batch_id=None, operation_token=None):
    # Identity photos are the explicit local-storage exception.
    if subdirectory == 'photos':
        key = uuid.uuid4().hex + '.jpg'
        path = private_path(key, 'photos'); path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        return key
    if not content or len(content) > settings().storage_max_file_bytes:
        raise StorageError('upload_size', 'File is empty or exceeds the configured upload limit.', 422)
    allowed = {'application/pdf','image/jpeg','image/png','text/csv','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/zip','application/octet-stream','text/plain'}
    if media_type not in allowed: raise StorageError('upload_type', 'Unsupported attachment content type.', 422)
    if media_type == 'application/pdf' and not content.startswith(b'%PDF-'):
        raise StorageError('upload_type', 'The attachment is not a PDF.', 422)
    module = module or {'exports':'exports', 'logos':'companies'}.get(subdirectory, 'documents')
    filename = Path(filename.replace('\\','/')).name[:255].replace('\r','').replace('\n','') or 'attachment'
    required_provider = 'google_drive' if document_category in {'resume', 'offer_letter'} else None
    connection, folder = await destination(institution_id, module, required_provider)
    checksum = hashlib.sha256(content).hexdigest()
    operation_key = hashlib.sha256(json.dumps([str(institution_id), connection.id, module, record_type, str(record_id), uploaded_by, document_category, filename, checksum, operation_token]).encode()).hexdigest() if record_id and uploaded_by else None
    async with sessions()() as session:
        # Only explicitly associated failed uploads are eligible for reconciliation.
        row = None
        if operation_key:
            row = await session.scalar(select(StoredFile).where(StoredFile.institution_id == institution_id, StoredFile.operation_key == operation_key).with_for_update())
            if row and row.status == 'ready' and row.deletion_state == 'active':
                return 'cf:' + row.id
        if not row:
            row = StoredFile(id=str(uuid.uuid4()), institution_id=institution_id, provider=connection.provider, connection_id=connection.id, cloud_folder_id=folder, original_filename=filename, mime_type=media_type, size_bytes=len(content), checksum=checksum, module=module, record_type=record_type, record_id=str(record_id) if record_id else None, uploaded_by=uploaded_by, document_category=document_category, student_id=student_id, company_id=company_id, offer_id=offer_id, placement_drive_id=placement_drive_id)
            session.add(row)
        row.operation_key = operation_key
        row.deletion_state = 'active'
        row.status = 'uploading'; row.attempts = (row.attempts or 0) + 1
        await session.commit()
        file_id=row.id
        try:
            api = await adapter(connection.id, institution_id)
            await api.contains(connection.root_id, folder)
            if student_id and document_category:
                # Record IDs, never display names, define ownership paths.
                if document_category == 'offer_letter':
                    if not all((company_id, placement_drive_id, offer_id)):
                        raise StorageError('association_required', 'Offer association is incomplete.', 422)
                    parts = ['Companies', company_id, placement_drive_id, 'Offer Letters', student_id]
                else:
                    category = 'Resumes' if document_category == 'resume' else 'Other Documents' if document_category == 'other' else 'Certificates'
                    parts = ['Students', batch_id or 'Unassigned Batch', student_id, category]
                # Lock the institution's connection across folder lookup/create.
                await session.scalar(select(Connection).where(Connection.id == connection.id, Connection.institution_id == institution_id).with_for_update())
                for part in parts:
                    folder = await api.ensure_folder(folder, str(part))
                row.cloud_folder_id = folder
                await session.commit()
            remote = await api.upload(folder, row.id, filename, media_type, content)
            row.cloud_file_id = remote['id']; row.cloud_path = remote.get('path_lower'); row.provider_revision = remote.get('rev')
            # Persist the remote identifier before verifying bytes, for recovery.
            await session.commit()
            downloaded = await api.download(row.cloud_file_id, row.size_bytes)
            if hashlib.sha256(downloaded).hexdigest() != checksum:
                raise StorageError('checksum_mismatch', 'Cloud content does not match the uploaded file. Retry.', 409)
            row.status = 'ready'; row.error_code = None
            await session.commit()
            return 'cf:' + row.id
        except Exception as error:
            await session.rollback()
            try:
                failed=await session.get(StoredFile,file_id)
                failed.status='failed'; failed.error_code=error.code if isinstance(error,StorageError) else 'upload_failed'
                await session.commit()
            except Exception:
                # The pre-upload operation ID remains the reconciliation key.
                __import__('logging').getLogger('placement.storage').error('Upload status reconciliation deferred')
            if isinstance(error, HTTPException): raise
            raise StorageError('upload_failed', 'Cloud upload failed. Retry; no permanent server copy was created.') from None


def bind(session, key, module, record_type, record_id, uploaded_by, institution_id=None):
    if key and key.startswith('cf:'):
        session.info.setdefault('storage_bindings', []).append((key[3:], module, record_type, str(record_id), uploaded_by, institution_id or getattr(session.info.get('authenticated_actor'),'institution_id',None)))


async def finalize(bindings):
    async with sessions()() as session:
        for file_id, module, record_type, record_id, actor_id, institution in bindings:
            row = await session.get(StoredFile, file_id)
            if row and institution and str(row.institution_id)==str(institution):
                row.module = module or row.module; row.record_type = record_type; row.record_id = record_id; row.uploaded_by = actor_id or row.uploaded_by
        await session.commit()


async def registered(session, key, institution, subdirectory=''):
    query = select(StoredFile).where(StoredFile.institution_id == institution)
    if key.startswith('cf:'):
        try: identifier = str(uuid.UUID(key[3:]))
        except ValueError: raise HTTPException(404, 'File unavailable')
        query = query.where(StoredFile.id == identifier)
    else: query = query.where(StoredFile.legacy_key == key, StoredFile.legacy_subdirectory == subdirectory)
    return await session.scalar(query)


async def read(key, institution_id, subdirectory=''):
    async with sessions()() as session:
        row = await registered(session, key, institution_id, subdirectory)
    if row:
        if row.deletion_state != 'active' or row.status != 'ready': raise HTTPException(404, 'File unavailable')
        api = await adapter(row.connection_id, institution_id)
        try:
            content = await api.download(row.cloud_file_id, row.size_bytes)
        except StorageError as error:
            if error.code != 'reconnect_required': raise
            api = await adapter(row.connection_id,institution_id,force=True)
            content = await api.download(row.cloud_file_id,row.size_bytes)
        if len(content) != row.size_bytes or hashlib.sha256(content).hexdigest() != row.checksum:
            raise StorageError('checksum_mismatch', 'Stored file integrity check failed.', 409)
        return content
    if key.startswith('cf:'): raise HTTPException(404, 'File unavailable')
    # Legacy references are resolved only after existing business-record authorization.
    if key.startswith('gd:'):
        from .. import drive_storage as legacy
        await import_legacy_connection(institution_id)
        async with sessions()() as session:
            connection=await session.scalar(select(Connection).where(Connection.institution_id==institution_id,Connection.legacy==True))
        if connection:
            if not __import__('re').fullmatch(r'gd:[a-f0-9]{32}',key): raise HTTPException(404,'File unavailable')
            metadata=legacy.load('object-'+key[3:])
            if not metadata or metadata['institution']!=str(institution_id): raise HTTPException(404,'File unavailable')
            api=await adapter(connection.id,institution_id)
            content=await api.download(metadata['file'],metadata['size'])
            if hashlib.sha256(content).hexdigest()!=metadata['checksum']: raise StorageError('checksum_mismatch','Stored file integrity check failed.',409)
            return content
    from ..drive_storage import read as legacy_read
    # Older intake photos used the storage root; final identity photos used
    # photos/. Both remain behind the same authorized business-record endpoint.
    if subdirectory=='photos' and not key.startswith('gd:') and not private_path(key,'photos').is_file() and private_path(key).is_file():
        return await legacy_read(key,institution_id,'')
    return await legacy_read(key, institution_id, subdirectory)


async def remove(key, institution_id, subdirectory=''):
    if not key.startswith('cf:'):
        # Preserve existing server files and historical references.
        return
    async with sessions()() as session:
        row=await registered(session,key,institution_id)
    if not row or row.deletion_state=='deleted': return
    if row.cloud_file_id:
        api=await adapter(row.connection_id,institution_id)
        if await api.active(row.cloud_file_id): await api.trash(row.cloud_file_id)
    async with sessions()() as session:
        current=await registered(session,key,institution_id)
        current.deletion_state='deleted';current.deleted_at=now()
        await session.commit()


async def restore(key, institution):
    async with sessions()() as session:
        row=await registered(session,key,institution)
    if not row: raise HTTPException(404,'File unavailable')
    if row.deletion_state=='active': return
    if not row.cloud_file_id: raise StorageError('restore_unavailable','This upload did not create a restorable cloud file.',409)
    api=await adapter(row.connection_id,institution)
    remote=await api.restore(row) if not await api.active(row.cloud_file_id) else {}
    file_id=remote.get('id',row.cloud_file_id)
    content=await api.download(file_id,row.size_bytes)
    if len(content)!=row.size_bytes or hashlib.sha256(content).hexdigest()!=row.checksum:
        raise StorageError('checksum_mismatch','Restored content failed its integrity check.',409)
    async with sessions()() as session:
        current=await registered(session,key,institution)
        current.cloud_file_id=file_id;current.deletion_state='active';current.deleted_at=None
        await session.commit()


async def file_response(key, institution_id, filename=None, media_type='application/octet-stream', subdirectory='', **kwargs):
    content = await read(key, institution_id, subdirectory)
    if key.startswith('cf:'):
        async with sessions()() as session:
            metadata = await registered(session, key, institution_id)
            if metadata:
                filename, media_type = metadata.original_filename, metadata.mime_type
    if kwargs.get('preview'):
        # Render a bounded text/image preview inside the authenticated app; no
        # Drive URL, public permission, or third-party document viewer is used.
        import io
        from fastapi.responses import JSONResponse
        if media_type in {'image/png', 'image/jpeg'}:
            import base64
            return JSONResponse({'filename': filename, 'image_base64': base64.b64encode(content).decode()}, headers={'Cache-Control': 'no-store'})
        try:
            if content.startswith(b'%PDF-'):
                from pypdf import PdfReader
                result = '\n'.join((page.extract_text() or '')[:10000] for page in list(PdfReader(io.BytesIO(content)).pages)[:30])
            elif media_type == 'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
                from zipfile import ZipFile
                from defusedxml.ElementTree import fromstring
                with ZipFile(io.BytesIO(content)) as archive:
                    result = ' '.join(fromstring(archive.read('word/document.xml')).itertext())
            else:
                raise ValueError()
        except Exception:
            raise HTTPException(422, 'Preview unavailable. Download the document to view it.') from None
        return JSONResponse({'filename': filename, 'text': result[:100000] or 'No extractable text. Download the original to view scanned pages.'}, headers={'Cache-Control': 'no-store'})
    headers = {'Cache-Control':'no-store', 'X-Content-Type-Options':'nosniff', 'Content-Security-Policy':"sandbox; default-src 'none'"}
    if filename: headers['Content-Disposition'] = "attachment; filename*=UTF-8''" + quote(filename, safe='')
    return Response(content, media_type=media_type, headers=headers)

async def generated(response, actor, module, record_id=None):
    """Register generated business output while keeping its existing response URL."""
    import re
    if hasattr(response, 'body'):
        content = response.body
    else:
        chunks = []; size = 0
        async for chunk in response.body_iterator:
            chunk = chunk.encode() if isinstance(chunk, str) else chunk
            size += len(chunk)
            if size > settings().storage_max_file_bytes: raise StorageError('upload_size', 'Export exceeds the storage upload limit.', 413)
            chunks.append(chunk)
        content = b''.join(chunks)
    disposition = response.headers.get('content-disposition', '')
    match = re.search(r'filename=["\']?([^"\';]+)', disposition)
    filename = match.group(1) if match else 'export'
    key = await put(content, actor.institution_id, filename, response.media_type, module=module, record_type='generated_export', record_id=record_id or str(uuid.uuid5(uuid.NAMESPACE_URL,actor.institution_id+module+filename+hashlib.sha256(content).hexdigest())), uploaded_by=actor.id)
    headers = dict(response.headers); headers.pop('content-length', None)
    headers.update({'X-File-ID':key[3:], 'Cache-Control':'no-store','X-Content-Type-Options':'nosniff'})
    return Response(content, media_type=response.media_type, headers=headers)
