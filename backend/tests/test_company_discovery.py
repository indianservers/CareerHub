import pytest
from .conftest import sign_in
from backend.app.core import settings
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/company-discovery'
async def test_discovery_lifecycle_and_tenant(client,monkeypatch):
 monkeypatch.setattr(settings(),'company_discovery_demo',True)
 await sign_in(client)
 result=await client.post(ROOT+'/search',json={'provider':'demo','filters':{'city':'Hyderabad'}})
 assert result.status_code==200,result.text
 item=result.json()['items'][0]
 response=await client.post(ROOT+'/prospects',json={'token':item['token']});assert response.status_code==201,response.text
 row=response.json()
 duplicate=await client.post(ROOT+'/prospects',json={'token':item['token']});assert duplicate.json()['id']==row['id']
 changed=await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':1,'notes':'Officer research','tags':['Software'],'status':'researching','overrides':{'name':'Officer edited name'}})
 assert changed.status_code==200,changed.text
 fresh=await client.post(ROOT+'/prospects/'+row['id']+'/refresh',json={'expected_version':2});assert fresh.status_code==200,fresh.text
 assert fresh.json()['effective_profile']['name']=='Officer edited name'
 converted=await client.post(ROOT+'/prospects/'+row['id']+'/convert',json={'expected_version':3});assert converted.status_code==200,converted.text
 retry=await client.post(ROOT+'/prospects/'+row['id']+'/convert',json={'expected_version':3});assert retry.json()['company_id']==converted.json()['company_id'] and retry.json()['already_converted']
 await sign_in(client,'otherofficer');assert (await client.get(ROOT+'/prospects/'+row['id'])).status_code==404
 await sign_in(client,'student')
 for path in ['/capabilities','/prospects','/integration','/usage','/saved-searches']:assert (await client.get(ROOT+path)).status_code==403
 assert (await client.post(ROOT+'/search',json={'provider':'demo'})).status_code==403
async def test_missing_provider_and_import(client,monkeypatch):
 await sign_in(client,'assistant');monkeypatch.setattr(settings(),'crunchbase_api_key',None)
 assert (await client.get(ROOT+'/integration')).status_code==403
 assert (await client.post(ROOT+'/search',json={})).status_code==503
 response=await client.post(ROOT+'/import/preview',files={'file':('prospects.csv',b'Company Name,Website,Founded Year,Notes\nImport Example,https://import.example.test,2021,Research this\n','text/csv')})
 assert response.status_code==200,response.text
 data=response.json();assert data['can_commit']
 committed=await client.post(ROOT+'/import/'+data['id']+'/commit');assert committed.status_code==200,committed.text
 assert (await client.post(ROOT+'/import/'+data['id']+'/commit')).json()==committed.json()
 errors=await client.post(ROOT+'/import/preview',files={'file':('bad.csv',b'Company Name,Website,Founded Year\nBad,javascript:alert(1),not-a-year\n','text/csv')})
 assert errors.status_code==200 and not errors.json()['can_commit']
 assert (await client.post(ROOT+'/import/'+errors.json()['id']+'/commit')).status_code==422

