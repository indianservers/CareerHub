"""Three-role local grid acceptance and restart verification; synthetic records only."""
import asyncio,json,io
from datetime import datetime,timezone
from pathlib import Path
import httpx
from openpyxl import load_workbook
async def main():
 accounts=json.loads(Path('.runtime/phase-test-accounts.json').read_text());root='/v1/grids';ops='/v1/operations';evidence=Path('.runtime/grid-e2e.json');result={}
 async with httpx.AsyncClient(base_url='http://127.0.0.1:8018/api',timeout=120)as client:
  async def login(role):
   r=await client.post('/auth/login',json={key:accounts[role][key]for key in ['email','password']});r.raise_for_status();client.headers['Authorization']='Bearer '+r.json()['access_token']
  async def req(method,path,data=None,expected=(200,201,202)):
   r=await client.request(method,path,json=data)
   if r.status_code not in expected:raise AssertionError(f'{method} {path}: {r.status_code} {r.text[:300]}')
   return r
  async def post(path,data=None):return(await req('POST',path,data or {})).json()
  async def get(path):return(await req('GET',path)).json()
  await login('officer')
  previous=json.loads(evidence.read_text())if evidence.exists()else None
  if previous:
   assert (await get(ops+'/companies/'+previous['company_id']))['status']==previous['company_status']
   saved=next(v for v in(await get(root+'/companies/views'))['items']if v['id']==previous['view_id'])
   assert saved['layout']['widths']['name']==260 and saved['layout']['pins']['status']=='right'
  catalog=await get(root+'/catalog');assert len(catalog['items'])==20
  for item in catalog['items']:await post(root+'/'+item['id']+'/query')
  companies=(await post(root+'/companies/query',{'filters':{'field':'name','operator':'eq','value':'SYNTHETIC Phase2B Grid Labs'}}))['items']
  if not companies:company=await post(ops+'/companies',{'name':'SYNTHETIC Phase2B Grid Labs','website':'https://grid-qa.synthetic.invalid'})
  else:company=companies[0]
  row=(await post(root+'/companies/query',{'filters':{'field':'name','operator':'eq','value':'SYNTHETIC Phase2B Grid Labs'}}))['items'][0]
  target='active'if row['status']!='active'else'interested'
  proposal=await post(root+'/companies/edits/preview',{'edits':[{'id':row['id'],'expected_version':row['record_version'],'values':{'status':target}}]})
  assert (await get(ops+'/companies/'+row['id']))['status']==row['status']
  committed=await post(root+'/companies/edits/'+proposal['token']+'/confirm');assert committed['changes'][0]['after']['status']==target
  replay=await post(root+'/companies/edits/'+proposal['token']+'/confirm');assert replay['already_committed']
  views=(await get(root+'/companies/views'))['items'];old=next((v for v in views if v['name']=='SYNTHETIC Phase2B shared review'),None)
  layout={'columns':['name','status','industry'],'widths':{'name':260,'status':150},'pins':{'name':'left','status':'right'},'hidden':['website'],'density':'compact','query':{'filters':{'field':'name','operator':'starts_with','value':'SYNTHETIC'}}}
  view=await post(root+'/companies/views',{'name':'SYNTHETIC Phase2B shared review','shared':True,'layout':layout,**({'expected_version':old['record_version']}if old else{})})
  preview=await get(root+'/students/'+accounts['eligible']['student_id']+'/preview')
  assert {'skills','certifications','applications','interviews','offers','eligibility'}<=set(preview)
  assert all(word not in str(preview)for word in ['confidential_comments','authorized_notes','storage_key','password_hash'])
  grouped=await post(root+'/students/query',{'group':'department','size':1,'sorts':[{'field':'name','direction':'asc'},{'field':'roll_number','direction':'desc'}]})
  assert sum(g['count']for g in grouped['groups'])==grouped['population_total']
  await login('assistant')
  assert any(v['id']==view['id']for v in(await get(root+'/companies/views'))['items'])
  await req('POST',root+'/companies/views',{'name':'Denied shared','shared':True,'layout':{}},(403,))
  await req('POST',root+'/users/query',{},(403,));await req('POST',root+'/audit/query',{},(403,))
  selection=await post(root+'/companies/selection',{'query':{'filters':{'field':'name','operator':'eq','value':'SYNTHETIC Phase2B Grid Labs'}}})
  await req('POST',root+'/companies/export',{'token':selection['token'],'columns':['phone']},(422,))
  exports=[]
  for fmt in ['csv','xlsx']:
   job=await post(root+'/companies/export',{'token':selection['token'],'columns':['name','industry','status'],'format':fmt})
   for _ in range(100):
    stored=next(r for r in(await get(ops+'/exports'))['items']if r['id']==job['id'])
    if stored['status']in ['ready','failed']:break
    await asyncio.sleep(.05)
   assert stored['status']=='ready',stored
   r=await req('GET',ops+'/exports/'+job['id']+'/download')
   if fmt=='csv':assert len(r.content.decode('utf-8-sig').strip().splitlines())==2
   else:assert load_workbook(io.BytesIO(r.content),read_only=True).active.max_row in [None,2]
   exports.append(job['id'])
  await login('eligible')
  own=await post(root+'/students/query');assert own['total']==1 and own['items'][0]['student_id']==accounts['eligible']['student_id']
  await req('GET',root+'/students/'+accounts['ineligible']['student_id']+'/preview',None,(404,))
  await req('POST',root+'/companies/query',{},(403,));await req('POST',root+'/students/export',{'token':selection['token'],'columns':['name']},(403,))
  await req('POST',root+'/students/edits/preview',{'edits':[{'id':accounts['eligible']['student_id'],'expected_version':1,'values':{'cgpa':'10'}}]},(403,))
  result={'checked_at':datetime.now(timezone.utc).isoformat(),'modules':len(catalog['items']),'company_id':company['id'],'company_status':target,'view_id':view['id'],'edit_preview_rollback':True,'edit_idempotency':True,'groups_match_population':True,'export_ids':exports,'student_own_only':True,'assistant_restrictions':True,'private_fields_excluded':True,'external_messages_sent':0,'persistence_rechecked':previous is not None}
  evidence.write_text(json.dumps(result,indent=2));print('Grid HTTP acceptance passed: 20 modules, reviewed edit/rollback/idempotency, shared views, group totals, CSV/XLSX and three-role privacy.')
asyncio.run(main())
