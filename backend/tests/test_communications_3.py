import pytest
from sqlalchemy import select
from .conftest import sign_in,ident
from .test_student360 import OWN,PEER
async def post(client,path,data):
 response=await client.post(path,json=data)
 assert response.status_code in {200,201,202},response.text
 return response.json()
from backend.app.main import app
from backend.app.core import db
from backend.app.communications.worker import process
from backend.app.communications.models import MessageDelivery
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/communications'

async def drain():
 async for session in app.dependency_overrides[db]():await process(session)

async def test_adapter_failure_retries_without_poisoning_other_deliveries(client,monkeypatch):
 from datetime import timedelta,timezone
 from backend.app.models import now
 from backend.app.communications.worker import LocalAdapter
 await sign_in(client)
 templates=await post(client,ROOT+'/templates/initialize',{})
 template=next(t for t in templates['items']if t['key']=='interview'and t['channel']=='email')
 for sid in [OWN,PEER]:await post(client,ROOT+'/consent',{'student_id':sid,'channel':'email','allowed':True,'source':'Synthetic retry test'})
 await post(client,ROOT+'/batches',{'template_id':template['id'],'channel':'email','audience':{'kind':'individual','student_ids':[OWN,PEER]},'variables':{'company':'Synthetic'},'idempotency_key':'retry-regression-test'})
 async def adapter(self,message):
  if message.student_id==OWN:raise RuntimeError('Synthetic provider failure')
  return {'status':'local_preview','provider_id':None}
 monkeypatch.setattr(LocalAdapter,'send',adapter)
 await drain()
 async for s in app.dependency_overrides[db]():
  rows=(await s.scalars(select(MessageDelivery))).all();bad=next(r for r in rows if r.student_id==OWN);good=next(r for r in rows if r.student_id==PEER)
  assert bad.status=='queued'and bad.attempts==1 and bad.next_attempt_at.replace(tzinfo=timezone.utc)>now()
  assert good.status=='local_preview'
 await drain()
 async for s in app.dependency_overrides[db]():
  bad=await s.get(MessageDelivery,bad.id);assert bad.attempts==1
  bad.next_attempt_at=now()-timedelta(seconds=1);bad.attempts=5;await s.commit()
 await drain()
 async for s in app.dependency_overrides[db]():
  bad=await s.get(MessageDelivery,bad.id);assert bad.status=='failed'and bad.attempts==6 and bad.error_code=='adapter_request_failed'

async def test_local_outbox_consent_idempotency_and_privacy(client):
 await sign_in(client)
 templates=await post(client,ROOT+'/templates/initialize',{})
 assert len(templates['items'])==36
 template=next(t for t in templates['items']if t['key']=='interview'and t['channel']=='email')
 body={'template_id':template['id'],'channel':'email','audience':{'kind':'individual','student_ids':[OWN,PEER]},'variables':{'company':'Test Company'},'idempotency_key':'communication-test-1'}
 preview=await post(client,ROOT+'/audience-preview',body);assert preview['count']==2 and 'Own Student'in preview['items'][0]['body']+preview['items'][1]['body']
 batch=await post(client,ROOT+'/batches',body);assert(await post(client,ROOT+'/batches',body))['id']==batch['id']
 assert(await client.post(ROOT+'/batches',json={**body,'variables':{'company':'Changed'}})).status_code==409
 await drain()
 history=(await client.get(ROOT+'/history')).json()['items'];assert len(history)==2 and all(r['status']=='suppressed'for r in history)
 await post(client,ROOT+'/consent',{'student_id':OWN,'channel':'email','allowed':True,'source':'Synthetic explicit test consent'})
 await post(client,ROOT+'/batches',{**body,'idempotency_key':'communication-test-2','audience':{'kind':'individual','student_ids':[OWN]}})
 await drain()
 history=(await client.get(ROOT+'/history')).json()['items'];assert history[0]['status']=='local_preview'and history[0]['provider_id']is None
 assert(await client.post(ROOT+'/batches',json={**body,'idempotency_key':'foreign-test','audience':{'kind':'individual','student_ids':[ident('foreign')]}})).status_code==404
 assert(await client.post(ROOT+'/audience-preview',json={**body,'variables':{'student.__class__':'bad'}})).status_code==422
 await sign_in(client,'assistant')
 assert(await client.get(ROOT+'/templates')).status_code==200
 assert(await client.post(ROOT+'/configuration',json={'channel':'email'})).status_code==403
 assert(await client.post(ROOT+'/templates/initialize',json={})).status_code==403
 assert(await client.post(ROOT+'/consent',json={'student_id':OWN,'channel':'email','allowed':True,'source':'not authorized'})).status_code==404
 await sign_in(client,'student')
 assert(await client.get(ROOT+'/history')).status_code==403
 assert(await client.post(ROOT+'/batches',json=body)).status_code==403
 assert(await client.post(ROOT+'/consent',json={'student_id':PEER,'channel':'email','allowed':True,'source':'not own'})).status_code==404
 await post(client,ROOT+'/consent',{'channel':'email','allowed':False,'source':'Own opt out'})

