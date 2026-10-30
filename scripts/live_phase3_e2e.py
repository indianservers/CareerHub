"""Local three-role acceptance for communications, analytics and reviewed exports."""
import asyncio,io,json,secrets
from pathlib import Path
from datetime import datetime,timezone
import httpx
from pypdf import PdfReader
from openpyxl import load_workbook

async def main():
 accounts=json.loads(Path('.runtime/phase-test-accounts.json').read_text())
 result={'checked_at':datetime.now(timezone.utc).isoformat(),'external_messages_sent':0}
 root='/v1/communications'
 async with httpx.AsyncClient(base_url='http://127.0.0.1:8018/api',timeout=120)as client:
  async def login(role):
   r=await client.post('/auth/login',json={key:accounts[role][key]for key in ['email','password']});r.raise_for_status();client.headers['Authorization']='Bearer '+r.json()['access_token']
  async def post(path,data):
   r=await client.post(path,json=data);r.raise_for_status();return r.json()
  await login('officer')
  templates=await post(root+'/templates/initialize',{})
  assert len(templates['items'])>=36
  student=accounts['eligible']['student_id']
  await post(root+'/consent',{'student_id':student,'channel':'email','allowed':True,'source':'SYNTHETIC local acceptance consent'})
  ids=[]
  for channel in ['email','in_app']:
   template=next(r for r in templates['items']if r['key']=='interview'and r['channel']==channel)
   payload={'template_id':template['id'],'channel':channel,'audience':{'kind':'individual','student_ids':[student]},'variables':{'company':'SYNTHETIC Phase 3 Acceptance','venue':'Local QA room'},'idempotency_key':'phase3-'+secrets.token_hex(12)}
   preview=await post(root+'/audience-preview',payload);assert preview['count']==1
   payload['review_token']=preview['review_token']
   batch=await post(root+'/batches',payload);assert(await post(root+'/batches',payload))['id']==batch['id'];ids.append(batch['id'])
  for attempt in range(30):
   history=(await client.get(root+'/history')).json()['items'];rows=[r for r in history if r['batch_id']in ids]
   if len(rows)==2 and all(r['status']in ['local_preview','available']for r in rows):break
   await asyncio.sleep(.3)
  assert len(rows)==2 and {r['status']for r in rows}=={'available','local_preview'},rows
  assert all(r['provider_id']is None for r in rows)
  drive=json.loads(Path('.runtime/phase2-e2e.json').read_text())['drive_id']
  draft=await post('/v1/lifecycle/communications',{'drive_id':drive,'channel':'email','subject':'SYNTHETIC Phase3 approved drive draft','body':'Approved synthetic drive text; local dispatch only.','application_statuses':[]})
  bridge=root+'/from-draft/'+draft['id']+'/queue-local'
  assert(await client.post(bridge,json={})).status_code==409
  await post('/v1/lifecycle/communications/'+draft['id']+'/prepare',{})
  dispatched=await post(bridge,{});assert(await post(bridge,{}))['id']==dispatched['id']
  ids.append(dispatched['id'])
  analytics=await client.get('/v1/analytics');analytics.raise_for_status();metrics=analytics.json()['metrics']
  assert metrics['students_placed']==1 and metrics['students_joined']==1 and metrics['offers_released']>=1,metrics
  report={'dataset':'offers','columns':['name','company','annual_ctc','currency','status'],'query':{'student_id':student}}
  for fmt in ['csv','xlsx','pdf']:
   r=await client.post('/v1/custom-reports/run',json={**report,'format':fmt});r.raise_for_status()
   if fmt=='pdf':
    reader=PdfReader(io.BytesIO(r.content));assert len(reader.pages)>0 and'750000'in reader.pages[0].extract_text();Path('.runtime/phase3-report.pdf').write_bytes(r.content)
   elif fmt=='xlsx':assert load_workbook(io.BytesIO(r.content),read_only=True).active.max_row in [None,2]
   else:assert'750000'in r.content.decode('utf-8-sig')
  calendar=(await client.get('/v1/operations/calendar')).json()['items'];assert any(r['event_type']=='joining_date'for r in calendar)
  await login('assistant')
  assert(await post(bridge,{}))['id']==dispatched['id']
  assert(await client.get(root+'/history')).status_code==200
  assert(await client.post(root+'/configuration',json={'channel':'email'})).status_code==403
  assert(await client.get('/v1/analytics')).status_code==200
  assert(await client.post('/users',json={'name':'Denied','email':'denied@local.test','password':'NotCreated123!','roles':['officer']})).status_code==403
  await login('eligible')
  inbox=(await client.get(root+'/inbox')).json();own=[r for r in inbox['items']if r['batch_id']in ids];assert len(own)==1
  await post(root+'/inbox/'+own[0]['id']+'/read',{})
  assert(await client.get(root+'/history')).status_code==403
  assert(await client.get('/v1/analytics')).status_code==403
  assert(await client.get('/v1/students/'+accounts['ineligible']['student_id']+'/360')).status_code==404
  result.update({'local_outbox':True,'approved_drive_draft_dispatch':True,'inbox_read':True,'idempotency':True,'analytics_unique_placement':metrics,'exports_validated':['csv','xlsx','pdf'],'calendar_joining_milestone':True,'three_role_permissions':True,'batch_ids':ids})
 Path('.runtime/phase3-e2e.json').write_text(json.dumps(result,indent=2));print('Phase 3 live acceptance passed: local outbox/inbox, consent, idempotency, real analytics, three export formats, calendar milestones and three-role restrictions.')
asyncio.run(main())