async def test_cursors_searches_archive_and_bulk_permissions(client,monkeypatch):
 monkeypatch.setattr(settings(),'company_discovery_demo',True)
 await sign_in(client)
 first=(await client.post(ROOT+'/search',json={'provider':'demo','size':2})).json()
 assert first['next_cursor']
 next_page=await client.post(ROOT+'/search',json={'provider':'demo','size':2,'cursor':first['next_cursor']});assert next_page.status_code==200
 assert next_page.json()['items'][0]['external_id']!=first['items'][0]['external_id']
 assert (await client.post(ROOT+'/search',json={'provider':'demo','size':3,'cursor':first['next_cursor']})).status_code==422
 saved=(await client.post(ROOT+'/prospects',json={'token':first['items'][0]['token']})).json()
 id=saved['id']
 assert (await client.post(ROOT+'/prospects/bulk',json={'items':[{'id':id,'record_version':1}],'tags':['review']})).status_code==200
 assert (await client.patch(ROOT+'/prospects/'+id,json={'expected_version':1,'status':'archived'})).status_code==409
 archived=await client.patch(ROOT+'/prospects/'+id,json={'expected_version':2,'status':'archived'});assert archived.status_code==200
 assert (await client.get(ROOT+'/prospects')).json()['total']==0
 restored=await client.post(ROOT+'/prospects/'+id+'/restore',json={'expected_version':3});assert restored.status_code==200
 search=await client.post(ROOT+'/saved-searches',json={'name':'Hyderabad','query':{'provider':'demo','filters':{'city':'Hyderabad'}}});assert search.status_code==201
 search=search.json()
 assert (await client.patch(ROOT+'/saved-searches/'+search['id'],json={'name':'Updated','query':{'provider':'demo'},'expected_version':1})).status_code==200
 await sign_in(client,'assistant')
 assert (await client.get(ROOT+'/saved-searches')).json()['items']==[]
 assert (await client.delete(ROOT+'/saved-searches/'+search['id'])).status_code==404
 from .conftest import ident
 assert (await client.post(ROOT+'/prospects/bulk',json={'items':[{'id':id,'record_version':4}],'owner_id':ident('assistant')})).status_code==403
 assert (await client.post(ROOT+'/prospects/bulk',json={'items':[{'id':id,'record_version':4}],'tags':['x'*61]})).status_code==422

async def test_import_mapping_xlsx_formulas_and_cross_college_commit(client):
 import io
 from openpyxl import Workbook
 await sign_in(client)
 headers={'file':('mapped.csv',b'Employer,Site,Founded\nMapped Co,https://mapped.example.test,2021\n','text/csv')}
 response=await client.post(ROOT+'/import/preview',files=headers,data={'mapping':'{"Employer":"name","Site":"website","Founded":"founded_year"}'})
 assert response.status_code==200 and response.json()['can_commit'],response.text
 id=response.json()['id']
 columns=await client.post(ROOT+'/import/columns',files=headers);assert columns.status_code==200
 assert 'Employer' in columns.json()['columns']
 await sign_in(client,'otherofficer');assert (await client.post(ROOT+'/import/'+id+'/commit')).status_code==404
 await sign_in(client)
 book=Workbook();sheet=book.active;sheet.title='Company prospects';sheet.append(['Company Name','Website']);sheet.append(['=HYPERLINK("https://bad.example.test")','https://sheet.example.test']);out=io.BytesIO();book.save(out)
 assert (await client.post(ROOT+'/import/preview',files={'file':('bad.xlsx',out.getvalue(),'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')})).status_code==422
 template=await client.get(ROOT+'/import/template?format=xlsx');assert template.status_code==200
 from openpyxl import load_workbook
 assert 'Company prospects' in load_workbook(io.BytesIO(template.content)).sheetnames

async def test_live_retention_is_explicit_and_tokens_cannot_cross_users(client,monkeypatch):
 from types import SimpleNamespace
 from .conftest import ident
 from backend.app.discovery.router import signed
 record={'provider':'crunchbase','external_id':ident('external'),'profile':{'name':'Source Example','website':'https://source.example.test'},'fetched_at':'2026-10-30T12:00:00+00:00'}
 token=signed(record,'discovery-result',SimpleNamespace(id=ident('officer'),institution_id=ident('campus-a')))
 await sign_in(client)
 monkeypatch.setattr(settings(),'crunchbase_retention_allowed',False)
 assert (await client.post(ROOT+'/prospects',json={'token':token})).status_code==403
 monkeypatch.setattr(settings(),'crunchbase_retention_allowed',True);monkeypatch.setattr(settings(),'crunchbase_display_allowed',True)
 saved=await client.post(ROOT+'/prospects',json={'token':token});assert saved.status_code==201
 await sign_in(client,'assistant');assert (await client.post(ROOT+'/prospects',json={'token':token})).status_code==422

