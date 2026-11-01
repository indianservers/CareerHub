import asyncio,hashlib,hmac,json,uuid
from datetime import timedelta
import pytest
from sqlalchemy import select,func
from .conftest import sign_in,ident
from backend.app.main import app
from backend.app.core import db,settings
from backend.app.models import now,User
from backend.app.outreach import service
from backend.app.outreach.models import Opportunity,MessageEvent,Alert,Watchlist
from backend.app.communications.models import MessageDelivery
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/outreach'

async def post(client,path,data):
    response=await client.post(ROOT+path,json=data);assert response.status_code in {200,201,202},response.text;return response.json()
async def setup(client,role='officer'):
    await sign_in(client,role)
    c=await client.post('/api/v1/operations/companies',json={'name':'SYNTHETIC Outreach Employer','website':'https://outreach.example.test'})
    assert c.status_code==201,c.text;company=c.json()
    contact=await client.post('/api/v1/operations/companies/'+company['id']+'/contacts',json={'full_name':'SYNTHETIC Recruiter','official_email':'recruiter@example.test'})
    assert contact.status_code==201,contact.text;hr=contact.json()
    data={'company_id':company['id'],'title':'Synthetic placement opportunity','contact_ids':[hr['id']]}
    op=await post(client,'/opportunities',data)
    return company,hr,op
async def draft(client,op,contact,**extra):return await post(client,'/opportunities/'+op['id']+'/drafts',{'purpose':'introduction','contact_ids':[contact['id']],'subject':'Hello {company_name}','body':'<p>From {college_name}. <strong>Please review</strong>.</p>',**extra})
async def approve(client,row):
    await post(client,'/drafts/'+row['id']+'/review',{'expected_version':row['record_version'],'action':'approve','reason':'Officer reviewed exact synthetic audience and content'})
    response=await client.get(ROOT+'/drafts/'+row['id']+'/preview');assert response.status_code==200,response.text;return response.json()['preview']
async def send(client,row,preview,key='synthetic-send-001'):return await post(client,'/drafts/'+row['id']+'/send',{'fingerprint':preview['fingerprint'],'idempotency_key':key,'confirmed':True})
async def session_action(fn):
    generator=app.dependency_overrides[db]();session=await anext(generator)
    try:return await fn(session)
    finally:await generator.aclose()

async def test_opportunity_permissions_isolation_and_stage_is_not_send(client):
    company,contact,op=await setup(client)
    moved=await post(client,'/opportunities/'+op['id']+'/stage',{'stage':'contacted','reason':'Relationship planning only','expected_version':1});assert moved['stage']=='contacted'
    assert await session_action(lambda s:s.scalar(select(func.count()).select_from(MessageDelivery)))==0
    duplicate=await client.post(ROOT+'/opportunities',json={'company_id':company['id'],'title':'Separate opportunity'});assert duplicate.status_code==409
    await sign_in(client,'otherofficer');assert (await client.get(ROOT+'/opportunities/'+op['id'])).status_code==404
    await sign_in(client,'student')
    for path in ['/opportunities','/integrations','/alerts','/watchlists','/analytics']:
        assert (await client.get(ROOT+path)).status_code==403

