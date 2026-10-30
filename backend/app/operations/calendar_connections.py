"""Explicit one-way publishing to an institution's connected calendar.

No attendees are sent. OAuth consent is bound to its initiating administrator.
Tokens are encrypted at rest and are never returned to the browser.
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
from urllib.parse import urlencode, quote
from typing import Literal

import httpx
from cryptography.fernet import Fernet
from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field
from sqlalchemy import ForeignKey, JSON, String, UniqueConstraint, select
from sqlalchemy.orm import Mapped, mapped_column

from ..core import Base, settings, db
from ..models import Scoped, now
from ..security import require
from .models import CalendarEvent
from .calendar_workspace import utc
from . import service as svc

Provider = Literal['google', 'outlook']
router = APIRouter(prefix='/api/v1/operations/calendar-connections', tags=['Calendar connections'])


class CalendarSync(Scoped, Base):
    __tablename__ = 'calendar_sync_records'
    event_id: Mapped[str] = mapped_column(ForeignKey('calendar_events.id'))
    provider: Mapped[str] = mapped_column(String(20))
    data: Mapped[dict] = mapped_column(JSON, default=dict)
    __table_args__ = (UniqueConstraint('event_id', 'provider'),)


def configuration(provider):
    c = settings()
    prefix = 'calendar_'+provider
    return {'id':getattr(c,prefix+'_client_id'), 'secret':getattr(c,prefix+'_client_secret'),
            'redirect':getattr(c,prefix+'_redirect_uri'),
            'auth':'https://accounts.google.com/o/oauth2/v2/auth' if provider=='google' else 'https://login.microsoftonline.com/common/oauth2/v2.0/authorize',
            'token':'https://oauth2.googleapis.com/token' if provider=='google' else 'https://login.microsoftonline.com/common/oauth2/v2.0/token',
            'scope':'https://www.googleapis.com/auth/calendar.events' if provider=='google' else 'offline_access https://graph.microsoft.com/Calendars.ReadWrite'}


def configured(provider):
    c=configuration(provider)
    return bool(c['id'] and c['secret'] and c['redirect'] and settings().calendar_encryption_key)


def vault_path(name):
    if not re.fullmatch(r'[a-z0-9-]{1,140}',name):raise HTTPException(404,'Connection not found')
    root=Path(settings().calendar_credentials_path)
    root.mkdir(parents=True,exist_ok=True,mode=0o700)
    return root/name


def cipher():
    key=settings().calendar_encryption_key
    if not key:raise HTTPException(503,'Configure CALENDAR_ENCRYPTION_KEY first')
    try:return Fernet(key.get_secret_value().encode())
    except ValueError:raise HTTPException(503,'Calendar encryption key is invalid')


def read(name):
    path=vault_path(name)
    if not path.is_file():return None
    try:return json.loads(cipher().decrypt(path.read_bytes()))
    except HTTPException:raise
    except Exception:raise HTTPException(503,'Cannot read calendar connection; administrator reconnection required') from None


def write(name,data):
    path=vault_path(name)
    temporary=path.with_name(path.name+'-'+uuid.uuid4().hex)
    try:
        with temporary.open('xb') as stream:
            os.chmod(temporary,0o600)
            stream.write(cipher().encrypt(json.dumps(data).encode()))
            stream.flush();os.fsync(stream.fileno())
        os.replace(temporary,path)
    finally:temporary.unlink(missing_ok=True)


async def remote(method,url,**kwargs):
    try:
        async with httpx.AsyncClient(timeout=30,follow_redirects=False) as client:
            response=await client.request(method,url,**kwargs)
    except httpx.HTTPError:raise HTTPException(503,'Calendar provider is unavailable; retry later') from None
    if response.status_code not in {200,201,204,409}:
        raise HTTPException(503,'Calendar provider rejected the request; check consent and connection status')
    return response


@router.get('')
async def status(actor=Depends(require('companies.read')),session=Depends(db)):
    result={}
    for provider in ['google','outlook']:
        connection=read(provider+'-'+actor.institution_id) if configured(provider) else None
        result[provider]={'configured':configured(provider),'connected':bool(connection and connection.get('refresh_token')),
            'mode':'Manual one-way publish; changes in the provider are not imported'}
    return result


@router.post('/{provider}/connect')
async def connect(provider:Provider,actor=Depends(require('admin.write'))):
    if not configured(provider):raise HTTPException(503,'Configure this provider OAuth client, callback URI and calendar encryption on the server first')
    config=configuration(provider)
    state=uuid.uuid4().hex;verifier=secrets.token_urlsafe(48)
    write('state-'+state,{'provider':provider,'actor':actor.id,'institution':actor.institution_id,'expires':time.time()+600,'verifier':verifier})
    challenge=base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b'=').decode()
    params={'client_id':config['id'],'redirect_uri':config['redirect'],'response_type':'code','scope':config['scope'],
            'state':state,'code_challenge':challenge,'code_challenge_method':'S256','prompt':'consent'}
    if provider=='google':params['access_type']='offline'
    return {'attempt':state,'url':config['auth']+'?'+urlencode(params)}


@router.get('/{provider}/callback',response_class=HTMLResponse)
async def callback(provider:Provider,state:str='',code:str='',error:str=''):
    if not re.fullmatch(r'[a-f0-9]{32}',state):raise HTTPException(400,'Invalid OAuth state')
    pending=read('state-'+state)
    if not pending or pending['provider']!=provider or pending['expires']<time.time() or pending.get('received'):
        raise HTTPException(400,'Connection attempt expired or already received')
    if not code and not error:raise HTTPException(400,'Provider did not return an authorization result')
    pending.update({'received':True,'code':code[:4096],'error':bool(error)})
    write('state-'+state,pending)
    return HTMLResponse('<p>Return to Calendar connections and choose Finish connection.</p>',headers={
        'Cache-Control':'no-store','Referrer-Policy':'no-referrer','Content-Security-Policy':"default-src 'none'; frame-ancestors 'none'"})


class Complete(BaseModel):
    attempt:str=Field(pattern=r'^[a-f0-9]{32}$')


@router.post('/{provider}/complete')
async def complete(provider:Provider,data:Complete,actor=Depends(require('admin.write'))):
    config=configuration(provider)
    pending=read('state-'+data.attempt)
    if not pending or pending['provider']!=provider or pending['actor']!=actor.id or pending['institution']!=actor.institution_id or pending['expires']<time.time():
        raise HTTPException(400,'Connection attempt expired or belongs to another administrator')
    if pending.get('error'):raise HTTPException(400,'Calendar consent was declined')
    if not pending.get('code'):raise HTTPException(409,'Finish provider consent first')
    claim=vault_path('claimed-'+data.attempt)
    try:vault_path('state-'+data.attempt).rename(claim)
    except (FileNotFoundError,FileExistsError):raise HTTPException(409,'Connection attempt already completed') from None
    try:
        response=await remote('POST',config['token'],data={'client_id':config['id'],'client_secret':config['secret'].get_secret_value(),
            'grant_type':'authorization_code','code':pending['code'],'redirect_uri':config['redirect'],'code_verifier':pending['verifier']})
        tokens=response.json()
        if not tokens.get('refresh_token'):raise HTTPException(409,'Provider did not grant offline calendar access; reconnect with consent')
        write(provider+'-'+actor.institution_id,{'refresh_token':tokens['refresh_token'],'connected_at':now().isoformat()})
    finally:claim.unlink(missing_ok=True)
    return {'connected':True}


@router.delete('/{provider}')
async def disconnect(provider:Provider,actor=Depends(require('admin.write'))):
    vault_path(provider+'-'+actor.institution_id).unlink(missing_ok=True)
    return {'connected':False,'remote_copies_removed':False}


async def access_token(provider,actor):
    connection=read(provider+'-'+actor.institution_id) if configured(provider) else None
    if not connection:raise HTTPException(409,'Calendar provider is not connected')
    config=configuration(provider)
    response=await remote('POST',config['token'],data={'client_id':config['id'],'client_secret':config['secret'].get_secret_value(),
        'grant_type':'refresh_token','refresh_token':connection['refresh_token'],**({'scope':config['scope']} if provider=='outlook' else {})})
    tokens=response.json()
    if tokens.get('refresh_token'):
        write(provider+'-'+actor.institution_id,{**connection,'refresh_token':tokens['refresh_token']})
    if not tokens.get('access_token'):raise HTTPException(503,'Reconnect the calendar provider')
    return tokens['access_token']


@router.get('/events/{id}')
async def sync_status(id:uuid.UUID,actor=Depends(require('companies.read')),session=Depends(db)):
    event=await svc.get(session,CalendarEvent,str(id),actor)
    rows=(await session.scalars(select(CalendarSync).where(CalendarSync.event_id==event.id,CalendarSync.institution_id==actor.institution_id))).all()
    return {'items':[{'provider':row.provider,**row.data,'outdated':row.data.get('version')!=event.record_version} for row in rows]}


class Publish(BaseModel):
    expected_version:int=Field(ge=1)


@router.post('/{provider}/events/{id}/publish')
async def publish(provider:Provider,id:uuid.UUID,data:Publish,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    await svc.lock_calendar(session,actor)
    event=await svc.get(session,CalendarEvent,str(id),actor)
    if event.record_version!=data.expected_version:raise HTTPException(409,'Event changed; review again before publishing')
    if event.status=='cancelled':raise HTTPException(409,'Cancelled activities cannot be published')
    row=await session.scalar(select(CalendarSync).where(CalendarSync.event_id==event.id,CalendarSync.provider==provider,CalendarSync.institution_id==actor.institution_id))
    token=await access_token(provider,actor)
    headers={'Authorization':'Bearer '+token}
    if provider=='google':
        remote_id=(row.data.get('remote_id') if row else None) or hashlib.sha256((actor.institution_id+event.id).encode()).hexdigest()
        url='https://www.googleapis.com/calendar/v3/calendars/primary/events'
        body={'summary':event.title,'start':{'dateTime':utc(event.starts_at).isoformat()},'end':{'dateTime':utc(event.ends_at).isoformat()},'visibility':'private'}
        if row:
            response=await remote('PATCH',url+'/'+quote(remote_id,safe=''),headers=headers,params={'sendUpdates':'none'},json=body)
        else:
            response=await remote('POST',url,headers=headers,params={'sendUpdates':'none'},json={**body,'id':remote_id})
            if response.status_code==409:
                response=await remote('PATCH',url+'/'+quote(remote_id,safe=''),headers=headers,params={'sendUpdates':'none'},json=body)
    else:
        body={'subject':event.title,'start':{'dateTime':utc(event.starts_at).strftime('%Y-%m-%dT%H:%M:%S'),'timeZone':'UTC'},
              'end':{'dateTime':utc(event.ends_at).strftime('%Y-%m-%dT%H:%M:%S'),'timeZone':'UTC'},'sensitivity':'private','isReminderOn':False}
        url='https://graph.microsoft.com/v1.0/me/events'
        if row:
            remote_id=row.data['remote_id']
            response=await remote('PATCH',url+'/'+quote(remote_id,safe=''),headers=headers,json=body)
        else:
            response=await remote('POST',url,headers=headers,json={**body,'transactionId':str(uuid.uuid5(uuid.NAMESPACE_URL,actor.institution_id+event.id))})
            remote_id=response.json().get('id')
    if not remote_id or response.status_code not in {200,201,204}:raise HTTPException(503,'Calendar publish failed; retry later')
    if not row:
        row=CalendarSync(institution_id=actor.institution_id,event_id=event.id,provider=provider)
        session.add(row)
    row.data={'remote_id':remote_id,'version':event.record_version,'synced_at':now().isoformat(),'status':'published'}
    await session.flush()
    svc.audit(session,request,actor,'provider.publish',row,{'provider':provider,'version':event.record_version})
    await session.commit()
    return {**row.data,'attendee_invitations_sent':False,'mode':'one_way'}
