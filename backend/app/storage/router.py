"""College officer storage administration; credentials never enter API responses."""
import base64
import hashlib
import secrets
import time
import uuid
from datetime import timedelta, timezone
from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field
from sqlalchemy import select
from ..core import db
from ..security import require, permissions
from ..student360.service import role_names
from ..models import now, Audit
from .models import Connection, Policy, OAuthAttempt, StoredFile
from . import service as svc
from .providers import PROVIDERS, LABELS, StorageError, configured, config, authorization_url, exchange, Adapter

router = APIRouter(prefix='/api/v1/storage', tags=['College files and storage'])
MODULES = ('documents','student_intake','companies','drives','offers','exports','reports','crm','matching','pool','communications')

async def officer(actor=Depends(require('admin.write')), session=Depends(db)):
    roles = await role_names(session, actor)
    if 'officer' not in roles or 'student' in roles:
        raise HTTPException(403, 'Only college placement officers may manage storage accounts')
    return actor

async def connection(session, identifier, actor):
    try: identifier=str(uuid.UUID(identifier))
    except ValueError: raise HTTPException(404, 'Connection unavailable')
    row = await session.scalar(select(Connection).where(Connection.id == identifier, Connection.institution_id == actor.institution_id))
    if not row: raise HTTPException(404, 'Connection unavailable')
    return row

@router.get('/settings')
async def settings(actor=Depends(officer)):
    await svc.import_legacy_connection(actor.institution_id)
    async with svc.sessions()() as session:
        connections = (await session.scalars(select(Connection).where(Connection.institution_id == actor.institution_id))).all()
        policies = (await session.scalars(select(Policy).where(Policy.institution_id == actor.institution_id))).all()
        default = next((p for p in policies if p.module == '*'), None)
        def policy(p): return {'module':p.module,'provider':p.provider,'connection_id':p.connection_id,'folder_id':p.folder_id,'folder_name':p.folder_name}
        return {'providers':[{'id':p,'name':LABELS[p],'configured':bool(configured(p))} for p in PROVIDERS],
            'connections':[{'id':c.id,'provider':c.provider,'label':c.label,'root_id':c.root_id,'root_name':c.root_name,'state':c.state,'last_error':c.last_error} for c in connections],
            'default':policy(default) if default else {'module':'*','provider':'google_drive','connection_id':None,'folder_id':None,'folder_name':None},
            'overrides':[policy(p) for p in policies if p.module != '*'], 'modules':list(MODULES)}

@router.post('/providers/{provider}/connect')
async def connect(provider: str, actor=Depends(officer)):
    if not configured(provider): raise StorageError('oauth_configuration', 'Configure the provider OAuth application in the server environment, then restart the local API.')
    state = secrets.token_urlsafe(48); verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b'=').decode()
    async with svc.sessions()() as session:
        attempt = OAuthAttempt(institution_id=actor.institution_id, provider=provider, actor_id=actor.id, state_digest=hashlib.sha256(state.encode()).hexdigest(), encrypted_payload=svc.seal({'verifier':verifier,'client_id':config(provider)['client_id']}), expires_at=now()+timedelta(minutes=10))
        session.add(attempt); await session.commit()
        return {'attempt_id':attempt.id,'url':authorization_url(provider,state,challenge)}

@router.get('/providers/{provider}/callback', response_class=HTMLResponse)
async def callback(provider: str, state: str = '', code: str = '', error: str = ''):
    async with svc.sessions()() as session:
        attempt = await session.scalar(select(OAuthAttempt).where(OAuthAttempt.state_digest == hashlib.sha256(state.encode()).hexdigest()).with_for_update())
        if not attempt or attempt.provider != provider or attempt.completed or attempt.received or attempt.expires_at.replace(tzinfo=timezone.utc) < now():
            raise HTTPException(400, 'Authorization attempt is unavailable or expired')
        if error or not code: raise HTTPException(400, 'Provider authorization was declined. Start a new connection from Settings.')
        payload = svc.unseal(attempt.encrypted_payload); payload['code'] = code
        attempt.encrypted_payload = svc.seal(payload); attempt.received = True
        await session.commit()
    return HTMLResponse('<!doctype html><title>Storage authorization</title><p>Authorization received. Return to Files &amp; Storage and select Finish connection.</p>', headers={'Cache-Control':'no-store','Referrer-Policy':'no-referrer','Content-Security-Policy':"default-src 'none'; frame-ancestors 'none'"})