async def test_duplicate_domain_links_existing_company_and_conversion_validation(client,monkeypatch):
 from types import SimpleNamespace
 from .conftest import ident
 from backend.app.discovery.router import signed
 await sign_in(client)
 company=await client.post('/api/v1/operations/companies',json={'name':'Existing Domain','website':'https://www.match.example.test/path'})
 assert company.status_code==201,company.text
 record={'provider':'manual','external_id':'domain-test','profile':{'name':'Different source name','website':'https://match.example.test'},'fetched_at':'2026-10-30T12:00:00+00:00'}
 token=signed(record,'discovery-result',SimpleNamespace(id=ident('officer'),institution_id=ident('campus-a')))
 row=(await client.post(ROOT+'/prospects',json={'token':token})).json()
 response=await client.post(ROOT+'/prospects/'+row['id']+'/convert',json={'expected_version':1});assert response.status_code==409,response.text
 response=await client.post(ROOT+'/prospects/'+row['id']+'/convert',json={'expected_version':1,'fields':{'name':'x'}});assert response.status_code==422
 linked=await client.post(ROOT+'/prospects/'+row['id']+'/convert',json={'expected_version':1,'company_id':company.json()['id']});assert linked.status_code==200,linked.text
 assert linked.json()['company_id']==company.json()['id']

async def test_provider_normalization_capabilities_timeouts_rate_limits_and_retries(monkeypatch):
 import httpx
 from pydantic import SecretStr
 from fastapi import HTTPException
 from backend.app.discovery import providers as p
 from backend.app.discovery.schemas import Filters
 from .conftest import ident
 record={'uuid':ident('provider'),'properties':{'identifier':{'value':'Source Company','permalink':'source-company'},'website_url':'https://source.example.test','location_identifiers':[{'location_type':'city','value':'Hyderabad'}],'funding_total':{'value':1000000,'currency':'usd'},'founded_on':{'value':'2021-01-01'},'num_employees_enum':'c_00011_00050'}}
 normalized=p.normalize(record)['profile'];assert normalized['founded_year']==2021 and normalized['city']=='Hyderabad' and normalized['company_type']=='unknown'
 assert 'hiring' not in str(normalized.keys()) and normalized['funding_amount']==1000000
 incomplete=p.normalize({'uuid':ident('unknown-currency'),'properties':{'identifier':{'value':'Unknown currency'},'funding_total':{'value':10}}})['profile']
 assert incomplete['funding_currency'] is None
 assert p.normalize({'uuid':ident('malformed-optional'),'properties':{'identifier':{'value':'Missing facts'},'categories':['bad'],'website_url':17}})['profile']['website'] is None
 with pytest.raises(HTTPException) as error:p.validate(Filters(company_type='startup'),'crunchbase','relevance')
 assert error.value.status_code==422
 monkeypatch.setattr(settings(),'crunchbase_api_key',SecretStr('synthetic-private-key'));monkeypatch.setattr(settings(),'crunchbase_display_allowed',True)
 real=httpx.AsyncClient;calls=[];mode='retry'
 def transport(request):
  calls.append(request)
  assert request.headers['X-cb-user-key']=='synthetic-private-key' and 'synthetic-private-key' not in str(request.url)
  if mode=='timeout':raise httpx.ReadTimeout('timeout')
  if mode=='rate':return httpx.Response(429,headers={'Retry-After':'90'})
  if mode=='auth':return httpx.Response(403,json={'detail':'synthetic-private-key'})
  if len(calls)==1:return httpx.Response(503)
  return httpx.Response(200,json={'entities':[record]})
 monkeypatch.setattr(p.httpx,'AsyncClient',lambda **kw:real(transport=httpx.MockTransport(transport),**kw))
 count=0
 async def budget():
  nonlocal count;count+=1
 result=await p.Crunchbase().search(Filters(), 'rank',1,None,budget)
 assert len(result['items'])==1 and result['next']==record['uuid'] and count==2
 assert calls[-1].url.path=='/v4/data/searches/organizations'
 mode='rate'
 with pytest.raises(HTTPException) as e:await p.Crunchbase().details(record['uuid'],budget)
 assert e.value.status_code==429 and e.value.headers['Retry-After']=='90'
 mode='timeout'
 with pytest.raises(HTTPException) as e:await p.Crunchbase().details(record['uuid'],budget)
 assert e.value.status_code==504
 mode='auth'
 with pytest.raises(HTTPException) as e:await p.Crunchbase().details(record['uuid'],budget)
 assert 'synthetic-private-key' not in str(e.value.detail)