async def test_review_test_send_idempotency_and_edit_invalidation(client):
    _,contact,op=await setup(client);row=await draft(client,op,contact)
    before=await client.get(ROOT+'/drafts/'+row['id']+'/preview');assert before.status_code==200,before.text
    denied=await client.post(ROOT+'/drafts/'+row['id']+'/send',json={'fingerprint':before.json()['preview']['fingerprint'],'idempotency_key':'before-approve','confirmed':True});assert denied.status_code==409
    preview=await approve(client,row);a=await send(client,row,preview);b=await send(client,row,preview,'same-approval-new-key');assert a['batch_id']==b['batch_id']
    await session_action(lambda s:service.process(s))
    deliveries=await session_action(lambda s:s.scalars(select(MessageDelivery).where(MessageDelivery.outreach_draft_id==row['id'])))
    rows=deliveries.all();assert len(rows)==1 and rows[0].status=='test_accepted' and rows[0].attempts==1
    changed=await client.put(ROOT+'/drafts/'+row['id'],json={'purpose':'introduction','contact_ids':[contact['id']],'subject':'Edited subject','body':'<p>Revised content</p>','expected_version':1});assert changed.status_code==200,changed.text
    assert (await client.post(ROOT+'/drafts/'+row['id']+'/send',json={'fingerprint':preview['fingerprint'],'idempotency_key':'edited-retry','confirmed':True})).status_code==409
    detail=(await client.get(ROOT+'/opportunities/'+op['id'])).json();assert detail['stage']=='researching' and len(detail['messages'])==1

async def test_assistant_drafts_but_cannot_approve_send_or_share(client):
    _,contact,op=await setup(client,'assistant');row=await draft(client,op,contact)
    assert (await client.post(ROOT+'/drafts/'+row['id']+'/review',json={'expected_version':1,'action':'approve','reason':'Attempt approval'})).status_code==403
    assert (await client.post(ROOT+'/drafts/'+row['id']+'/send',json={'fingerprint':'a'*64,'idempotency_key':'assistant-send','confirmed':True})).status_code==403
    assert (await client.post(ROOT+'/submissions/'+str(uuid.uuid4())+'/approve')).status_code==403
    assert (await client.put(ROOT+'/integrations',json={'expected_version':0})).status_code==403

async def test_suppression_and_cancel_rechecked_by_worker(client):
    _,contact,op=await setup(client);row=await draft(client,op,contact);preview=await approve(client,row);await send(client,row,preview)
    await post(client,'/contacts/'+contact['id']+'/suppression',{'do_not_contact':True,'reason':'Synthetic explicit suppression'})
    await session_action(lambda s:service.process(s));status=await session_action(lambda s:s.scalar(select(MessageDelivery.status).where(MessageDelivery.outreach_draft_id==row['id'])));assert status=='suppressed'
    await post(client,'/contacts/'+contact['id']+'/suppression',{'do_not_contact':False,'reason':'Synthetic suppression released'})
    other=await draft(client,op,contact);preview=await approve(client,other);await send(client,other,preview,'cancel-queue-test');result=await post(client,'/drafts/'+other['id']+'/cancel',{});assert result['cancelled']==1
    await session_action(lambda s:service.process(s));assert await session_action(lambda s:s.scalar(select(MessageDelivery.status).where(MessageDelivery.outreach_draft_id==other['id'])))=='cancelled'

async def test_html_merge_validation_and_missing_external_configuration(client,monkeypatch):
    _,contact,op=await setup(client)
    row=await draft(client,op,contact,body='<script>alert(1)</script><p onclick="bad()">Safe <a href="javascript:alert(1)">link</a></p>')
    assert 'script' not in row['body'] and 'onclick' not in row['body'] and 'javascript' not in row['body']
    unresolved=await draft(client,op,contact,subject='Unknown {invented_statistic}')
    assert (await client.get(ROOT+'/drafts/'+unresolved['id']+'/preview')).status_code==409
    monkeypatch.setattr(settings(),'external_delivery_enabled',False)
    assert (await client.put(ROOT+'/integrations',json={'mode':'external','sender':'no@example.test','expected_version':0})).status_code==503

