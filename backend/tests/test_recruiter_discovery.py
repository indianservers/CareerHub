import pytest
from pydantic import SecretStr
from .conftest import sign_in, ident
from backend.app.core import settings
from backend.app.recruiters.providers import normalized, verification_result, Apollo, Hunter
from backend.app.recruiters.schemas import linkedin, email
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/recruiter-discovery'

async def manual(client,**fields):
    response=await client.post(ROOT+'/prospects',json={'profile':{'name':'Recruiter Example','company_name':'Example Software','company_domain':'example.org',**fields}})
    assert response.status_code==201,response.text
    return response.json()

async def test_demo_lifecycle_duplicate_save_and_tenant(client,monkeypatch):
    monkeypatch.setattr(settings(),'contact_discovery_demo',True)
    await sign_in(client)
    search=await client.post(ROOT+'/search',json={'provider':'demo'});assert search.status_code==200,search.text
    item=search.json()['items'][0];assert item['demo'] and not item['profile']['work_email']
    first=await client.post(ROOT+'/prospects',json={'token':item['token']});assert first.status_code==201,first.text
    row=first.json();assert (await client.post(ROOT+'/prospects',json={'token':item['token']})).json()['id']==row['id']
    assert (await client.post(ROOT+'/billable/preview',json={'ids':[row['id']],'operation':'enrich'})).status_code in {422,503}
    changed=await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':1,'notes':'Useful research','tags':['campus'],'relationship':'connected','employment':'officer_confirmed'});assert changed.status_code==200,changed.text
    detail=(await client.get(ROOT+'/prospects/'+row['id'])).json();assert detail['notes']=='Useful research' and detail['email_verification']=='not_checked' and detail['verification_history'][0]['result']=='officer_confirmed'
    assert (await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':1,'notes':'stale'})).status_code==409
    await sign_in(client,'otherofficer');assert (await client.get(ROOT+'/prospects/'+row['id'])).status_code==404
    assert (await client.post(ROOT+'/prospects',json={'token':item['token']})).status_code==422

async def test_student_denied_assistant_paid_denied_and_missing_credentials(client,monkeypatch):
    await sign_in(client,'student')
    for path in ['/capabilities','/prospects','/integration','/usage','/saved-searches']:assert (await client.get(ROOT+path)).status_code==403
    for path,body in [('/search',{}),('/prospects',{'profile':{'name':'Denied'}}),('/billable/preview',{'ids':[ident('own')],'operation':'enrich'})]:assert (await client.post(ROOT+path,json=body)).status_code==403
    await sign_in(client,'assistant');row=await manual(client)
    assert (await client.post(ROOT+'/billable/preview',json={'ids':[row['id']],'operation':'verify'})).status_code==403
    assert (await client.get(ROOT+'/integration')).status_code==403
    monkeypatch.setattr(settings(),'apollo_api_key',None)
    assert (await client.post(ROOT+'/search',json={})).status_code==503
    assert (await client.post(ROOT+'/search',json={'filters':{'function':'HR'}})).status_code==422
    assert (await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':1,'owner_id':ident('officer')})).status_code==403

async def test_contact_normalization_never_leaks_private_or_search_paid_fields():
    raw={'id':'abc','first_name':'Jane','last_name_obfuscated':'D***','name':'Jane Doe','email':'jane@business.org','personal_emails':['private@gmail.com'],'phone_numbers':[{'number':'secret'}],'has_email':True,'title':'Campus Recruiter','organization':{'name':'Business','primary_domain':'business.org'},'linkedin_url':'https://www.linkedin.com/in/jane/?trk=tracking'}
    search=normalized(raw);assert search['name']=='Jane D***' and search['work_email'] is None and search['work_phone'] is None and search['name_obfuscated']
    enriched=normalized(raw,True);assert enriched['work_email']=='jane@business.org' and enriched['work_phone'] is None
    assert normalized({**raw,'email':'private@gmail.com'},True)['work_email'] is None
    assert normalized({**raw,'email_status':'extrapolated'},True)['work_email'] is None
    assert linkedin(raw['linkedin_url'])=='https://www.linkedin.com/in/jane'
    assert email(' Person.Name+campus@Business.ORG ')=='person.name+campus@business.org'
    for url in ['https://linkedin.com.evil.org/in/x','http://linkedin.com/in/x','https://linkedin.com/feed','javascript:alert(1)']:
        with pytest.raises(ValueError):linkedin(url)

async def test_verification_mapping_and_fixture_guard(monkeypatch):
    for status,result in [('valid','deliverable'),('invalid','undeliverable'),('accept_all','catch_all'),('unknown','unknown'),('disposable','unknown')]:
        v=verification_result({'data':{'status':status}});assert v['result']==result and v['checked_at'] is None
    monkeypatch.setattr(settings(),'hunter_api_key',SecretStr('fixture-key'))
    from fastapi import HTTPException
    with pytest.raises(HTTPException) as e:await Hunter().verify('fiction@demo.example.test')
    assert e.value.status_code==422

async def test_import_mapping_validation_duplicates_commit(client):
    await sign_in(client,'assistant')
    file={'file':('recruiters.csv',b'Person,Company,Email,Notes\nJane Doe,Example Software,jane.doe+campus@example.org,Imported evidence\n','text/csv')}
    response=await client.post(ROOT+'/import/preview',files=file,data={'mapping':'{"Person":"name","Company":"company_name","Email":"work_email","Notes":"notes"}'})
    assert response.status_code==200,response.text
    preview=response.json();assert preview['can_commit'] and preview['rows'][0]['profile']['work_email']=='jane.doe+campus@example.org'
    commit=await client.post(ROOT+'/import/'+preview['id']+'/commit');assert commit.status_code==200,commit.text
    assert (await client.post(ROOT+'/import/'+preview['id']+'/commit')).json()==commit.json()
    row=(await client.get(ROOT+'/prospects/'+commit.json()['ids'][0])).json();assert row['origin']=='imported' and row['email_verification']=='not_checked'
    errors=await client.post(ROOT+'/import/preview',files={'file':('bad.csv',b'Name,Work Email,LinkedIn URL\nBad,invalid,https://evil.org/in/person\n','text/csv')});assert errors.status_code==200 and not errors.json()['can_commit']
    assert (await client.post(ROOT+'/import/'+errors.json()['id']+'/commit')).status_code==422
    await sign_in(client,'otherofficer');assert (await client.post(ROOT+'/import/'+preview['id']+'/commit')).status_code==404

async def test_combined_conversion_idempotent_and_exact_duplicates(client):
    await sign_in(client)
    row=await manual(client,work_email='recruiter.name+campus@example.org')
    preview=await client.get(ROOT+'/prospects/'+row['id']+'/conversion-preview');assert preview.status_code==200 and preview.json()['new_company']['name']=='Example Software'
    converted=await client.post(ROOT+'/prospects/'+row['id']+'/convert',json={'expected_version':1,'confirmed':True});assert converted.status_code==200,converted.text
    again=await client.post(ROOT+'/prospects/'+row['id']+'/convert',json={'expected_version':1,'confirmed':True});assert again.json()['contact_id']==converted.json()['contact_id'] and again.json()['already_linked']
    # Same exact email reuses saved prospect; dots/+tags are not stripped.
    assert (await manual(client,work_email='recruiter.name+campus@example.org'))['id']==row['id']
    distinct=await manual(client,work_email='recruitername@example.org');assert distinct['id']!=row['id']
    linked=await client.post(ROOT+'/prospects/'+distinct['id']+'/convert',json={'expected_version':1,'confirmed':True,'existing_contact_id':converted.json()['contact_id']});assert linked.status_code==200,linked.text
    assert linked.json()['company_id']==converted.json()['company_id']

async def test_verification_durable_paid_claims_and_budgets(client,monkeypatch):
    await sign_in(client);monkeypatch.setattr(settings(),'hunter_api_key',SecretStr('fixture-key'))
    calls=[]
    async def verify(self,address):calls.append(address);return {'result':'deliverable','provider_result':'valid','checked_at':None,'source':'https://hunter.io/email-verifier'}
    monkeypatch.setattr(Hunter,'verify',verify)
    row=await manual(client,work_email='work@business.org')
    quote=await client.post(ROOT+'/billable/preview',json={'ids':[row['id']],'operation':'verify'});assert quote.status_code==200,quote.text
    token=quote.json()['quote'];body={'quote':token,'confirmed':True}
    first=await client.post(ROOT+'/billable/execute',json=body);assert first.status_code==200,first.text
    assert (await client.post(ROOT+'/billable/execute',json=body)).status_code==200
    assert len(calls)==1
    detail=(await client.get(ROOT+'/prospects/'+row['id'])).json();assert detail['email_verification']=='deliverable' and detail['employment']=='unknown'
    monkeypatch.setattr(settings(),'contact_user_daily_credits',1)
    other=await manual(client,name='Other Person',work_email='other@business.org')
    quote=(await client.post(ROOT+'/billable/preview',json={'ids':[other['id']],'operation':'verify'})).json()
    assert (await client.post(ROOT+'/billable/execute',json={'quote':quote['quote'],'confirmed':True})).status_code==429

async def test_paid_failures_are_retained_and_not_retried(client,monkeypatch):
    from fastapi import HTTPException
    await sign_in(client);monkeypatch.setattr(settings(),'hunter_api_key',SecretStr('fixture-key'));calls=[]
    async def verify(self,address):
        calls.append(address)
        if address.startswith('bad'):raise HTTPException(502,'timeout')
        return {'result':'catch_all','provider_result':'accept_all','checked_at':None,'source':None}
    monkeypatch.setattr(Hunter,'verify',verify)
    a=await manual(client,work_email='bad@business.org');b=await manual(client,name='Good Recruiter',work_email='good@business.org')
    quote=(await client.post(ROOT+'/billable/preview',json={'ids':[a['id'],b['id']],'operation':'verify'})).json()
    body={'quote':quote['quote'],'confirmed':True}
    first=await client.post(ROOT+'/billable/execute',json=body);assert first.status_code==200,first.text
    assert [i['status'] for i in first.json()['items']]==['uncertain','complete']
    assert (await client.post(ROOT+'/billable/execute',json=body)).status_code==200
    assert len(calls)==2

async def test_corrections_archive_search_and_bulk(client,monkeypatch):
    await sign_in(client)
    row=await manual(client,work_email='original@business.org')
    change=await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':1,'overrides':{'work_email':'corrected+campus@business.org','title':'Officer supplied title'}});assert change.status_code==200,change.text
    assert change.json()['effective_profile']['work_email']=='corrected+campus@business.org'
    bulk=await client.post(ROOT+'/prospects/bulk',json={'items':[{'id':row['id'],'record_version':2}],'tags':['reviewed'],'status':'archived'});assert bulk.status_code==200,bulk.text
    assert (await client.get(ROOT+'/prospects')).json()['total']==0
    restored=await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':3,'status':'relevant'});assert restored.status_code==200
    assert (await client.post(ROOT+'/saved-searches',json={'name':'Campus','query':{'provider':'demo','filters':{'titles':['Campus Recruiter']}}})).status_code==200
    await sign_in(client,'assistant');assert (await client.get(ROOT+'/saved-searches')).json()['items']==[]

async def test_concurrent_paid_confirmation_dispatches_once(client,monkeypatch):
    import asyncio
    await sign_in(client);monkeypatch.setattr(settings(),'hunter_api_key',SecretStr('fixture-key'))
    started=asyncio.Event();release=asyncio.Event();calls=[]
    async def verify(self,address):
        calls.append(address);started.set();await release.wait()
        return {'result':'deliverable','provider_result':'valid','checked_at':None,'source':None}
    monkeypatch.setattr(Hunter,'verify',verify)
    row=await manual(client,work_email='concurrent@business.org')
    quote=(await client.post(ROOT+'/billable/preview',json={'ids':[row['id']],'operation':'verify'})).json()
    body={'quote':quote['quote'],'confirmed':True}
    task=asyncio.create_task(client.post(ROOT+'/billable/execute',json=body))
    try:
        await asyncio.wait_for(started.wait(),5)
        repeated=await client.post(ROOT+'/billable/execute',json=body)
        assert repeated.status_code==200,repeated.text
        assert repeated.json()['items'][0]['status']=='submitting'
    finally:release.set()
    assert (await task).status_code==200 and len(calls)==1

async def test_enrichment_preserves_officer_corrections_and_employment_history(client,monkeypatch):
    from backend.app.discovery.router import signed
    from backend.app.models import now
    from types import SimpleNamespace
    await sign_in(client)
    for key,value in [('apollo_api_key',SecretStr('fixture-key')),('apollo_display_allowed',True),('apollo_retention_allowed',True)]:monkeypatch.setattr(settings(),key,value)
    actor=SimpleNamespace(id=ident('officer'),institution_id=ident('campus-a'))
    token=signed({'provider':'apollo','external_id':'professional-123','profile':{'name':'Reviewed Recruiter','title':'Campus Recruiter','company_name':'Original Company','company_domain':'original.org'},'fetched_at':now().isoformat()},'recruiter-result',actor)
    r=await client.post(ROOT+'/prospects',json={'token':token});assert r.status_code==201,r.text
    row=r.json()
    converted=await client.post(ROOT+'/prospects/'+row['id']+'/convert',json={'expected_version':1,'confirmed':True});assert converted.status_code==200,converted.text
    r=await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':2,'overrides':{'title':'Officer reviewed title'},'employment':'officer_confirmed'});assert r.status_code==200,r.text
    async def enrich(self,external):return {'name':'Reviewed Recruiter','title':'New Employer Recruiter','company_name':'Different Employer','company_domain':'different.org','work_email':'work@different.org','name_obfuscated':False}
    monkeypatch.setattr(Apollo,'enrich',enrich)
    quote=await client.post(ROOT+'/billable/preview',json={'ids':[row['id']],'operation':'enrich'});assert quote.status_code==200,quote.text
    r=await client.post(ROOT+'/billable/execute',json={'quote':quote.json()['quote'],'confirmed':True});assert r.status_code==200,r.text
    detail=(await client.get(ROOT+'/prospects/'+row['id'])).json()
    assert detail['effective_profile']['title']=='Officer reviewed title' and detail['employment']=='conflicting'
    assert detail['company_id']==converted.json()['company_id']
    contact=(await client.get('/api/v1/crm/contacts/'+converted.json()['contact_id'])).json()
    assert contact['company']['name']=='Original Company' and contact['designation']=='Campus Recruiter'
    assert row['id'] in contact['recruiter_prospects']
    assert (await client.post('/api/v1/crm/contacts/export',json={'ids':[contact['id']],'format':'csv','query':{}})).status_code==403

async def test_live_adapter_rate_limit_and_timeout_are_safe(monkeypatch):
    import httpx
    from fastapi import HTTPException
    from backend.app.recruiters.schemas import Search
    monkeypatch.setattr(settings(),'apollo_api_key',SecretStr('fixture-key'));monkeypatch.setattr(settings(),'apollo_display_allowed',True)
    class Client:
        async def __aenter__(self):return self
        async def __aexit__(self,*args):pass
        async def post(self,*args,**kwargs):return httpx.Response(429,headers={'Retry-After':'17'})
    monkeypatch.setattr(httpx,'AsyncClient',lambda **kwargs:Client())
    with pytest.raises(HTTPException) as e:await Apollo().search(Search())
    assert e.value.status_code==429 and e.value.headers['Retry-After']=='17'
    async def timeout(self,*args,**kwargs):raise httpx.ReadTimeout('sensitive provider message')
    monkeypatch.setattr(Client,'post',timeout)
    with pytest.raises(HTTPException) as e:await Apollo().search(Search())
    assert e.value.status_code==502 and 'sensitive' not in e.value.detail

async def test_reviewed_hr_update_is_idempotent_and_preserves_relationship(client):
    await sign_in(client)
    row=await manual(client,title='Original title',work_email='reviewed@business.org')
    converted=await client.post(ROOT+'/prospects/'+row['id']+'/convert',json={'expected_version':1,'confirmed':True});assert converted.status_code==200,converted.text
    change=await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':2,'overrides':{'title':'Reviewed new title'}});assert change.status_code==200
    quote=await client.get(ROOT+'/prospects/'+row['id']+'/contact-update-preview');assert quote.status_code==200,quote.text
    assert quote.json()['changes']['designation']=={'before':'Original title','after':'Reviewed new title'}
    body={'quote':quote.json()['quote'],'fields':['designation'],'confirmed':True}
    saved=await client.post(ROOT+'/prospects/'+row['id']+'/contact-update',json=body);assert saved.status_code==200,saved.text
    repeated=await client.post(ROOT+'/prospects/'+row['id']+'/contact-update',json=body);assert repeated.status_code==200 and repeated.json()['already_updated']
    contact=(await client.get('/api/v1/crm/contacts/'+converted.json()['contact_id'])).json()
    assert contact['designation']=='Reviewed new title' and contact['company_id']==converted.json()['company_id']
    r=(await client.get(ROOT+'/prospects/'+row['id'])).json()
    assert (await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':r['record_version'],'overrides':{'company_domain':'different-employer.org'}})).status_code==200
    assert (await client.get(ROOT+'/prospects/'+row['id']+'/contact-update-preview')).status_code==409

async def test_invalid_patch_bulk_company_context_and_do_not_contact(client,monkeypatch):
    await sign_in(client);row=await manual(client,work_email='protected@business.org')
    for patch in [{'notes':None},{'owner_id':None},{'overrides':{'work_email':'invalid'}},{'overrides':{'linkedin_url':'https://evil.org/in/person'}}]:
        assert (await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':1,**patch})).status_code==422
    assert (await client.post(ROOT+'/prospects/bulk',json={'items':[{'id':row['id'],'record_version':1}],'tags':['x'*61]})).status_code==422
    assert (await client.post(ROOT+'/prospects',json={'profile':{'name':'Other Recruiter'},'company_id':ident('foreign-company')})).status_code==404
    assert (await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':1,'do_not_contact':True})).status_code==200
    monkeypatch.setattr(settings(),'hunter_api_key',SecretStr('fixture-key'))
    assert (await client.post(ROOT+'/billable/preview',json={'ids':[row['id']],'operation':'verify'})).status_code==422
    await sign_in(client,'assistant')
    assert (await client.patch(ROOT+'/prospects/'+row['id'],json={'expected_version':2,'do_not_contact':False})).status_code==403

async def test_pending_verification_requires_explicit_delayed_status_check(client,monkeypatch):
    from datetime import timedelta
    from backend.app.recruiters import router as module
    await sign_in(client);monkeypatch.setattr(settings(),'hunter_api_key',SecretStr('fixture-key'))
    calls=[]
    async def verify(self,address):
        calls.append(address)
        return {'result':'pending' if len(calls)==1 else 'deliverable','provider_result':'pending' if len(calls)==1 else 'valid','checked_at':None,'source':None}
    monkeypatch.setattr(Hunter,'verify',verify)
    row=await manual(client,work_email='pending@business.org')
    quote=(await client.post(ROOT+'/billable/preview',json={'ids':[row['id']],'operation':'verify'})).json()
    assert (await client.post(ROOT+'/billable/execute',json={'quote':quote['quote'],'confirmed':True})).status_code==200
    detail=(await client.get(ROOT+'/prospects/'+row['id'])).json();attempt=detail['attempts'][0]
    assert attempt['status']=='pending' and len(calls)==1
    assert (await client.post(ROOT+'/attempts/'+attempt['id']+'/check-pending')).status_code==429
    instant=module.now();monkeypatch.setattr(module,'now',lambda:instant+timedelta(minutes=2))
    result=await client.post(ROOT+'/attempts/'+attempt['id']+'/check-pending');assert result.status_code==200,result.text
    assert result.json()['status']=='complete' and len(calls)==2

async def test_provider_retry_after_blocks_fresh_dispatches(client,monkeypatch):
    from fastapi import HTTPException
    await sign_in(client);monkeypatch.setattr(settings(),'hunter_api_key',SecretStr('fixture-key'));calls=[]
    async def verify(self,address):calls.append(address);raise HTTPException(429,'Provider quota',headers={'Retry-After':'120'})
    monkeypatch.setattr(Hunter,'verify',verify)
    first=await manual(client,work_email='limited@business.org')
    quote=(await client.post(ROOT+'/billable/preview',json={'ids':[first['id']],'operation':'verify'})).json()
    result=await client.post(ROOT+'/billable/execute',json={'quote':quote['quote'],'confirmed':True})
    assert result.status_code==200 and result.json()['items'][0]['status']=='rate_limited'
    second=await manual(client,work_email='another@business.org')
    quote=(await client.post(ROOT+'/billable/preview',json={'ids':[second['id']],'operation':'verify'})).json()
    result=await client.post(ROOT+'/billable/execute',json={'quote':quote['quote'],'confirmed':True})
    assert result.status_code==429 and int(result.headers['Retry-After'])>0 and len(calls)==1

async def test_discovery_identifies_existing_hr_before_a_prospect_is_saved(client,monkeypatch):
    await sign_in(client)
    company=await client.post('/api/v1/operations/companies',json={'name':'Existing Employer','website':'https://employer.org'});assert company.status_code==201,company.text
    contact=await client.post('/api/v1/crm/contacts',json={'company_id':company.json()['id'],'full_name':'Known Recruiter','linkedin_url':'https://www.linkedin.com/in/known-recruiter'});assert contact.status_code==201,contact.text
    monkeypatch.setattr(settings(),'apollo_api_key',SecretStr('fixture-key'));monkeypatch.setattr(settings(),'apollo_display_allowed',True)
    async def search(self,query):return {'items':[{'external_id':'known-provider-id','profile':{'name':'Known Recruiter','company_name':'Existing Employer','company_domain':'employer.org','linkedin_url':'https://www.linkedin.com/in/known-recruiter'}}],'total':1}
    monkeypatch.setattr(Apollo,'search',search)
    result=await client.post(ROOT+'/search',json={'filters':{'linked':True,'saved':False}});assert result.status_code==200,result.text
    item=result.json()['items'][0]
    assert item['in_contacts'] and not item['linked'] and item['saved_id'] is None

async def test_company_prospect_combined_conversion_and_validation_are_atomic(client,monkeypatch):
    from backend.app.discovery.router import signed
    from backend.app.models import now
    from types import SimpleNamespace
    await sign_in(client);monkeypatch.setattr(settings(),'company_discovery_demo',True)
    actor=SimpleNamespace(id=ident('officer'),institution_id=ident('campus-a'))
    async def company_prospect(name,host,external):
        token=signed({'provider':'demo','external_id':external,'profile':{'name':name,'website':'https://'+host},'fetched_at':now().isoformat()},'discovery-result',actor)
        result=await client.post('/api/v1/company-discovery/prospects',json={'token':token});assert result.status_code==201,result.text
        return result.json()
    cp=await company_prospect('Context Employer','context.org','context-company')
    row=await client.post(ROOT+'/prospects',json={'profile':{'name':'Context Recruiter','company_name':'Context Employer','company_domain':'context.org'},'company_prospect_id':cp['id']});assert row.status_code==201,row.text
    result=await client.post(ROOT+'/prospects/'+row.json()['id']+'/convert',json={'expected_version':1,'confirmed':True});assert result.status_code==200,result.text
    company=(await client.get('/api/v1/company-discovery/prospects/'+cp['id'])).json()
    assert company['company_id']==result.json()['company_id'] and company['status']=='converted'
    cp=await company_prospect('Unrelated Employer','unrelated.org','unrelated-company')
    row=await client.post(ROOT+'/prospects',json={'profile':{'name':'Different Recruiter','company_name':'Different Employer','company_domain':'different.org'},'company_prospect_id':cp['id']})
    assert (await client.post(ROOT+'/prospects/'+row.json()['id']+'/convert',json={'expected_version':1,'confirmed':True})).status_code==409
    assert (await client.get('/api/v1/company-discovery/prospects/'+cp['id'])).json()['company_id'] is None
    invalid=await manual(client,company_name='X')
    assert (await client.post(ROOT+'/prospects/'+invalid['id']+'/convert',json={'expected_version':1,'confirmed':True})).status_code==422
    assert (await client.get(ROOT+'/prospects/'+invalid['id'])).json()['record_version']==1