async def test_ai_missing_and_strict_structured_validation(client,monkeypatch):
 from backend.app.discovery.router import Interpretation
 from backend.app.discovery.providers import validate
 from pydantic import ValidationError
 from fastapi import HTTPException
 await sign_in(client)
 monkeypatch.setattr(settings(),'discovery_ai_url','')
 assert (await client.post(ROOT+'/interpret',json={'text':'Find Hyderabad startups'})).status_code==503
 parsed=Interpretation.model_validate({'filters':{'city':'Hyderabad','founded_min':2021},'unsupported':['exact employee range']})
 assert parsed.unsupported and parsed.filters.founded_min==2021
 with pytest.raises(ValidationError):Interpretation.model_validate({'filters':{'sql':'DROP TABLE companies'},'companies':['Invented']})
 with pytest.raises(HTTPException):validate(parsed.filters,'crunchbase','relevance')
 with pytest.raises(ValidationError):Interpretation.model_validate({'filters':{'founded_min':2024,'founded_max':2020}})

async def test_per_user_budget_prevents_unbounded_fetch(client,monkeypatch):
 monkeypatch.setattr(settings(),'company_discovery_demo',True);monkeypatch.setattr(settings(),'discovery_requests_per_minute',1)
 await sign_in(client)
 assert (await client.post(ROOT+'/search',json={'provider':'demo'})).status_code==200
 assert (await client.post(ROOT+'/search',json={'provider':'demo'})).status_code==429

async def test_live_api_uses_shared_budget_and_documented_combined_predicates(client,monkeypatch):
 import httpx,json
 from pydantic import SecretStr
 from backend.app.discovery import providers as p
 from .conftest import ident
 await sign_in(client)
 monkeypatch.setattr(settings(),'crunchbase_api_key',SecretStr('synthetic-key'));monkeypatch.setattr(settings(),'crunchbase_display_allowed',True)
 monkeypatch.setattr(settings(),'auth_database_url',None)
 real=httpx.AsyncClient;requests=[]
 def send(request):
  requests.append(json.loads(request.content));return httpx.Response(200,json={'entities':[{'uuid':ident('provider-api'),'properties':{'identifier':{'value':'Provider Name','permalink':'provider-name'}}}]})
 monkeypatch.setattr(p.httpx,'AsyncClient',lambda **kw:real(transport=httpx.MockTransport(send),**kw))
 response=await client.post(ROOT+'/search',json={'filters':{'keyword':'Provider','funding_stage':'seed','funding_from':'2021-01-01','operating_status':'active','founded_min':2020},'size':2})
 assert response.status_code==200,response.text
 predicates={(x['field_id'],x['operator_id']) for x in requests[0]['query']}
 assert ('identifier','contains') in predicates and ('last_funding_type','includes') in predicates and ('last_funding_at','gte') in predicates and ('founded_on','gte') in predicates
 assert response.json()['items'][0]['profile']['funding_amount'] is None