async def test_budget_claims_and_uncertain_outbox_never_auto_retries(client):
    _,contact,op=await setup(client)
    configured=await client.put(ROOT+'/integrations',json={'daily_limit':1,'user_daily_limit':1,'expected_version':0});assert configured.status_code==200,configured.text
    row=await draft(client,op,contact);preview=await approve(client,row);await send(client,row,preview)
    async def uncertain(s):
        delivery=await s.scalar(select(MessageDelivery).where(MessageDelivery.outreach_draft_id==row['id']));delivery.provider_payload={**delivery.provider_payload,'test_outcome':'unknown'};await s.commit();await service.process(s);await service.process(s)
        await s.refresh(delivery);return delivery.status,delivery.attempts
    assert await session_action(uncertain)==('reconciliation_required',1)
    another=await draft(client,op,contact);preview=await approve(client,another)
    denied=await client.post(ROOT+'/drafts/'+another['id']+'/send',json={'fingerprint':preview['fingerprint'],'idempotency_key':'over-daily-budget','confirmed':True});assert denied.status_code==429

async def test_signed_test_webhook_deduplicates_and_excludes_real_reply_metrics(client,monkeypatch):
    from pydantic import SecretStr
    _,contact,op=await setup(client);row=await draft(client,op,contact);preview=await approve(client,row);await send(client,row,preview);await session_action(lambda s:service.process(s))
    delivery=await session_action(lambda s:s.scalar(select(MessageDelivery.id).where(MessageDelivery.outreach_draft_id==row['id'])))
    monkeypatch.setattr(settings(),'outreach_demo',True);monkeypatch.setattr(settings(),'outreach_test_webhook_secret',SecretStr('synthetic-test-signing-key'))
    raw=json.dumps({'event_id':'fixture-reply-1','delivery_id':delivery,'state':'test_reply'}).encode();stamp=str(int(now().timestamp()));signature=hmac.new(b'synthetic-test-signing-key',stamp.encode()+b'.'+raw,hashlib.sha256).hexdigest()
    assert (await client.post(ROOT+'/test-webhook',content=raw,headers={'x-outreach-timestamp':stamp,'x-outreach-signature':'invalid'})).status_code==401
    headers={'x-outreach-timestamp':stamp,'x-outreach-signature':signature,'content-type':'application/json'}
    a=await client.post(ROOT+'/test-webhook',content=raw,headers=headers);b=await client.post(ROOT+'/test-webhook',content=raw,headers=headers);assert a.status_code==200 and b.json()['duplicate']
    report=await client.get(ROOT+'/analytics');assert report.status_code==200,report.text;metrics=report.json();assert metrics['metrics']['companies_contacted']==0 and metrics['ratios']['reply_rate']['percent'] is None and metrics['metrics']['test_messages']==1

async def test_internal_meeting_retry_and_followup_actions(client):
    _,contact,op=await setup(client);start=now()+timedelta(days=2)
    data={'title':'Synthetic meeting','starts_at':start.isoformat(),'ends_at':(start+timedelta(hours=1)).isoformat(),'contact_ids':[contact['id']],'user_ids':[ident('officer')],'timezone':'Asia/Kolkata','request_key':'synthetic-meeting-1'}
    a=await post(client,'/opportunities/'+op['id']+'/meetings',data);b=await post(client,'/opportunities/'+op['id']+'/meetings',data);assert a['id']==b['id'] and a['invitation_state']=='internal_only'
    calendar=await client.get('/api/v1/operations/calendar');assert calendar.status_code==200 and any(x['id']==a['id'] for x in calendar.json()['items'])
    task=await post(client,'/opportunities/'+op['id']+'/follow-ups',{'title':'Confirm proposed meeting','due_at':(now()-timedelta(hours=1)).isoformat(),'notes':'Synthetic review task'})
    queue=await client.get(ROOT+'/follow-ups?view=overdue');assert queue.status_code==200 and queue.json()['total']==1
    await post(client,'/follow-ups/'+task['id']+'/action',{'action':'complete','expected_version':1,'notes':'Completed synthetic call'})
    assert (await client.get(ROOT+'/follow-ups?view=completed')).json()['total']==1