class Complete(BaseModel):
    attempt_id: str

@router.post('/providers/{provider}/complete')
async def complete(provider: str, data: Complete, actor=Depends(officer)):
    try: data.attempt_id=str(uuid.UUID(data.attempt_id))
    except ValueError: raise HTTPException(400, 'Authorization attempt unavailable')
    async with svc.sessions()() as session:
        attempt = await session.scalar(select(OAuthAttempt).where(OAuthAttempt.id == data.attempt_id, OAuthAttempt.institution_id == actor.institution_id, OAuthAttempt.actor_id == actor.id, OAuthAttempt.provider == provider).with_for_update())
        if not attempt or attempt.completed or attempt.expires_at.replace(tzinfo=timezone.utc) < now(): raise HTTPException(400, 'Authorization attempt expired. Reconnect.')
        if not attempt.received: raise HTTPException(409, 'Complete provider sign-in before finishing the connection')
        payload = svc.unseal(attempt.encrypted_payload)
        if payload['client_id'] != config(provider)['client_id']: raise HTTPException(409, 'OAuth configuration changed. Start a new connection.')
        if 'tokens' not in payload:
            tokens = await exchange(provider, code=payload['code'], verifier=payload['verifier'])
            tokens['expires_at'] = time.time()+int(tokens.get('expires_in',3600))
            payload = {'client_id':payload['client_id'], 'tokens':tokens}
            attempt.encrypted_payload = svc.seal(payload)
            await session.commit()
        tokens = payload['tokens']; api = Adapter(provider,tokens['access_token'])
        account, label, root = await api.identity(tokens)
        existing = await session.scalar(select(Connection).where(Connection.institution_id == actor.institution_id, Connection.provider == provider, Connection.account_id == account))
        if not existing and provider=='google_drive':
            existing=await session.scalar(select(Connection).where(Connection.institution_id==actor.institution_id,Connection.legacy==True))
            if existing:
                await api.folder(existing.root_id)
                existing.account_id=account
        if not existing:
            # Each college gets its own private application destination. Reconnect
            # keeps the existing root; configuration never moves existing files.
            folder = await api.create_folder(root, 'PlacementOfficer-' + actor.institution_id)
            root = folder['id']
            existing = Connection(institution_id=actor.institution_id,provider=provider,account_id=account,label=label,root_id=root,root_name='College attachments',client_id=config(provider)['client_id'],encrypted_tokens=svc.seal(tokens),connected_by=actor.id)
            session.add(existing)
        else:
            await api.folder(existing.root_id)
            existing.encrypted_tokens=svc.seal(tokens); existing.client_id=config(provider)['client_id']; existing.state='connected'; existing.last_error=None; existing.connected_by=actor.id
        attempt.completed=True; attempt.encrypted_payload=svc.seal({})
        await session.commit()
        return {'ok':True,'connection_id':existing.id}

@router.post('/connections/{identifier}/disconnect')
async def disconnect(identifier: str, actor=Depends(officer)):
    async with svc.sessions()() as session:
        row=await connection(session,identifier,actor)
        row.state='disconnected'; row.encrypted_tokens=svc.seal({})
        await session.commit()
        return {'ok':True}

class Routing(BaseModel):
    provider: str
    connection_id: str
    folder_id: str | None = Field(default=None, max_length=300)

@router.put('/routing/{module}')
async def routing(module: str, data: Routing, actor=Depends(officer)):
    if module not in (*MODULES,'*'): raise HTTPException(422,'Unknown module')
    if module == 'offers' and data.provider != 'google_drive':
        raise HTTPException(422, 'Offer letters must use the placement officer’s Google Drive account')
    async with svc.sessions()() as session:
        row=await connection(session,data.connection_id,actor)
        if row.provider != data.provider or row.state != 'connected': raise HTTPException(422,'Choose a connected account for this provider')
        api=await svc.adapter(row.id,actor.institution_id)
        folder=data.folder_id if data.folder_id is not None else row.root_id
        await api.contains(row.root_id,folder)
        metadata=await api.folder(folder)
        policy=await session.scalar(select(Policy).where(Policy.institution_id==actor.institution_id,Policy.module==module))
        if not policy: policy=Policy(institution_id=actor.institution_id,module=module,updated_by=actor.id); session.add(policy)
        policy.provider=row.provider; policy.connection_id=row.id; policy.folder_id=folder; policy.folder_name=metadata['name']; policy.updated_by=actor.id
        await session.commit()
        return {'ok':True}

