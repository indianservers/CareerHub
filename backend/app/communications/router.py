from datetime import datetime
from typing import Literal
from uuid import UUID
from fastapi import APIRouter,Depends,HTTPException,Query,Request
from pydantic import BaseModel,ConfigDict,Field
from sqlalchemy import select,func
from ..core import db
from ..models import Student,now
from ..security import current,require,permissions
from ..operations import service as ops
from .models import *
from . import service as svc
router=APIRouter(prefix='/api/v1/communications',tags=['Communications and notification inbox'])
class Strict(BaseModel):model_config=ConfigDict(extra='forbid')
class MessageInput(Strict):
    template_id:UUID
    channel:Literal['email','whatsapp','in_app']
    audience:dict
    variables:dict[str,str]=Field(default_factory=dict,max_length=6)
    priority:Literal['normal','high']='normal'
    idempotency_key:str=Field(min_length=8,max_length=100)
    review_token:UUID|None=None
    scheduled_at:datetime|None=None
class TemplateInput(Strict):
    key:str=Field(min_length=1,max_length=80,pattern=r'^[a-z0-9_]+$')
    name:str=Field(min_length=1,max_length=160)
    channel:Literal['email','whatsapp','in_app']
    subject:str=Field(min_length=1,max_length=200)
    body:str=Field(min_length=1,max_length=10000)
    provider_template:str|None=Field(default=None,max_length=160)
    language:str=Field(default='en',max_length=15)
    approved:bool=False
class ConsentInput(Strict):
    student_id:UUID|None=None
    channel:Literal['email','whatsapp']
    allowed:bool
    source:str=Field(min_length=3,max_length=200)
class ConfigurationInput(Strict):
    channel:Literal['email','whatsapp']
    mode:Literal['local','external']='local'
    sender:str=Field(default='',max_length=254)
    enabled:bool=True
    expected_version:int|None=None
class DraftDispatchInput(Strict):
    template_id:UUID|None=None

