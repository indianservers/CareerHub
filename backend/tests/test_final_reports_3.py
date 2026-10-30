import io
import pytest
from pypdf import PdfReader
from .conftest import sign_in,ident
from .test_student360 import post,OWN
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/custom-reports'

async def test_custom_reports_full_filter_aggregate_exports_and_templates(client):
 await sign_in(client)
 data={'dataset':'students','columns':['name','roll_number'],'query':{'filters':{'field':'name','operator':'contains','value':'Own'}}}
 result=await post(client,ROOT+'/run',data);assert result['source_rows']==1 and result['items'][0]['name']=='Own Student'
 grouped=await post(client,ROOT+'/run',{**data,'group_by':['status'],'aggregates':[{'field':'name','function':'distinct'}]})
 assert grouped['items'][0]['record_count']==1 and grouped['items'][0]['distinct_name']==1
 for fmt in ['csv','xlsx','pdf']:
  response=await client.post(ROOT+'/run',json={**data,'format':fmt});assert response.status_code==200,response.text
  if fmt=='pdf':assert'Own Student'in PdfReader(io.BytesIO(response.content)).pages[0].extract_text()
  if fmt=='csv':assert'Other Student'not in response.content.decode('utf-8-sig')
 saved=await post(client,ROOT+'/templates',{'name':'Own cohort','report':data})
 assert(await client.get(ROOT+'/templates')).json()['items'][0]['id']==saved['id']
 assert(await client.post(ROOT+'/templates',json={'name':'Own cohort','report':data})).status_code==409
 assert(await client.post(ROOT+'/run',json={**data,'columns':['password_hash']})).status_code==422
 assert(await client.post(ROOT+'/run',json={**data,'aggregates':[{'field':'name','function':'sum'}]})).status_code==422
 assert(await client.post(ROOT+'/run',json={**data,'query':{'filters':{'field':'name; DROP TABLE users','operator':'eq','value':'x'}}})).status_code==422
 await sign_in(client,'otherofficer')
 assert(await client.get(ROOT+'/templates')).json()['items']==[]
 await sign_in(client,'student')
 assert(await client.post(ROOT+'/run',json=data)).status_code==403
 assert(await client.get(ROOT+'/catalog')).status_code==403

async def test_password_change_revokes_every_session_and_requires_current_password(client):
 await sign_in(client,'student')
 old=client.headers['Authorization']
 assert(await client.post('/api/auth/change-password',json={'current_password':'incorrect','new_password':'ChangedPassword456!'})).status_code==400
 assert(await client.get('/api/me')).status_code==200
 response=await client.post('/api/auth/change-password',json={'current_password':'TestPassword123!','new_password':'ChangedPassword456!'})
 assert response.status_code==200,response.text
 assert(await client.get('/api/me')).status_code==401
 assert(await client.post('/api/auth/login',json={'email':'student@test.local','password':'TestPassword123!'})).status_code==401
 assert(await client.post('/api/auth/login',json={'email':'student@test.local','password':'ChangedPassword456!'})).status_code==200

async def test_analytics_empty_cohort_and_role_security(client):
 from backend.app.main import app
 from backend.app.core import db
 async for session in app.dependency_overrides[db]():
  if session.bind.dialect.name=='sqlite':pytest.skip('PostgreSQL percentile_cont analytics is verified by PostgreSQL runner')
 await sign_in(client)
 response=await client.get('/api/v1/analytics');assert response.status_code==200,response.text
 data=response.json();assert data['metrics']['total_students']==2 and data['metrics']['students_placed']==0 and data['metrics']['students_interviewed']==0
 assert data['coverage']['students_without_saved_eligibility']==2
 assert(await client.get('/api/v1/analytics?date_from=2026-12-01&date_to=2026-01-01')).status_code==422
 await sign_in(client,'assistant');assert(await client.get('/api/v1/analytics')).status_code==200
 await sign_in(client,'student');assert(await client.get('/api/v1/analytics')).status_code==403

async def test_grid_aggregates_match_full_filtered_population(client):
 await sign_in(client)
 path='/api/v1/grids/students/query'
 result=await post(client,path,{'size':1,'group':'status','aggregates':[{'field':'name','function':'distinct'}]})
 assert len(result['items'])==1 and result['total']==2 and result['groups'][0]['distinct_name']==2
 result=await post(client,path,{'filters':{'field':'name','operator':'contains','value':'Own'},'aggregates':[{'field':'name','function':'count'}]})
 assert result['groups'][0]['count_name']==1
 assert(await client.post(path,json={'aggregates':[{'field':'name','function':'sum'}]})).status_code==422
 assert(await client.post(path,json={'filters':{'field':'id','operator':'eq','value':"'; DROP TABLE students"}})).status_code==422
 assert(await client.post(path,json={'aggregates':[{'field':[],'function':'sum'}]})).status_code==422

async def test_legacy_report_export_honors_confidential_name_policy(client):
 await sign_in(client)
 r=await client.put('/api/v1/student-field-permissions',json={'role':'assistant','section':'master','field':'first_name','can_edit':False,'privacy':'confidential'});assert r.status_code==200,r.text
 await sign_in(client,'assistant')
 response=await client.get('/api/v1/lifecycle/reports/not_placed?format=csv');assert response.status_code==200,response.text
 assert'Own Student'not in response.text and'Other Student'not in response.text

async def test_export_revocation_blocks_download_and_worker_after_queue(client):
 from backend.app.main import app
 from backend.app.core import db
 from backend.app.operations.models import ExportJob
 from backend.app.grids.worker import run as run_grid_export
 await sign_in(client,'assistant')
 selected=await post(client,'/api/v1/grids/students/selection',{'query':{}})
 response=await client.post('/api/v1/grids/students/export',json={'token':selected['token'],'columns':['name'],'format':'csv'});assert response.status_code==202,response.text
 id=response.json()['id']
 async for session in app.dependency_overrides[db]():
  row=await session.get(ExportJob,id);row.status='ready';row.storage_key='never-download-revoked.csv';await session.commit();bind=session.bind
 await sign_in(client)
 response=await client.put('/api/v1/student-field-permissions',json={'role':'assistant','section':'master','field':'first_name','can_edit':False,'privacy':'confidential'});assert response.status_code==200,response.text
 await sign_in(client,'assistant')
 assert(await client.get('/api/v1/operations/exports/'+id+'/download')).status_code==403
 async for session in app.dependency_overrides[db]():
  row=await session.get(ExportJob,id);row.status='queued';await session.commit()
 await run_grid_export(id,bind)
 async for session in app.dependency_overrides[db]():assert(await session.get(ExportJob,id)).status=='failed'