async def test_student_direct_api_matrix_and_url_validation(client):
 from .conftest import ident
 from backend.app.discovery.schemas import Profile
 from pydantic import ValidationError
 await sign_in(client,'student')
 id=ident('unknown')
 for method,path,data in [('POST','/prospects',{'token':'x'}),('PATCH','/prospects/'+id,{'expected_version':1,'notes':'x'}),('POST','/prospects/'+id+'/convert',{'expected_version':1}),('POST','/prospects/'+id+'/restore',{'expected_version':1}),('POST','/prospects/'+id+'/refresh',{'expected_version':1}),('POST','/saved-searches',{'name':'x','query':{}}),('DELETE','/saved-searches/'+id,None),('POST','/import/'+id+'/commit',{})]:
  result=await client.request(method,ROOT+path,json=data);assert result.status_code==403,(method,path,result.text)
 for url in ['javascript:alert(1)','http://127.0.0.1/','https://user:password@example.test','https://localhost/','file:///etc/passwd']:
  with pytest.raises(ValidationError):Profile(name='Unsafe URL',website=url)

async def test_removed_search_can_be_recreated_without_permanent_deletion(client):
 await sign_in(client)
 record=(await client.post(ROOT+'/saved-searches',json={'name':'Reusable','query':{}})).json()
 assert (await client.delete(ROOT+'/saved-searches/'+record['id'])).status_code==200
 assert (await client.get(ROOT+'/saved-searches')).json()['items']==[]
 new=await client.post(ROOT+'/saved-searches',json={'name':'Reusable','query':{}})
 assert new.status_code==201 and new.json()['id']==record['id']

async def test_ai_service_contract_is_read_only_and_requires_review(client,monkeypatch):
 import httpx,json
 from backend.app.discovery import router as r
 from pydantic import SecretStr
 await sign_in(client)
 monkeypatch.setattr(settings(),'discovery_ai_url','https://classifier.example.test/interpret');monkeypatch.setattr(settings(),'discovery_ai_key',SecretStr('private-classifier-key'))
 real=httpx.AsyncClient;payloads=[]
 def classify(request):
  payloads.append(json.loads(request.content));return httpx.Response(200,json={'filters':{'city':'Hyderabad','founded_min':2021},'unsupported':['exact employee interval']})
 monkeypatch.setattr(r.httpx,'AsyncClient',lambda **kw:real(transport=httpx.MockTransport(classify),**kw))
 result=await client.post(ROOT+'/interpret',json={'text':'Find Hyderabad software startups founded after 2020','provider':'demo'})
 assert result.status_code==200,result.text
 assert result.json()['requires_review'] and not result.json()['executed']
 assert payloads[0]['task']=='interpret_company_filters' and 'students' not in payloads[0] and 'actor' not in payloads[0]
 assert (await client.get(ROOT+'/prospects')).json()['total']==0

async def test_ai_live_reference_ids_are_not_guessed_or_silently_applied(client,monkeypatch):
 import httpx
 from backend.app.discovery import router as r
 await sign_in(client)
 monkeypatch.setattr(settings(),'discovery_ai_url','https://classifier.example.test/interpret')
 real=httpx.AsyncClient
 monkeypatch.setattr(r.httpx,'AsyncClient',lambda **kw:real(transport=httpx.MockTransport(lambda request:httpx.Response(200,json={'filters':{'city':'Hyderabad','company_type':'startup','founded_min':2021,'employee_range':'10–200'},'unsupported':[]})),**kw))
 response=await client.post(ROOT+'/interpret',json={'text':'Hyderabad startups after 2020','provider':'crunchbase'})
 assert response.status_code==200,response.text
 result=response.json();assert result['filters']['city']=='' and result['filters']['company_type']=='' and result['filters']['founded_min']==2021
 assert any('provider picker' in x for x in result['unsupported']) and any('Unsupported company_type' in x for x in result['unsupported'])
 assert result['filters']['employee_range']=='' and any('employee interval' in x for x in result['unsupported'])
 assert not result['executed'] and (await client.get(ROOT+'/prospects')).json()['total']==0