@router.post('/from-draft/{id}/queue-local',status_code=202)
async def dispatch_draft(id:UUID,data:DraftDispatchInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    from ..lifecycle.models import CommunicationDraft
    row=await ops.get(session,CommunicationDraft,str(id),actor,True)
    key='legacy-draft-'+row.id
    existing=await session.scalar(select(MessageBatch).where(MessageBatch.institution_id==actor.institution_id,MessageBatch.idempotency_key==key))
    if row.status=='queued_local'and existing:return {'id':existing.id,'status':existing.status,'mode':'local','delivered':False}
    if row.status!='ready'or not row.approved_by:raise HTTPException(409,'Officer approval is required before local dispatch')
    if len(row.student_ids)>2000:raise HTTPException(422,'Split this draft into batches of at most 2000 recipients')
    if data.template_id:
        template=await ops.get(session,MessageTemplate,str(data.template_id),actor)
        if template.channel!=row.channel:raise HTTPException(422,'Template channel mismatch')
    elif row.channel=='whatsapp':raise HTTPException(409,'Choose a recorded approved WhatsApp provider template')
    if data.template_id:
        batch=await svc.create_batch(session,actor,{'template_id':template.id,'channel':row.channel,'audience':{'kind':'individual','student_ids':row.student_ids},'idempotency_key':key})
    else:
        import hashlib,json
        if row.channel not in {'email','in_app'}:raise HTTPException(422,'Unsupported local draft channel')
        students=await svc.audience(session,actor,{'kind':'individual','student_ids':row.student_ids})
        if not students:raise HTTPException(422,'No authorized recipients match')
        fingerprint=hashlib.sha256(json.dumps({'draft_id':row.id,'subject':row.subject,'body':row.body,'ids':sorted(s.id for s in students)},sort_keys=True).encode()).hexdigest()
        batch=MessageBatch(institution_id=actor.institution_id,actor_id=actor.id,idempotency_key=key,fingerprint=fingerprint,channel=row.channel,audience={'kind':'individual','student_ids':row.student_ids});session.add(batch);await session.flush()
        for student in students:session.add(MessageDelivery(institution_id=actor.institution_id,batch_id=batch.id,student_id=student.id,user_id=student.user_id,channel=row.channel,subject=row.subject,body=row.body))
    row.status='queued_local';ops.audit(session,request,actor,'communication.draft_dispatch_local',row,{'batch_id':batch.id,'recipients':len(row.student_ids)});await session.commit()
    return {'id':batch.id,'status':batch.status,'mode':'local','delivered':False}

@router.get('/configuration')
async def configuration(actor=Depends(require('companies.read')),session=Depends(db)):
    rows=(await session.scalars(select(ChannelConfiguration).where(ChannelConfiguration.institution_id==actor.institution_id))).all()
    return {'items':[ops.raw(r)for r in rows],'external_delivery_enabled':__import__('backend.app.core',fromlist=['settings']).settings().external_delivery_enabled,'mode':'configured','description':'Local preview/outbox only. No email or WhatsApp delivery is claimed. Provider secrets must never be entered into this screen.'}

@router.post('/configuration')
async def save_configuration(data:ConfigurationInput,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    from ..core import settings
    if data.mode=='external' and not settings().external_delivery_enabled:raise HTTPException(409,'External delivery must first be configured by the deployment administrator')
    row=await session.scalar(select(ChannelConfiguration).where(ChannelConfiguration.institution_id==actor.institution_id,ChannelConfiguration.channel==data.channel).with_for_update())
    if row:await ops.version(session,row,data.expected_version)
    else:row=ChannelConfiguration(institution_id=actor.institution_id,channel=data.channel,record_version=1);session.add(row)
    row.mode=data.mode;row.sender=data.sender;row.enabled=data.enabled
    await session.flush();ops.audit(session,request,actor,'communication.configuration',row);await session.commit();return ops.raw(row)

@router.get('/templates')
async def templates(actor=Depends(require('companies.read')),session=Depends(db)):
    return {'items':[ops.raw(r)for r in await svc.templates(session,actor)],'variables':sorted(svc.VARIABLES)}

@router.post('/templates/initialize')
async def initialize(request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    existing={(r.key,r.channel)for r in await svc.templates(session,actor)}
    for key,name,subject,body in svc.DEFAULTS:
        for channel in ['email','whatsapp','in_app']:
            if (key,channel)not in existing:session.add(MessageTemplate(institution_id=actor.institution_id,key=key,name=name,channel=channel,subject=subject,body=body,approved=channel!='whatsapp'))
    await session.commit();return {'items':[ops.raw(r)for r in await svc.templates(session,actor)]}

@router.post('/templates',status_code=201)
async def template(data:TemplateInput,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    svc.validate_template(data.subject);svc.validate_template(data.body)
    if data.channel=='whatsapp'and data.approved and not data.provider_template:raise HTTPException(422,'Record the official approved provider template name')
    row=MessageTemplate(institution_id=actor.institution_id,**data.model_dump());session.add(row);await session.flush();ops.audit(session,request,actor,'communication.template',row);await session.commit();return ops.raw(row)

@router.post('/audience-preview')
async def preview(data:MessageInput,actor=Depends(require('companies.write')),session=Depends(db)):
    template=await session.get(MessageTemplate,str(data.template_id))
    if not template or template.institution_id!=actor.institution_id:raise HTTPException(404,'Template not found')
    if template.channel!=data.channel:raise HTTPException(422,'Template channel mismatch')
    if set(data.variables)-svc.VARIABLES or any(len(v)>500 for v in data.variables.values()):raise HTTPException(422,'Invalid template variable')
    rows=await svc.audience(session,actor,data.audience)
    visible_names=await svc.names_visible(session,actor)
    from ..grids.models import GridToken
    from datetime import timedelta
    import hashlib,json
    fingerprint=hashlib.sha256(json.dumps(data.model_dump(mode='json',exclude={'review_token'}),sort_keys=True).encode()).hexdigest()
    review=GridToken(institution_id=actor.institution_id,user_id=actor.id,module='communications',kind='message_review',payload={'ids':sorted(r.id for r in rows),'template_version':template.record_version},fingerprint=fingerprint,expires_at=now()+timedelta(minutes=5));session.add(review);await session.commit()
    return {'count':len(rows),'mode':'local_preview','review_token':review.id,'items':[{'student_id':r.id,'student_name':r.full_name if visible_names else'Restricted student','subject':svc.render(template.subject,{**data.variables,'student_name':r.full_name if visible_names else'Restricted student'}),'body':svc.render(template.body,{**data.variables,'student_name':r.full_name if visible_names else'Restricted student'})}for r in rows[:5]]}

@router.put('/templates/{id}')
async def edit_template(id:UUID,data:TemplateInput,request:Request,expected_version:int=Query(...,ge=1),actor=Depends(require('admin.write')),session=Depends(db)):
    svc.validate_template(data.subject);svc.validate_template(data.body)
    if data.channel=='whatsapp'and data.approved and not data.provider_template:raise HTTPException(422,'Record the official approved provider template name')
    row=await ops.get(session,MessageTemplate,str(id),actor,True);await ops.version(session,row,expected_version)
    for key,value in data.model_dump().items():setattr(row,key,value)
    ops.audit(session,request,actor,'communication.template_edit',row);await session.commit();return ops.raw(row)

@router.post('/batches',status_code=202)
async def batch(data:MessageInput,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    if set(data.variables)-svc.VARIABLES or any(len(v)>500 for v in data.variables.values()):raise HTTPException(422,'Invalid template variable')
    row=await svc.create_batch(session,actor,data.model_dump(mode='json'));ops.audit(session,request,actor,'communication.queue_local',row);await session.commit();return ops.raw(row)

@router.get('/history')
async def history(page:int=Query(1,ge=1),actor=Depends(require('companies.read')),session=Depends(db)):
    query=select(MessageDelivery).where(MessageDelivery.institution_id==actor.institution_id,MessageDelivery.outreach_draft_id.is_(None),MessageDelivery.alert_id.is_(None))
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    rows=(await session.scalars(query.order_by(MessageDelivery.created_at.desc()).offset((page-1)*50).limit(50))).all()
    visible_names=await svc.names_visible(session,actor)
    return {'items':[ops.raw(r)if visible_names else{**ops.raw(r),'subject':'Restricted message','body':'Message content is restricted by student confidentiality policy.'}for r in rows],'total':total,'page':page,'mode':'local'}

@router.post('/consent')
async def consent(data:ConsentInput,request:Request,actor=Depends(current),session=Depends(db)):
    staff='admin.write'in await permissions(session,actor)
    student=await session.get(Student,str(data.student_id))if data.student_id else await session.scalar(select(Student).where(Student.user_id==actor.id,Student.institution_id==actor.institution_id))
    if not student or student.institution_id!=actor.institution_id or not staff and student.user_id!=actor.id:raise HTTPException(404,'Student not found')
    row=await session.scalar(select(CommunicationConsent).where(CommunicationConsent.student_id==student.id,CommunicationConsent.channel==data.channel).with_for_update())
    if not row:row=CommunicationConsent(institution_id=actor.institution_id,student_id=student.id,channel=data.channel);session.add(row)
    row.allowed=data.allowed;row.source=data.source;row.changed_by=actor.id
    await session.flush();ops.audit(session,request,actor,'communication.consent',row,{'channel':data.channel,'allowed':data.allowed});await session.commit();return ops.raw(row)

@router.get('/inbox')
async def inbox(page:int=Query(1,ge=1),actor=Depends(current),session=Depends(db)):
    query=select(MessageDelivery).where(MessageDelivery.institution_id==actor.institution_id,MessageDelivery.user_id==actor.id,MessageDelivery.channel=='in_app',MessageDelivery.status=='available')
    if 'companies.read' not in await permissions(session,actor):query=query.where(MessageDelivery.alert_id.is_(None))
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    unread=await session.scalar(select(func.count()).select_from(query.where(MessageDelivery.read_at.is_(None)).subquery()))
    rows=(await session.scalars(query.order_by(MessageDelivery.created_at.desc()).offset((page-1)*50).limit(50))).all()
    return {'items':[ops.raw(r)for r in rows],'total':total,'unread':unread}

@router.post('/inbox/{id}/read')
async def read(id:UUID,actor=Depends(current),session=Depends(db)):
    row=await session.get(MessageDelivery,str(id))
    if not row or row.institution_id!=actor.institution_id or row.user_id!=actor.id or row.channel!='in_app':raise HTTPException(404,'Notification not found')
    if row.alert_id and 'companies.read' not in await permissions(session,actor):raise HTTPException(404,'Notification not found')
    row.read_at=now()
    if row.alert_id:
        from ..outreach.models import Alert
        alert=await session.get(Alert,row.alert_id)
        if alert and alert.user_id==actor.id and alert.institution_id==actor.institution_id:alert.read_at=row.read_at
    await session.commit();return {'read':True}

@router.post('/deliveries/{id}/retry')
async def retry(id:UUID,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await ops.get(session,MessageDelivery,str(id),actor,True)
    if row.outreach_draft_id and 'outreach.send' not in await permissions(session,actor):raise HTTPException(403,'Outreach sending permission required')
    if row.status!='failed' or row.attempts>=3:raise HTTPException(409,'Only failed messages below the retry limit may be retried')
    if row.provider_id:raise HTTPException(409,'Provider reconciliation is required; external retry is disabled in local mode')
    from datetime import timedelta
    row.status='queued';row.next_attempt_at=now()+timedelta(seconds=30*2**row.attempts);await session.commit();return ops.raw(row)

@router.get('/webhooks/whatsapp')
async def verify_webhook(request:Request):
    import os,hmac
    from fastapi.responses import PlainTextResponse
    from .providers import provider_secret
    token=provider_secret('WHATSAPP_VERIFY_TOKEN')
    if not token:raise HTTPException(503,'WhatsApp callbacks are not configured')
    if request.query_params.get('hub.mode')!='subscribe'or not hmac.compare_digest(request.query_params.get('hub.verify_token',''),token):raise HTTPException(403,'Callback verification failed')
    return PlainTextResponse(request.query_params.get('hub.challenge',''))

@router.post('/webhooks/whatsapp')
async def callback(request:Request,session=Depends(db)):
    import os,hmac,hashlib,json
    from .providers import provider_secret
    secret=provider_secret('WHATSAPP_APP_SECRET')
    if not secret:raise HTTPException(503,'WhatsApp callbacks are not configured')
    raw=bytearray()
    async for chunk in request.stream():
        raw.extend(chunk)
        if len(raw)>262144:raise HTTPException(413,'Callback too large')
    raw=bytes(raw)
    expected='sha256='+hmac.new(secret.encode(),raw,hashlib.sha256).hexdigest()
    if not hmac.compare_digest(request.headers.get('x-hub-signature-256',''),expected):raise HTTPException(401,'Invalid callback signature')
    try:payload=json.loads(raw)
    except ValueError:raise HTTPException(422,'Invalid callback JSON')
    if not isinstance(payload,dict)or not isinstance(payload.get('entry',[]),list):raise HTTPException(422,'Invalid callback shape')
    try:
        statuses=[status for entry in payload.get('entry',[])for change in entry.get('changes',[])for status in change.get('value',{}).get('statuses',[])]
        if len(statuses)>100 or any(not isinstance(item,dict)or not isinstance(item.get('id'),str)or len(item['id'])>200 for item in statuses):raise ValueError()
    except (TypeError,AttributeError,ValueError):raise HTTPException(422,'Invalid callback status list')
    rank={'submitted':0,'sent':1,'delivered':2,'read':3}
    for status in statuses:
                if status.get('status')not in {'sent','delivered','read','failed'}:continue
                row=await session.scalar(select(MessageDelivery).where(MessageDelivery.provider_id==status.get('id'),MessageDelivery.channel=='whatsapp').with_for_update())
                if not row or row.status in {'local_preview','suppressed'}:continue
                target=status['status']
                if target=='failed':
                    if row.status not in {'delivered','read'}:row.status='failed';row.error_code='provider_failed'
                elif rank.get(target,-1)>rank.get(row.status,-1):row.status=target;row.error_code=None
    await session.commit();return {'received':True}


class ReconciliationInput(Strict):
    expected_status:Literal['reconciliation_required']
    outcome:Literal['not_sent','submitted','delivered','failed']
    evidence:str=Field(min_length=10,max_length=1000)
    provider_id:str|None=Field(default=None,max_length=200)

@router.post('/deliveries/{id}/reconcile')
async def reconcile(id:UUID,data:ReconciliationInput,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    row=await ops.get(session,MessageDelivery,str(id),actor,True)
    if row.status!=data.expected_status:raise HTTPException(409,'Delivery status changed; refresh before reconciliation')
    if data.outcome=='not_sent':
        if row.provider_id:raise HTTPException(409,'A known provider submission cannot be requeued as not sent')
        if row.attempts>=6:raise HTTPException(409,'Delivery retry limit reached')
        row.status='queued';row.next_attempt_at=now()+__import__('datetime').timedelta(seconds=30)
    else:
        if data.outcome in {'submitted','delivered'} and not (data.provider_id or row.provider_id):raise HTTPException(422,'Record the confirmed provider reference')
        row.status=data.outcome
        if data.provider_id:row.provider_id=data.provider_id
    row.error_code=None
    ops.audit(session,request,actor,'communication.reconcile',row,{'outcome':data.outcome,'evidence':data.evidence})
    await session.commit();return ops.raw(row)
