import asyncio
import pytest
from .conftest import sign_in,ident
from .test_student360 import post,OWN,PEER
from .test_operations_1b import eligible_student,recruiting_setup,ROOT
pytestmark=pytest.mark.asyncio
async def test_student_preview_uses_fresh_academics_without_prior_profile_open(client):
 from decimal import Decimal
 from .test_operations_1b import eligible_student
 await eligible_student(client)
 preview=(await client.get('/api/v1/grids/students/'+OWN+'/preview')).json()
 assert Decimal(str(preview['cgpa']))==Decimal('8') and preview['active_backlogs']==0
GRID='/api/v1/grids'
async def test_grid_catalog_projections_and_role_isolation(client):
 await sign_in(client)
 catalog=(await client.get(GRID+'/catalog')).json()['items']
 assert {'students','academics','companies','users','audit'} <= {item['id']for item in catalog}
 assert len({item['id']for item in catalog})==len(catalog)
 for item in catalog:
  response=await client.post(GRID+'/'+item['id']+'/query',json={})
  assert response.status_code==200,(item['id'],response.text)
  forbidden={'password_hash','identity','confidential_comments','authorized_notes','phone','email','evidence_document_id'}
  if item['id']=='users':forbidden.remove('email')
  assert not forbidden&set(c['field']for c in response.json()['columns'])
 await sign_in(client,'student')
 rows=(await client.post(GRID+'/students/query',json={})).json();assert rows['total']==1 and rows['items'][0]['id']==OWN
 assert(await client.get(GRID+'/students/'+PEER+'/preview')).status_code==404
 assert(await client.post(GRID+'/users/query',json={})).status_code==403
 assert(await client.post(GRID+'/audit/query',json={})).status_code==403
 await sign_in(client,'assistant')
 assert(await client.post(GRID+'/users/query',json={})).status_code==403
 assert(await client.post(GRID+'/audit/query',json={})).status_code==403

async def test_server_filter_sort_groups_and_selection_guard(client):
 await sign_in(client)
 result=(await client.post(GRID+'/students/query',json={'sorts':[{'field':'name','direction':'desc'},{'field':'roll_number','direction':'asc'}],'filters':{'op':'or','children':[{'field':'name','operator':'contains','value':'Own'},{'field':'roll_number','operator':'eq','value':'A2'}]},'group':'status','size':1})).json()
 assert result['total']==2 and result['groups'][0]['count']==2
 token=await post(client,GRID+'/students/selection',{'query':{}});assert token['count']==2
 await post(client,'/api/students',{'full_name':'New snapshot student','roll_number':'NEW','registration_number':'NEW'})
 # Existing selected rows remain stable when unrelated new rows are added; changes to a selected row invalidate.
 await client.patch('/api/v1/students/'+OWN+'?expected_version=1',json={'first_name':'Changed','last_name':'Student'})
 response=await client.post(GRID+'/students/export',json={'token':token['token'],'columns':['name']})
 assert response.status_code==409,response.text
 invalid=await client.post(GRID+'/students/query',json={'sorts':[{'field':'password_hash','direction':'asc'}]});assert invalid.status_code==422
 invalid=await client.post(GRID+'/students/query',json={'filters':{'field':'identity','operator':'contains','value':'x'}});assert invalid.status_code==422

async def test_personal_shared_views_and_reviewed_edits(client):
 await sign_in(client)
 company=await post(client,ROOT+'/companies',{'name':'SYNTHETIC Grid Company','website':'https://grid.synthetic.invalid'})
 view=await post(client,GRID+'/companies/views',{'name':'Team review','shared':True,'layout':{'columns':['name','status'],'widths':{'name':240},'pins':{'name':'left'},'density':'compact','query':{}}})
 await sign_in(client,'assistant')
 assert (await client.get(GRID+'/companies/views')).json()['items'][0]['id']==view['id']
 assert(await client.post(GRID+'/companies/views',json={'name':'Unapproved','shared':True,'layout':{}})).status_code==403
 preview=await post(client,GRID+'/companies/edits/preview',{'edits':[{'id':company['id'],'expected_version':1,'values':{'status':'active'}}]})
 assert (await client.get(ROOT+'/companies/'+company['id'])).json()['status']=='prospect'
 confirmed=await post(client,GRID+'/companies/edits/'+preview['token']+'/confirm',{});assert confirmed['changes'][0]['after']['status']=='active'
 replay=await post(client,GRID+'/companies/edits/'+preview['token']+'/confirm',{});assert replay['already_committed']
 assert(await client.post(GRID+'/students/edits/preview',json={'edits':[{'id':OWN,'expected_version':1,'values':{'cgpa':10}}]})).status_code==403
 await sign_in(client,'otherofficer')
 assert(await client.post(GRID+'/companies/edits/'+preview['token']+'/confirm',json={})).status_code==404
 assert (await client.post(GRID+'/companies/query',json={})).json()['total']==1 # foreign fixture only