async def test_inbox_ownership_and_template_injection(client):
 await sign_in(client)
 templates=await post(client,ROOT+'/templates/initialize',{})
 template=next(t for t in templates['items']if t['key']=='result'and t['channel']=='in_app')
 await post(client,ROOT+'/batches',{'template_id':template['id'],'channel':'in_app','audience':{'kind':'individual','student_ids':[OWN]},'idempotency_key':'inbox-test-key'})
 await drain()
 assert(await client.post(ROOT+'/templates',json={'key':'unsafe','name':'Unsafe','channel':'email','subject':'Unsafe','body':'{student_name.__class__}'})).status_code==422
 whatsapp=next(t for t in templates['items']if t['key']=='result'and t['channel']=='whatsapp')
 assert(await client.post(ROOT+'/batches',json={'template_id':whatsapp['id'],'channel':'whatsapp','audience':{'kind':'individual','student_ids':[OWN]},'idempotency_key':'whatsapp-not-approved'})).status_code==409
 await sign_in(client,'student')
 inbox=(await client.get(ROOT+'/inbox')).json();assert inbox['total']==1 and inbox['unread']==1
 await post(client,ROOT+'/inbox/'+inbox['items'][0]['id']+'/read',{})
 assert(await client.get(ROOT+'/inbox')).json()['unread']==0
 await sign_in(client,'otherofficer')
 assert(await client.post(ROOT+'/inbox/'+inbox['items'][0]['id']+'/read',json={})).status_code==404

async def test_event_consumption_is_idempotent_and_hides_unreleased_result(client):
 from backend.app.lifecycle.models import NotificationEvent
 await sign_in(client)
 async for session in app.dependency_overrides[db]():
  session.add(NotificationEvent(institution_id=ident('campus-a'),event_type='interview.result',entity_id=OWN,payload={'student_id':OWN,'result':'private-result','confidential_comments':'secret'}))
  await session.commit()
 await drain();await drain()
 await sign_in(client,'student')
 inbox=(await client.get(ROOT+'/inbox')).json();assert inbox['total']==1
 assert 'secret'not in str(inbox)and'private-result'not in str(inbox)

async def test_signed_whatsapp_callback_replay_and_no_external_transport(client,monkeypatch):
 import hmac,hashlib,json
 from backend.app.communications.providers import WhatsAppCloudAdapter,SMTPAdapter
 from backend.app.communications.models import MessageDelivery
 monkeypatch.setenv('WHATSAPP_APP_SECRET','synthetic-callback-test-secret')
 monkeypatch.setenv('WHATSAPP_VERIFY_TOKEN','synthetic-verification-token')
 async for session in app.dependency_overrides[db]():
  row=MessageDelivery(institution_id=ident('campus-a'),student_id=OWN,user_id=ident('student'),channel='whatsapp',subject='Synthetic',body='Synthetic',status='submitted',provider_id='synthetic-provider-message')
  session.add(row);await session.commit();id=row.id
 payload={'entry':[{'changes':[{'value':{'statuses':[{'id':'synthetic-provider-message','status':'delivered'}]}}]}]};raw=json.dumps(payload).encode()
 assert(await client.post(ROOT+'/webhooks/whatsapp',content=raw)).status_code==401
 signature='sha256='+hmac.new(b'synthetic-callback-test-secret',raw,hashlib.sha256).hexdigest()
 for _ in range(2):assert(await client.post(ROOT+'/webhooks/whatsapp',content=raw,headers={'X-Hub-Signature-256':signature})).status_code==200
 assert(await client.get(ROOT+'/webhooks/whatsapp?hub.mode=subscribe&hub.verify_token=synthetic-verification-token&hub.challenge=12345')).text=='12345'
 async for session in app.dependency_overrides[db]():assert(await session.get(MessageDelivery,id)).status=='delivered'
 prepared=WhatsAppCloudAdapter().prepare('+919999999999','interview_invitation',parameters=['Synthetic Student']);assert prepared['type']=='template'
 with pytest.raises(RuntimeError):await WhatsAppCloudAdapter().send('+919999999999','subject','body')
 with pytest.raises(RuntimeError):await SMTPAdapter().send('synthetic@example.test','subject','body')

