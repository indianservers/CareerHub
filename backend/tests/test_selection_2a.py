import asyncio,io
import pytest
from openpyxl import load_workbook
from .conftest import sign_in,ident
from .test_student360 import post,OWN,PEER
from .test_operations_1b import eligible_student,recruiting_setup,ROOT
pytestmark=pytest.mark.asyncio

async def setup(client):
    await eligible_student(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    return role,role['rule']

async def test_recheck_previews_latest_criteria_without_mutating_approved_list(client):
    role,rule=await setup(client)
    original=await post(client,ROOT+'/shortlists',{'name':'Original cohort','job_role_id':role['id'],'rule_version_id':rule['id'],'student_ids':[OWN]})
    await post(client,ROOT+'/shortlists/'+original['id']+'/action',{'expected_version':1,'action':'approve'})
    latest=await post(client,ROOT+'/rule-sets/'+rule['rule_set_id']+'/versions',{'expression':{'field':'degree_cgpa','operator':'gte','value':10},'draft':False})
    preview=await post(client,ROOT+'/shortlists/'+original['id']+'/recheck',{})
    assert preview['rule_version_id']==latest['id'] and preview['student_ids']==[]
    assert preview['removals']==[{'student_id':OWN,'outcome':'ineligible'}]
    detail=(await client.get(ROOT+'/shortlists/'+original['id'])).json()
    assert detail['finalized'] and detail['approved_at'] and detail['rule_version_id']==rule['id']
    assert len(detail['members'])==1 and not detail['members'][0]['removed']
    assert (await client.post(ROOT+'/shortlists/'+ident('foreign-shortlist')+'/recheck',json={})).status_code==404
    await sign_in(client,'student')
    assert (await client.post(ROOT+'/shortlists/'+original['id']+'/recheck',json={})).status_code==403

async def test_preview_pages_safe_matching_students_without_persisting(client):
    role,rule=await setup(client)
    payload={'baseline_version_id':rule['id'],'expression':rule['expression'],'size':1,'page':1}
    result=await post(client,ROOT+'/rule-sets/'+rule['rule_set_id']+'/preview',payload)
    assert result['matching_total']==1 and len(result['items'])==1
    row=result['items'][0]
    assert row['student_id']==OWN and row['outcome']=='eligible'
    assert set(row['facts'])=={'name','roll_number','email','phone','department','degree_cgpa','active_backlogs'}
    second=await post(client,ROOT+'/rule-sets/'+rule['rule_set_id']+'/preview',{**payload,'page':2})
    assert second['items']==[] and second['matching_total']==1
    missing=await post(client,ROOT+'/rule-sets/'+rule['rule_set_id']+'/preview',{**payload,'q':'no-matching-student'})
    assert missing['items']==[] and missing['counts']==result['counts']
    assert (await client.get(ROOT+'/rule-versions/'+rule['id']+'/students')).json()['total']==0

async def test_preview_respects_confidential_student_projection(client):
    role,rule=await setup(client)
    for section,field in [('master','first_name'),('semesters','cgpa')]:
        response=await client.put('/api/v1/student-field-permissions',json={'role':'assistant','section':section,'field':field,'can_edit':False,'privacy':'confidential'})
        assert response.status_code==200,response.text
    await sign_in(client,'assistant')
    payload={'baseline_version_id':rule['id'],'expression':rule['expression']}
    result=await post(client,ROOT+'/rule-sets/'+rule['rule_set_id']+'/preview',payload)
    assert result['items'] and 'name' not in result['items'][0]['facts'] and 'degree_cgpa' not in result['items'][0]['facts']
    assert (await client.post(ROOT+'/rule-sets/'+rule['rule_set_id']+'/preview',json={**payload,'q':'student'})).status_code==403

async def test_live_snapshot_counts_delta_and_template_governance(client):
    role,rule=await setup(client);sid=rule['rule_set_id']
    preview=await post(client,ROOT+'/rule-sets/'+sid+'/preview',{'baseline_version_id':rule['id'],'expression':{'field':'degree_cgpa','operator':'gte','value':10}})
    assert preview['counts']=={'eligible':0,'ineligible':1,'pending':1}
    assert preview['changes']=={'eligible → ineligible':1}
    assert len(preview['academic_snapshot_hash'])==64 and preview['baseline_version']==1
    current=(await client.get(ROOT+'/rule-versions/'+rule['id']+'/students')).json()
    assert current['total']==0 # preview never persists evaluations
    bad=await client.post(ROOT+'/rule-sets/'+sid+'/preview',json={'baseline_version_id':rule['id'],'expression':{'field':'sql','operator':'eq','value':'DROP TABLE'}})
    assert bad.status_code==422
    clone=await post(client,ROOT+'/rule-sets/'+sid+'/clone',{'name':'Company preset','version_id':rule['id']})
    tid=clone['rule_set']['id'];assert clone['rule_set']['company_id']
    await sign_in(client,'assistant')
    assert(await client.post(ROOT+'/rule-sets/'+tid+'/archive',json={'archived':True})).status_code==403
    await sign_in(client)
    await post(client,ROOT+'/rule-sets/'+tid+'/archive',{'archived':True})
    assert(await client.post(ROOT+'/rule-sets/'+tid+'/versions',json={'expression':rule['expression']})).status_code==409
    await post(client,ROOT+'/rule-sets/'+tid+'/archive',{'archived':False})
    restored=await post(client,ROOT+'/rule-sets/'+tid+'/versions',{'restore_version_id':clone['version']['id']})
    assert restored['version']==2
    await sign_in(client,'student')
    assert(await client.post(ROOT+'/rule-sets/'+sid+'/preview',json={'baseline_version_id':rule['id'],'expression':rule['expression']})).status_code==403

async def test_shortlist_approval_reopen_overrides_and_exports(client,tmp_path,monkeypatch):
    from backend.app.core import settings
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    role,rule=await setup(client)
    shortlist=await post(client,ROOT+'/shortlists',{'name':'Draft approval','job_role_id':role['id'],'rule_version_id':rule['id'],'student_ids':[OWN]})
    sid=shortlist['id']
    await sign_in(client,'assistant')
    assert(await client.post(ROOT+'/shortlists/'+sid+'/add',json={'expected_version':1,'student_ids':[PEER],'override_reason':'Not allowed'})).status_code==403
    assert(await client.post(ROOT+'/shortlists/'+sid+'/action',json={'expected_version':1,'action':'approve'})).status_code==403
    await sign_in(client)
    added=await post(client,ROOT+'/shortlists/'+sid+'/add',{'expected_version':1,'student_ids':[PEER],'override_reason':'Officer approved separate academic review'})
    assert added['added']==1 and added['record_version']==2
    detail=(await client.get(ROOT+'/shortlists/'+sid)).json()
    peer=next(m for m in detail['members']if m['student_id']==PEER)
    assert peer['evaluation']['outcome']=='pending'and peer['override_reason']
    approved=await post(client,ROOT+'/shortlists/'+sid+'/action',{'expected_version':2,'action':'approve'})
    assert approved['finalized']and approved['approved_by']
    assert(await client.post(ROOT+'/shortlists/'+sid+'/members/'+PEER+'/remove',json={'reason':'Should fail'})).status_code==409
    for fmt in ['csv','xlsx']:
        export=await client.post(ROOT+'/exports',json={'shortlist_id':sid,'fields':['name','roll_number'],'format':fmt})
        assert export.status_code==202,export.text
        assert export.json()['row_count']==2
        data=await client.get(ROOT+'/exports/'+export.json()['id']+'/download');assert data.status_code==200
        if fmt=='csv':assert 'officer_override'in data.text and 'pending'in data.text
        else:
            values=list(load_workbook(io.BytesIO(data.content)).active.values)
            assert values[0][-3:]==('eligibility_outcome','inclusion_status','override_reason')
    assert(await client.post(ROOT+'/exports',json={'shortlist_id':sid,'fields':['aadhaar']})).status_code==422
    await sign_in(client,'assistant')
    assert(await client.post(ROOT+'/shortlists/'+sid+'/action',json={'expected_version':3,'action':'reopen','reason':'Forbidden'})).status_code==403
    await sign_in(client)
    reopened=await post(client,ROOT+'/shortlists/'+sid+'/action',{'expected_version':3,'action':'reopen','reason':'Correct membership'})
    assert not reopened['finalized']and reopened['approved_by']is None
    assert(await client.post(ROOT+'/shortlists/'+sid+'/action',json={'expected_version':3,'action':'finalize'})).status_code==409
    other=await post(client,ROOT+'/shortlists',{'name':'Comparison','job_role_id':role['id'],'rule_version_id':rule['id'],'student_ids':[OWN]})
    comparison=(await client.get(ROOT+'/shortlists/'+sid+'/compare/'+other['id'])).json()
    assert comparison['shared']==1 and comparison['left_only']==1
    history=(await client.get(ROOT+'/shortlists/'+sid+'/history')).json()['items']
    assert {e['action']for e in history}=={'create','add','approve','reopen'}
    await sign_in(client,'otherofficer')
    assert(await client.get(ROOT+'/shortlists/'+sid+'/history')).status_code==404

async def test_idempotent_application_retries_and_scope(client):
    role,rule=await setup(client)
    await sign_in(client,'student')
    opportunities=(await client.get(ROOT+'/opportunities?view=eligible&q=Acme')).json()
    assert opportunities['total']==1 and opportunities['counts']['eligible']==1
    assert opportunities['items'][0]['rule_version_id']==rule['id']
    path=ROOT+'/job-roles/'+role['id']+'/apply'
    first=await post(client,path,{'idempotency_key':'synthetic-retry-1234'})
    replay=await post(client,path,{'idempotency_key':'synthetic-retry-1234'})
    assert replay['id']==first['id']
    assert(await client.post(path,json={'idempotency_key':'synthetic-different-key'})).status_code==409
    assert len((await client.get(ROOT+'/applications')).json()['items'])==1
    assert (await client.get(ROOT+'/opportunities?view=applied')).json()['total']==1

async def test_backlog_attempt_operator_and_filtered_population(client):
    role,rule=await setup(client)
    await post(client,ROOT+'/rule-versions/'+rule['id']+'/evaluate',{})
    data=(await client.get(ROOT+'/rule-versions/'+rule['id']+'/students?outcome=eligible&filter={"field":"degree_cgpa","operator":"gt","value":9}')).json()
    assert data['total']==0 and data['population_counts']['eligible']==1
    preview=await post(client,ROOT+'/rule-sets/'+rule['rule_set_id']+'/preview',{'baseline_version_id':rule['id'],'expression':{'field':'backlog_attempts','operator':'eq','value':0}})
    assert preview['counts']['eligible']==1 and preview['counts']['pending']==1

async def test_export_preview_is_read_only_and_verification_states_remain_distinct(client):
    from backend.app.operations.eligibility import evaluate
    expression={'field':'class10_percentage','operator':'gte','value':70}
    missing=evaluate(expression,{'class10_percentage':None})[1][0]
    unverified=evaluate(expression,{'class10_percentage':None,'verification_pending_fields':['class10_percentage']})[1][0]
    assert missing['data_state']=='data_incomplete'and unverified['data_state']=='verification_pending'
    role,rule=await setup(client)
    await post(client,ROOT+'/rule-versions/'+rule['id']+'/evaluate',{})
    preview=await client.post(ROOT+'/exports',json={'rule_version_id':rule['id'],'fields':['roll_number','name'],'format':'csv','preview_only':True})
    assert preview.status_code==202 and preview.json()['status']=='preview'
    assert preview.json()['fields']==['roll_number','name']
    assert (await client.get(ROOT+'/exports')).json()['items']==[]
    stale=await client.post(ROOT+'/exports',json={'rule_version_id':rule['id'],'fields':['name'],'format':'csv','expected_fingerprint':preview.json()['fingerprint']})
    assert stale.status_code==409
    assert (await client.get(ROOT+'/exports')).json()['items']==[]

async def test_concurrent_idempotent_application_is_single_record(client):
    role,rule=await setup(client)
    await sign_in(client,'student')
    replies=await asyncio.gather(*(client.post(ROOT+'/job-roles/'+role['id']+'/apply',json={'idempotency_key':'concurrent-retry-key'})for _ in range(4)))
    assert all(r.status_code==201 for r in replies)
    assert len({r.json()['id']for r in replies})==1