@router.delete('/routing/{module}')
async def reset_routing(module: str, actor=Depends(officer)):
    async with svc.sessions()() as session:
        row=await session.scalar(select(Policy).where(Policy.institution_id==actor.institution_id,Policy.module==module))
        if row: await session.delete(row); await session.commit()
        return {'ok':True}

@router.get('/connections/{identifier}/folders')
async def folders(identifier: str, parent: str | None=None, cursor: str | None=None, actor=Depends(officer)):
    async with svc.sessions()() as session: row=await connection(session,identifier,actor)
    api=await svc.adapter(row.id,actor.institution_id); parent=parent if parent is not None else row.root_id
    await api.contains(row.root_id,parent)
    raw_cursor=None
    if cursor:
        try: page=svc.unseal(cursor)
        except StorageError: raise HTTPException(422,'Folder page expired or unavailable') from None
        if page.get('institution')!=actor.institution_id or page.get('connection')!=row.id or page.get('parent')!=parent or page.get('expires',0)<time.time():
            raise HTTPException(422,'Folder page belongs to another destination or has expired')
        raw_cursor=page.get('cursor')
    result=await api.folders(parent,raw_cursor)
    if result.get('next_cursor'):
        result['next_cursor']=svc.seal({'institution':actor.institution_id,'connection':row.id,'parent':parent,'expires':time.time()+900,'cursor':result['next_cursor']})
    return result

class Folder(BaseModel):
    parent: str | None=None
    name: str=Field(min_length=1,max_length=150,pattern=r'^[^/\\\x00-\x1f]+$')

@router.post('/connections/{identifier}/folders')
async def create_folder(identifier: str, data: Folder, actor=Depends(officer)):
    if data.name.strip() in {'','.','..'} or len(data.name.encode('utf-8'))>200: raise HTTPException(422,'Choose a valid folder name of at most 200 UTF-8 bytes')
    async with svc.sessions()() as session: row=await connection(session,identifier,actor)
    api=await svc.adapter(row.id,actor.institution_id); parent=data.parent if data.parent is not None else row.root_id
    await api.contains(row.root_id,parent)
    return await api.create_folder(parent,data.name)

@router.get('/files')
async def files(actor=Depends(officer), limit: int=100):
    async with svc.sessions()() as session:
        rows=(await session.scalars(select(StoredFile).where(StoredFile.institution_id==actor.institution_id).order_by(StoredFile.created_at.desc()).limit(min(max(limit,1),200)))).all()
        return [{'id':r.id,'provider':r.provider,'filename':r.original_filename,'mime_type':r.mime_type,'size':r.size_bytes,'checksum':r.checksum,'module':r.module,'record_type':r.record_type,'record_id':r.record_id,'uploaded_by':r.uploaded_by,'status':r.status,'deletion_state':r.deletion_state,'error_code':r.error_code,'created_at':r.created_at} for r in rows]

async def file_action(identifier,actor,session):
    async with svc.sessions()() as registry:
        row=await svc.registered(registry,'cf:'+identifier,actor.institution_id)
        if not row: raise HTTPException(404,'File unavailable')
        permission={'documents':'students.read','student_intake':'students.read','companies':'companies.read','drives':'companies.read','offers':'admin.write','exports':'reports.read','reports':'reports.read','crm':'companies.read','matching':'companies.read','pool':'companies.read'}.get(row.module,'admin.write')
        if permission not in await permissions(session,actor): raise HTTPException(403,'Module access is required to manage this file')
        return row


@router.post('/files/{identifier}/trash')
async def trash(identifier: str, data: dict, request: Request, actor=Depends(officer), session=Depends(db)):
    if data.get('confirmed') is not True: raise HTTPException(422, 'Confirm document deletion')
    await file_action(identifier,actor,session)
    await svc.remove('cf:'+identifier,actor.institution_id)
    session.add(Audit(institution_id=actor.institution_id, actor_id=actor.id, action='document.delete', entity='stored_files', entity_id=identifier, correlation_id=request.state.correlation_id, summary={'retained_metadata':True}))
    await session.commit()
    return {'ok':True}


@router.post('/files/{identifier}/restore')
async def restore(identifier: str, actor=Depends(officer), session=Depends(db)):
    await file_action(identifier,actor,session)
    await svc.restore('cf:'+identifier,actor.institution_id)
    return {'ok':True}