async def test_demo_candidate_consent_fields_and_distinct_outcomes(client,monkeypatch,tmp_path):
    from backend.app.matching import service as matching
    from backend.app.outreach.models import Submission
    from backend.app.student360.models import EXTRA_MODELS
    from backend.app.grids.worker import run as export_run
    await sign_in(client);monkeypatch.setattr(settings(),'outreach_demo',True);monkeypatch.setattr(settings(),'placement_matching_demo',True);monkeypatch.setattr(settings(),'storage_path',str(tmp_path));monkeypatch.setattr(matching,'dispatch',lambda *args:None)
    demo=await post(client,'/demo',{});op_id=demo['opportunity_ids'][0]
    op=(await client.get(ROOT+'/opportunities/'+op_id)).json();assert op['submissions'] and op['meetings']==[]
    submission=op['submissions'][0]
    denied=await client.post(ROOT+'/opportunities/'+op_id+'/submissions',json={'shortlist_id':op['shortlist_id'],'student_ids':submission['snapshot']['student_ids'],'fields':['aadhaar_number','health_status']});assert denied.status_code==422
    approved=await post(client,'/submissions/'+submission['id']+'/approve',{});assert approved['export_job_id']
    async def export(s):return await export_run(approved['export_job_id'],s.bind)
    await session_action(export)
    prepared=await client.get(ROOT+'/submissions/'+submission['id']);assert prepared.status_code==200 and prepared.json()['export_status']=='ready'
    contact={'id':op['contact_ids'][0]};row=await draft(client,op,contact,purpose='candidate_submission',submission_id=submission['id']);snapshot=await approve(client,row);assert snapshot['attachments'][0]['fields']==submission['snapshot']['fields'];await send(client,row,snapshot,'candidate-consent-test')
    async def revoke(s):
        model=EXTRA_MODELS['profile-consent'];consent=await s.scalar(select(model).where(model.student_id==submission['snapshot']['student_ids'][0]));consent.recruiter_sharing_consent=False;await s.commit();await service.process(s)
        return await s.scalar(select(MessageDelivery.status).where(MessageDelivery.outreach_draft_id==row['id']))
    assert await session_action(revoke)=='suppressed'
    assert (await client.get('/api/v1/operations/exports/'+approved['export_job_id']+'/download')).status_code==409
    report=await client.get(ROOT+'/analytics');assert report.status_code==200,report.text;metrics=report.json()['metrics'];assert metrics['offers_issued']==2 and metrics['students_offered']==1 and metrics['joined_placed_students']==1
    records=await client.get(ROOT+'/analytics/drilldown?metric=offers_issued');assert records.status_code==200 and records.json()['total']==2
    assert (await client.get('/api/v1/operations/drives/'+op['drive_id'])).status_code==200
    assert (await post(client,'/demo',{}))['demo'] is True
    for branch in report.json()['charts']['joined_by_branch']:
        drill=await client.get(ROOT+'/analytics/drilldown',params={'metric':'joined_branch','bucket':branch['department_id'] or 'unknown'})
        assert drill.status_code==200 and drill.json()['total']==branch['joined_students']
    await post(client,'/submissions/'+submission['id']+'/revoke',{})
    assert (await client.get('/api/v1/operations/exports/'+approved['export_job_id']+'/download')).status_code==409

async def test_watch_deduplication_and_internal_notification_permissions(client):
    from backend.app.outreach.watches import tick
    from backend.app.models import Company
    company,_,_=await setup(client)
    watch=await post(client,'/watchlists',{'kind':'company','target_id':company['id'],'frequency_hours':24})
    async def change_and_tick(s):
        row=await s.get(Company,company['id']);row.hiring_status='active_hiring';row.record_version+=1;w=await s.get(Watchlist,watch['id']);w.next_check_at=now()-timedelta(minutes=1);await s.commit();await tick(s)
        w=await s.get(Watchlist,watch['id']);w.next_check_at=now()-timedelta(minutes=1);await s.commit();await tick(s)
        return await s.scalar(select(func.count()).select_from(Alert))
    assert await session_action(change_and_tick)==1
    alerts=(await client.get(ROOT+'/alerts')).json();assert alerts['total']==1 and 'hiring_status' in alerts['items'][0]['evidence']['what_changed']
    await post(client,'/alerts/'+alerts['items'][0]['id']+'/read',{})
    assert (await client.get(ROOT+'/alerts?unread=true')).json()['total']==0
    await sign_in(client,'student');assert (await client.get('/api/v1/communications/inbox')).json()['total']==0