async def test_private_fields_are_absent_from_queries_filters_and_previews(client):
 await sign_in(client)
 response=await client.put('/api/v1/student-field-permissions',json={'role':'assistant','section':'semesters','field':'cgpa','can_edit':False,'privacy':'confidential'})
 assert response.status_code==200,response.text
 await sign_in(client,'assistant')
 data=(await client.post(GRID+'/students/query',json={})).json()
 assert 'cgpa'not in {c['field']for c in data['columns']}
 assert all('cgpa'not in row for row in data['items'])
 assert(await client.post(GRID+'/students/query',json={'filters':{'field':'cgpa','operator':'gte','value':0}})).status_code==422
 assert 'cgpa'not in(await client.get(GRID+'/students/'+OWN+'/preview')).json()
 assert(await client.post('/api/v1/custom-reports/run',json={'dataset':'students','columns':['name','cgpa']})).status_code==422
 assert(await client.post(GRID+'/students/query',json={'aggregates':[{'field':'cgpa','function':'average'}]})).status_code==422

async def test_atomic_batch_stale_review_and_date_numeric_filters(client):
 await sign_in(client)
 first=await post(client,ROOT+'/companies',{'name':'SYNTHETIC First grid company','website':'https://first-grid.synthetic.invalid'})
 second=await post(client,ROOT+'/companies',{'name':'SYNTHETIC Second grid company','website':'https://second-grid.synthetic.invalid'})
 preview=await post(client,GRID+'/companies/edits/preview',{'edits':[{'id':row['id'],'expected_version':1,'values':{'status':'active'}}for row in [first,second]]})
 newer=await post(client,GRID+'/companies/edits/preview',{'edits':[{'id':second['id'],'expected_version':1,'values':{'status':'contacted'}}]})
 await post(client,GRID+'/companies/edits/'+newer['token']+'/confirm',{})
 assert(await client.post(GRID+'/companies/edits/'+preview['token']+'/confirm',json={})).status_code==409
 assert (await client.get(ROOT+'/companies/'+first['id'])).json()['status']=='prospect'
 assert(await client.post(GRID+'/companies/query',json={'filters':{'field':'updated_at','operator':'after','value':'2020-01-01'}})).status_code==200
 assert(await client.post(GRID+'/companies/query',json={'filters':{'field':'name','operator':'gt','value':{'sql':'bad'}}})).status_code==422

async def test_report_grids_and_safe_selection_exclusions(client):
 await eligible_student(client)
 await recruiting_setup(client)
 for kind in ['company','department','batch','eligible_applied','conversion','attendance','round_results','selection','offers_issued','offers_accepted','placed','not_placed','packages']:
  data=await client.post(GRID+'/report_'+kind+'/query',json={'size':1})
  assert data.status_code==200,(kind,data.text)
  assert 'confidential_comments'not in {c['field']for c in data.json()['columns']}
 token=await post(client,GRID+'/students/selection',{'query':{}})
 from backend.app.grids.router import exclude_rows
 assert len(exclude_rows([{'id':OWN},{'id':PEER}],[PEER]))==1
 await sign_in(client,'student')
 assert(await client.post(GRID+'/students/export',json={'token':token['token'],'columns':['name']})).status_code==403
 assert(await client.post(GRID+'/report_company/query',json={})).status_code==403