async def test_review_binds_template_version_and_reminder_queries_compile(client):
 from backend.app.communications.worker import due_reminders
 await sign_in(client)
 templates=await post(client,ROOT+'/templates/initialize',{})
 template=next(t for t in templates['items']if t['key']=='result'and t['channel']=='in_app')
 payload={'template_id':template['id'],'channel':'in_app','audience':{'kind':'individual','student_ids':[OWN]},'idempotency_key':'stale-template-review'}
 preview=await post(client,ROOT+'/audience-preview',payload)
 fields={k:template[k]for k in ['key','name','channel','subject','body','provider_template','language','approved']};fields['body']='Changed message for {student_name}'
 response=await client.put(ROOT+'/templates/'+template['id']+'?expected_version=1',json=fields);assert response.status_code==200,response.text
 assert(await client.post(ROOT+'/batches',json={**payload,'review_token':preview['review_token']})).status_code==409
 assert(await client.get(ROOT+'/history')).json()['total']==0
 async for session in app.dependency_overrides[db]():await due_reminders(session)

async def test_academic_pending_and_verification_reach_own_inbox(client):
 from .test_student360 import grading,degree,BASE
 await sign_in(client)
 scheme=await grading(client);record=await degree(client,scheme)
 await post(client,BASE+'/degrees/'+record['id']+'/verify?expected_version=1',{})
 await drain()
 await sign_in(client,'student')
 inbox=(await client.get(ROOT+'/inbox')).json()
 assert {row['category']for row in inbox['items']}=={'academic.verification_pending','student.verification_updated'}
 assert all(row['student_id']==OWN for row in inbox['items'])

async def test_internal_offer_approval_never_notifies_student(client):
 from backend.app.lifecycle.models import NotificationEvent
 async for session in app.dependency_overrides[db]():
  event=NotificationEvent(institution_id=ident('campus-a'),event_type='offer.approved',entity_id=OWN,payload={'student_id':OWN})
  session.add(event);await session.commit();id=event.id
 await drain()
 await sign_in(client,'student')
 assert(await client.get(ROOT+'/inbox')).json()['total']==0
 async for session in app.dependency_overrides[db]():assert(await session.get(NotificationEvent,id)).status=='internal_only'

async def test_approved_drive_draft_dispatch_preserves_audience_and_is_idempotent(client):
 from .test_operations_1b import recruiting_setup
 from backend.app.lifecycle.models import CommunicationDraft
 await sign_in(client)
 company,h1,h2,job,drive,role=await recruiting_setup(client)
 async for session in app.dependency_overrides[db]():
  draft=CommunicationDraft(institution_id=ident('campus-a'),drive_id=drive['id'],subject='Approved local draft',body='Literal approved text {including braces}',channel='email',student_ids=[OWN],status='draft',created_by=ident('officer'));session.add(draft);await session.commit();id=draft.id
 path=ROOT+'/from-draft/'+id+'/queue-local'
 await sign_in(client,'assistant')
 assert(await client.post(path,json={})).status_code==409
 await sign_in(client)
 await post(client,'/api/v1/lifecycle/communications/'+id+'/prepare',{})
 await sign_in(client,'assistant')
 result=await post(client,path,{})
 await sign_in(client)
 assert(await post(client,path,{}))['id']==result['id']
 await drain()
 rows=(await client.get(ROOT+'/history')).json()['items'];rows=[r for r in rows if r['batch_id']==result['id']]
 assert len(rows)==1 and rows[0]['student_id']==OWN and rows[0]['body']=='Literal approved text {including braces}'and rows[0]['status']=='suppressed'
 await sign_in(client,'student')
 assert(await client.post(path,json={})).status_code==403