async def test_meeting_edit_invalidates_invitation_approval(client):
    _,contact,op=await setup(client);start=now()+timedelta(days=3)
    data={'title':'Invitation review','starts_at':start.isoformat(),'ends_at':(start+timedelta(hours=1)).isoformat(),'contact_ids':[contact['id']],'request_key':'invitation-idempotent','timezone':'Asia/Kolkata'}
    meeting=await post(client,'/opportunities/'+op['id']+'/meetings',data)
    row=await draft(client,op,contact,purpose='meeting_request',meeting_id=meeting['id']);snapshot=await approve(client,row);assert snapshot['attachments'][0]['kind']=='calendar_invitation'
    await send(client,row,snapshot,'meeting-edit-send')
    changed=await client.put(ROOT+'/meetings/'+meeting['id'],json={**data,'starts_at':(start+timedelta(days=1)).isoformat(),'ends_at':(start+timedelta(days=1,hours=1)).isoformat(),'expected_version':1});assert changed.status_code==200,changed.text
    await session_action(lambda s:service.process(s))
    assert await session_action(lambda s:s.scalar(select(MessageDelivery.status).where(MessageDelivery.outreach_draft_id==row['id'])))=='suppressed'

async def test_real_acceptance_and_manual_reply_are_independent(client,monkeypatch):
    from backend.app.communications.providers import SMTPAdapter
    _,contact,op=await setup(client)
    monkeypatch.setattr(settings(),'external_delivery_enabled',True);monkeypatch.setattr(settings(),'smtp_host','smtp.example.test');monkeypatch.setattr(settings(),'smtp_sender','placement@example.test')
    async def transport(self,recipient,subject,body,**kwargs):return {'status':'submitted','provider_id':'fake-smtp:'+kwargs['delivery_id']}
    monkeypatch.setattr(SMTPAdapter,'send',transport)
    configured=await client.put(ROOT+'/integrations',json={'mode':'external','sender':'placement@example.test','expected_version':0});assert configured.status_code==200,configured.text
    row=await draft(client,op,contact);preview=await approve(client,row);await send(client,row,preview);await session_action(lambda s:service.process(s))
    report=(await client.get(ROOT+'/analytics')).json();assert report['metrics']['companies_contacted']==1 and report['metrics']['replies_received']==0 and report['ratios']['reply_rate']['percent']==0
    await post(client,'/opportunities/'+op['id']+'/events',{'kind':'reply_received','notes':'Synthetic manually recorded reply with source notes','occurred_at':now().isoformat(),'request_key':'manual-reply-key'})
    report=(await client.get(ROOT+'/analytics')).json();assert report['metrics']['replies_received']==1 and report['ratios']['reply_rate']['percent']==100

async def test_concurrent_send_claims_share_one_college_budget(client):
    _,contact,op=await setup(client)
    dialect=await session_action(lambda s:asyncio.sleep(0,result=s.bind.dialect.name))
    if dialect!='postgresql':pytest.skip('Concurrent row/advisory lock behavior requires PostgreSQL')
    await client.put(ROOT+'/integrations',json={'daily_limit':1,'user_daily_limit':1,'expected_version':0})
    a=await draft(client,op,contact);b=await draft(client,op,contact,subject='Separate approved message');pa=await approve(client,a);pb=await approve(client,b)
    async def enqueue(row,p,key):return await client.post(ROOT+'/drafts/'+row['id']+'/send',json={'fingerprint':p['fingerprint'],'idempotency_key':key,'confirmed':True})
    responses=await asyncio.gather(enqueue(a,pa,'concurrent-send-1'),enqueue(b,pb,'concurrent-send-2'))
    assert sorted(r.status_code for r in responses)==[202,429]


