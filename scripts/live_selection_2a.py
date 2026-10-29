"""Local HTTP acceptance scenario: live preview, templates, frozen shortlist, exports and application."""
import asyncio,io,json,secrets
from datetime import datetime,timedelta,timezone
from pathlib import Path
import httpx
from openpyxl import load_workbook
async def run():
 accounts=json.loads(Path('.runtime/phase-test-accounts.json').read_text());ops='/v1/operations';out=Path('.runtime/phase2a-e2e.json');stamp=datetime.now(timezone.utc)
 async with httpx.AsyncClient(base_url='http://127.0.0.1:8018/api',timeout=120)as c:
  async def login(role):
   r=await c.post('/auth/login',json={key:accounts[role][key]for key in ['email','password']});r.raise_for_status();c.headers['Authorization']='Bearer '+r.json()['access_token']
  async def request(method,path,data=None,code=None):
   r=await c.request(method,path,json=data)
   assert r.status_code in ([code]if code else[200,201,202]),f'{path}: {r.status_code}: {r.text[:300]}'
   return r
  async def get(path):return(await request('GET',path)).json()
  async def post(path,data=None):return(await request('POST',path,data or {})).json()
  await login('officer')
  if out.exists():
   saved=json.loads(out.read_text());detail=await get(ops+'/shortlists/'+saved['shortlist_id']);assert detail['finalized']and detail['approved_at']
   preview=await post(ops+'/exports',{'shortlist_id':saved['shortlist_id'],'fields':['name','roll_number'],'format':'csv','preview_only':True});assert preview['status']=='preview'and preview['row_count']==1
   await login('eligible');assert (await get(ops+'/opportunities?view=applied'))['total']>=1
   assert any(row['id']==saved['application_id']for row in(await get(ops+'/applications'))['items'])
   saved['persistence_rechecked_at']=stamp.isoformat();out.write_text(json.dumps(saved,indent=2));print('Phase 2.A persistence recheck passed: approval, frozen membership and application retained.');return
  companies=(await get(ops+'/companies'))['items'];company=next(row for row in companies if row['name']=='SYNTHETIC Phase2 Lifecycle Labs')
  contacts=(await get(ops+'/companies/'+company['id']))['contacts'];hr=contacts[0]
  code='2A-'+secrets.token_hex(4)
  job=await post(ops+'/jobs',{'company_id':company['id'],'job_title':'SYNTHETIC Phase2A Engineer','job_code':code,'description':'Synthetic eligibility, review and application acceptance scenario.','fixed_compensation':'800000','variable_compensation':'0','vacancies':10,'application_deadline':(stamp+timedelta(days=10)).isoformat(),'recruitment_process':'Aptitude assessment, technical interview, HR interview','status':'open','minimum_class10_percentage':'70','minimum_class12_percentage':'70','minimum_degree_cgpa':'7','maximum_active_backlogs':0})
  drive=await post(ops+'/drives/wizard',{'drive':{'company_id':company['id'],'hr_contact_id':hr['id'],'title':'SYNTHETIC Phase2A acceptance '+code,'academic_year':'2026-2027','application_start':(stamp-timedelta(days=1)).isoformat(),'application_end':(stamp+timedelta(days=10)).isoformat(),'scheduled_at':(stamp+timedelta(days=12)).isoformat()},'job_opening_ids':[job['id']],'publish':False})
  role=(await get(ops+'/drives/'+drive['id']))['roles'][0];rule=role['rule']
  existing=(await get('/students?q=SYNTHETIC%20Phase2A%20Missing'))['items']
  if not existing:await post('/students',{'full_name':'SYNTHETIC Phase2A Missing Records','roll_number':'SYN-2A-MISSING','registration_number':'SYN-2A-MISSING'})
  preview=await post(ops+'/rule-sets/'+rule['rule_set_id']+'/preview',{'baseline_version_id':rule['id'],'expression':rule['expression']})
  assert preview['counts']['eligible']==1 and preview['counts']['ineligible']==1 and preview['counts']['pending']>=1,preview
  await post(ops+'/rule-versions/'+rule['id']+'/evaluate')
  filtered=await get(ops+'/rule-versions/'+rule['id']+'/students?outcome=eligible&filter=%7B%22field%22%3A%22degree_cgpa%22%2C%22operator%22%3A%22gte%22%2C%22value%22%3A7%7D')
  assert filtered['total']==1 and filtered['items'][0]['reasons']
  template=await post(ops+'/rule-sets/'+rule['rule_set_id']+'/clone',{'name':'SYNTHETIC Phase2A company preset '+code,'version_id':rule['id']})
  shortlist=await post(ops+'/shortlists',{'name':'SYNTHETIC Phase2A approved '+code,'job_role_id':role['id'],'rule_version_id':rule['id'],'student_ids':[accounts['eligible']['student_id']]})
  shortlist=await post(ops+'/shortlists/'+shortlist['id']+'/action',{'action':'approve','expected_version':1})
  exports=[]
  for fmt in ['xlsx','csv']:
   export=await post(ops+'/exports',{'shortlist_id':shortlist['id'],'format':fmt,'fields':['name','roll_number','degree_cgpa']})
   for _ in range(50):
    jobs=await get(ops+'/exports');job_state=next(row for row in jobs['items']if row['id']==export['id'])
    if job_state['status']=='ready':break
    await asyncio.sleep(.1)
   r=await request('GET',ops+'/exports/'+export['id']+'/download')
   if fmt=='xlsx':assert load_workbook(io.BytesIO(r.content)).active.max_row==2
   else:assert len(r.text.strip().splitlines())==2
   exports.append(export['id'])
  drive=await post(ops+'/drives/'+drive['id']+'/status',{'status':'approved','expected_version':1})
  drive=await post(ops+'/drives/'+drive['id']+'/status',{'status':'published','expected_version':drive['record_version']})
  await login('eligible')
  opportunity=next(row for row in(await get(ops+'/opportunities'))['items']if row['job_role']['id']==role['id']);assert opportunity['eligibility']['outcome']=='eligible'
  application=await post(ops+'/job-roles/'+role['id']+'/apply',{'idempotency_key':'synthetic-2a-'+code})
  replay=await post(ops+'/job-roles/'+role['id']+'/apply',{'idempotency_key':'synthetic-2a-'+code});assert replay['id']==application['id']
  await request('POST',ops+'/job-roles/'+role['id']+'/apply',{},409)
  await login('ineligible');await request('POST',ops+'/job-roles/'+role['id']+'/apply',{},422)
  await login('assistant')
  await get(ops+'/shortlists/'+shortlist['id'])
  export=await post(ops+'/exports',{'shortlist_id':shortlist['id'],'format':'csv','fields':['name','roll_number']})
  await request('POST',ops+'/shortlists/'+shortlist['id']+'/action',{'action':'reopen','expected_version':2,'reason':'Unauthorized'},403)
  await request('POST',ops+'/exports',{'shortlist_id':shortlist['id'],'fields':['contact_number']},403)
  await request('PUT','/institution',{'name':'Unauthorized'},403)
  result={'checked_at':stamp.isoformat(),'drive_id':drive['id'],'rule_id':rule['id'],'rule_set_id':rule['rule_set_id'],'template_id':template['rule_set']['id'],'shortlist_id':shortlist['id'],'application_id':application['id'],'preview_counts':preview['counts'],'snapshot_hash':preview['academic_snapshot_hash'],'export_ids':exports,'idempotent_replay':True,'duplicate_rejected':True,'ineligible_blocked':True,'assistant_restrictions_checked':True,'external_messages_sent':0}
  out.write_text(json.dumps(result,indent=2));print('Phase 2.A HTTP workflow passed: three-way preview, template, filtered shortlist approval, XLSX/CSV, publication, application and role restrictions.')
asyncio.run(run())