async def test_retryable_test_transport_and_changed_meeting_retry(client):
    _,contact,op=await setup(client)
    row=await draft(client,op,contact);preview=await approve(client,row);await send(client,row,preview,'retry-fixture-send')
    async def retry(s):
        message=await s.scalar(select(MessageDelivery).where(MessageDelivery.outreach_draft_id==row['id']))
        message.provider_payload={**message.provider_payload,'test_outcome':'retry'};await s.commit();await service.process(s)
        assert message.status=='queued' and message.attempts==1
        message.next_attempt_at=now()-timedelta(seconds=1);await s.commit();await service.process(s)
        assert message.status=='test_accepted' and message.attempts==2
    await session_action(retry)
    start=now()+timedelta(days=4)
    data={'title':'Retry safety','starts_at':start.isoformat(),'ends_at':(start+timedelta(hours=1)).isoformat(),'request_key':'retry-meeting-fixture','timezone':'Asia/Kolkata'}
    await post(client,'/opportunities/'+op['id']+'/meetings',data)
    changed=await client.post(ROOT+'/opportunities/'+op['id']+'/meetings',json={**data,'title':'Changed content'})
    assert changed.status_code==409
    report=(await client.get(ROOT+'/analytics')).json()
    for bucket in report['charts']['follow_up_aging']:
        drill=await client.get(ROOT+'/analytics/drilldown',params={'metric':'followup_aging','bucket':bucket['label']})
        assert drill.status_code==200 and drill.json()['total']==bucket['count']

async def test_drive_handoff_freezes_sources_and_reuses_drive(client):
    company,contact,op=await setup(client);start=now()+timedelta(days=2)
    body={'expected_version':op['record_version'],'drive':{'company_id':company['id'],'title':'SYNTHETIC handoff drive','hr_contact_id':contact['id'],'application_start':start.isoformat(),'application_end':(start+timedelta(days=1)).isoformat(),'scheduled_at':(start+timedelta(days=2)).isoformat()}}
    result=await post(client,'/opportunities/'+op['id']+'/drive',body)
    detail=await client.get('/api/v1/operations/drives/'+result['drive_id']);assert detail.status_code==200,detail.text
    assert detail.json()['outreach_context']['opportunity_id']==op['id'] and detail.json()['status']=='draft'
    assert (await post(client,'/opportunities/'+op['id']+'/drive',body))['reused'] is True


async def test_workspace_filters_and_summary_use_full_filtered_population(client):
    company, _, first = await setup(client)
    async def configure(session):
        from backend.app.models import Company
        row=await session.get(Company,company['id'])
        row.industry='Software';row.sector='Product';row.headquarters='Hyderabad'
        await session.commit()
    await session_action(configure)
    await post(client,'/opportunities/'+first['id']+'/stage',{'stage':'replied','reason':'Interested','expected_version':1})
    second=await post(client,'/opportunities',{'company_id':company['id'],'title':'Second discussion','acknowledge_duplicate':True})
    await post(client,'/opportunities/'+second['id']+'/stage',{'stage':'replied','reason':'Interested','expected_version':1})
    result=await client.get(ROOT+'/opportunities',params={'industry':'Software','company_type':'Product','location':'Hyderabad','size':1})
    assert result.status_code==200,result.text
    body=result.json()
    assert len(body['items'])==1
    assert body['total']==2
    assert body['metrics']=={'total':2,'active':2,'interested':1,'expected':0}
    assert body['filter_options']['industry']==['Software']
    assert (await client.get(ROOT+'/opportunities',params={'location':'Missing'})).json()['total']==0
    await sign_in(client,'otherofficer')
    foreign=(await client.get(ROOT+'/opportunities')).json()
    assert foreign['metrics']['total']==0
    assert 'Software' not in foreign['filter_options']['industry']
