import pytest,asyncio
from decimal import Decimal
from .conftest import sign_in,ident
from backend.app.main import app
from backend.app.core import db,settings
from backend.app.matching import engine,service
from backend.app.matching.schemas import Criteria,Config,Proposal
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/placement-matching'

def profile(**v):return {'student_id':ident('own'),'graduation_year':2027,'course_id':ident('course'),'active_backlogs':0,'historical_backlogs':1,'academics':[],'skill_evidence':[],'semester_numbers':[],**v}
def calculate(c,**facts):return engine.match(Criteria.model_validate({'role_title':'Software Developer',**c}).model_dump(mode='json'),profile(**facts),Config().model_dump(mode='json'))

async def test_rule_boundaries_missing_and_failed_plus_unknown():
    c={'graduation_years':[2027],'active_backlog_limit':0,'historical_backlog_limit':1}
    assert calculate(c)['outcome']=='eligible'
    assert calculate(c,active_backlogs=1)['outcome']=='ineligible'
    assert calculate(c,active_backlogs=None)['outcome']=='needs_review'
    assert calculate(c,active_backlogs=1,graduation_year=None)['outcome']=='ineligible'
    assert calculate({'historical_backlog_limit':0})['outcome']=='ineligible'
    assert calculate({'required_semesters':[1,2]},semester_numbers=[1])['outcome']=='needs_review'
    assert calculate({})['outcome']=='needs_review'
    assert calculate({'open_eligibility':True})['outcome']=='eligible'

async def test_academic_units_and_configured_conversion_source():
    c={'academics':[{'level':'degree','minimum':7,'unit':'cgpa','scale':10}]}
    assert calculate(c,academics=[{'level':'degree','value':'7','unit':'cgpa','scale':'10','semester':None}])['outcome']=='eligible'
    assert calculate(c,academics=[{'level':'degree','value':'3.5','unit':'cgpa','scale':'4','semester':None}])['outcome']=='needs_review'
    r=calculate({'academics':[{'level':'degree','minimum':70,'unit':'percentage'}]},academics=[{'level':'degree','value':'75','unit':'percentage','scale':'100','semester':None,'conversion_source':'grading_schemes:approved-id'}])
    assert r['outcome']=='eligible' and r['explanation'][0]['source']=='grading_schemes:approved-id'
    with pytest.raises(ValueError):Criteria(role_title='Bad units',academics=[{'level':'degree','minimum':7,'unit':'cgpa'}])

async def test_skill_alias_evidence_and_deterministic_formula():
    c=Criteria(role_title='Developer',required_skills=[{'name':'JavaScript'}],preferred_skills=[{'name':'SQL'}]).model_dump(mode='json')
    config=Config(aliases={'JS':'JavaScript'}).model_dump(mode='json')
    evidence=[{'name':'JS','canonical':engine.canonical('JS',config),'proficiency':'intermediate','kind':'declared'}]
    r=engine.match(c,profile(skill_evidence=evidence),config)
    assert r['outcome']=='eligible' and r['alignment']['score']==60
    assert r['alignment']['components']['preferred']['matched']==0 and not r['alignment']['skills'][0]['supported']
    assert engine.match(c,profile(skill_evidence=[{'name':'Java','canonical':'java','proficiency':'expert','kind':'officer_reviewed'}]),config)['outcome']=='needs_review'
    assert calculate({'required_skills':[{'name':'Python','minimum_proficiency':'advanced'}]},skill_evidence=[{'name':'Python','canonical':'python','proficiency':'beginner','kind':'declared'}])['outcome']=='ineligible'
    with pytest.raises(ValueError):Config(aliases={'Java':'JavaScript'})
    with pytest.raises(ValueError):Config(required_weight=100,preferred_weight=25)
    assert calculate({'open_eligibility':True})['alignment']['score'] is None
    assert calculate({'required_skills':[{'name':'Python','evidence':'assessment_supported'}]},skill_evidence=[{'name':'Python','canonical':'python','proficiency':'expert','kind':'officer_reviewed'}])['outcome']=='needs_review'

async def create(client,criteria=None,**other):
    company=await client.post('/api/v1/operations/companies',json={'name':'Matching Employer','website':'https://matching-employer.org'})
    if company.status_code==409:
        listing=await client.post('/api/v1/crm/companies/query',json={'q':'Matching Employer'});company_id=listing.json()['items'][0]['id']
    else:assert company.status_code==201,company.text;company_id=company.json()['id']
    response=await client.post(ROOT+'/requirements',json={'company_id':company_id,'criteria':criteria or {'role_title':'Graduate role','open_eligibility':True},**other});assert response.status_code==201,response.text
    return response.json()

async def execute_job(job_id):
    generator=app.dependency_overrides[db]();session=await anext(generator);bind=session.bind;await generator.aclose()
    await service.worker(job_id,bind)

async def test_requirement_approval_versioning_and_tenant(client,monkeypatch):
    monkeypatch.setattr(service,'dispatch',lambda *args:None)
    await sign_in(client,'assistant');row=await create(client)
    assert (await client.post(ROOT+'/requirements/'+row['id']+'/action',json={'expected_version':1,'action':'approve','reason':'Reviewed criteria'})).status_code==403
    assert (await client.post(ROOT+'/requirements/'+row['id']+'/runs',json={})).status_code==409
    await sign_in(client)
    approved=await client.post(ROOT+'/requirements/'+row['id']+'/action',json={'expected_version':1,'action':'approve','reason':'Reviewed explicit criteria'});assert approved.status_code==200,approved.text
    run=await client.post(ROOT+'/requirements/'+row['id']+'/runs',json={'student_ids':[ident('own')]});assert run.status_code==202,run.text
    duplicate=await client.post(ROOT+'/requirements/'+row['id']+'/runs',json={'student_ids':[ident('own')]});assert duplicate.json()['id']==run.json()['id'] and duplicate.json()['reused']
    await execute_job(run.json()['job_id'])
    status=await client.get(ROOT+'/runs/'+run.json()['id']);assert status.status_code==200,status.text
    assert status.json()['status']=='complete',status.text
    result=(await client.get(ROOT+'/runs/'+run.json()['id']+'/results')).json();assert result['items'][0]['outcome']=='eligible'
    assert 'gender' not in result['items'][0]['snapshot'] and 'aadhaar' not in str(result).lower()
    edited=await client.put(ROOT+'/requirements/'+row['id'],json={'expected_version':2,'company_id':row['company_id'],'criteria':{'role_title':'Edited role','graduation_years':[2030]}});assert edited.status_code==200,edited.text
    assert (await client.get(ROOT+'/runs/'+run.json()['id'])).json()['stale']
    assert (await client.post(ROOT+'/requirements/'+row['id']+'/runs',json={})).status_code==409
    await sign_in(client,'otherofficer');assert (await client.get(ROOT+'/requirements/'+row['id'])).status_code==404
    await sign_in(client,'student')
    for p in ['/requirements','/dashboard','/settings','/runs/'+run.json()['id']]:assert (await client.get(ROOT+p)).status_code==403

async def test_demo_runs_scales_and_shortlist_history(client,monkeypatch):
    monkeypatch.setattr(service,'dispatch',lambda *args:None);monkeypatch.setattr(settings(),'placement_matching_demo',True)
    await sign_in(client)
    demo=await client.post(ROOT+'/demo');assert demo.status_code==200,demo.text
    data=demo.json();req=(await client.get(ROOT+'/requirements/'+data['requirements'][0])).json()
    assert (await client.post(ROOT+'/requirements/'+req['id']+'/action',json={'expected_version':1,'action':'approve','reason':'DEMO reviewed fixture'})).status_code==200
    queued=await client.post(ROOT+'/requirements/'+req['id']+'/runs',json={'student_ids':data['student_ids']});assert queued.status_code==202,queued.text
    run=queued.json();await execute_job(run['job_id'])
    status=(await client.get(ROOT+'/runs/'+run['id'])).json();assert status['status']=='complete',status
    results=(await client.get(ROOT+'/runs/'+run['id']+'/results')).json()['items'];assert {'eligible','ineligible','needs_review'}<={r['outcome'] for r in results}
    eligible=[r['student_id'] for r in results if r['outcome']=='eligible'];failed=next(r['student_id'] for r in results if r['outcome']=='ineligible')
    saved=await client.post(ROOT+'/runs/'+run['id']+'/shortlists',json={'name':'DEMO review shortlist','student_ids':eligible});assert saved.status_code==201,saved.text
    selected=await client.post(ROOT+'/shortlists/'+saved.json()['id']+'/members',json={'expected_version':1,'student_ids':[failed],'action':'include','reason':'Officer exception for review'});assert selected.status_code==200,selected.text
    history=(await client.get(ROOT+'/shortlists/'+saved.json()['id'])).json();assert len(history['history'])==2
    member=next(m for m in history['members'] if m['result']['student_id']==failed)
    assert member['result']['outcome']=='ineligible' and member['member']['override_reason']=='Officer exception for review'
    gaps=await client.get(ROOT+'/runs/'+run['id']+'/gaps');assert gaps.status_code==200 and gaps.json()['skills']
    ambiguous=data['requirements'][2]
    assert (await client.post(ROOT+'/requirements/'+ambiguous+'/action',json={'expected_version':1,'action':'approve','reason':'Cannot assume thresholds'})).status_code==409

async def test_missing_ai_and_extraction_requires_evidence_and_approval(client,monkeypatch):
    from backend.app.matching import ai
    await sign_in(client);monkeypatch.setattr(settings(),'matching_ai_url','');monkeypatch.setattr(settings(),'discovery_ai_url','')
    source=(await client.post(ROOT+'/sources',json={'text':'Backend engineer. Good academic record required.'})).json()
    assert (await client.post(ROOT+'/sources/'+source['id']+'/extract')).status_code==503
    async def hallucinate(*args,**kwargs):return Proposal(criteria={'role_title':'Backend Engineer','academics':[{'level':'degree','unit':'percentage','minimum':60}]},evidence=[],missing=[])
    monkeypatch.setattr(ai,'request',hallucinate)
    extracted=await client.post(ROOT+'/sources/'+source['id']+'/extract');assert extracted.status_code==200,extracted.text
    proposal=extracted.json()['proposal'];assert not proposal['criteria']['academics'] and proposal['criteria']['ambiguities']
    row=await create(client,proposal['criteria'],source_id=source['id'])
    assert (await client.post(ROOT+'/requirements/'+row['id']+'/action',json={'expected_version':1,'action':'approve','reason':'Review source'})).status_code==409

async def test_export_restrictions_and_exploratory_fit(client,monkeypatch):
    monkeypatch.setattr(service,'dispatch',lambda *args:None)
    await sign_in(client);row=await create(client)
    fit=(await client.post(ROOT+'/fit',json={})).json();await execute_job(fit['job_id'])
    output=(await client.get(ROOT+'/fit/'+fit['job_id'])).json();assert output['status']=='ready',output
    item=next(r for r in output['result']['items'] if r['id']==row['company_id']);assert item['eligible_count'] is None and item['fit_type']=='exploratory'
    await client.post(ROOT+'/requirements/'+row['id']+'/action',json={'expected_version':1,'action':'approve','reason':'Reviewed open eligibility'})
    assert (await client.get(ROOT+'/fit/'+fit['job_id'])).json()['stale']
    fresh=await client.post(ROOT+'/fit',json={});assert fresh.json()['job_id']!=fit['job_id']
    run=(await client.post(ROOT+'/requirements/'+row['id']+'/runs',json={})).json();await execute_job(run['job_id'])
    bad=await client.post(ROOT+'/runs/'+run['id']+'/exports',json={'kind':'eligible','columns':['aadhaar_number'],'confirmed':True});assert bad.status_code==422
    good=await client.post(ROOT+'/runs/'+run['id']+'/exports',json={'kind':'eligible','columns':['name','requirement_version','matching_date','outcome','manual_selection'],'confirmed':True});assert good.status_code==202,good.text
    second=await create(client)
    await client.post(ROOT+'/requirements/'+second['id']+'/action',json={'expected_version':1,'action':'approve','reason':'Second role requires its own current results'})
    fit=(await client.post(ROOT+'/fit',json={})).json();await execute_job(fit['job_id'])
    output=(await client.get(ROOT+'/fit/'+fit['job_id'])).json();item=next(r for r in output['result']['items'] if r['id']==row['company_id'])
    assert item['eligible_count'] is not None and item['evaluated_requirement_count']==1 and item['approved_requirement_count']==2 and item['missing_evidence']
    await sign_in(client,'assistant');assert (await client.post(ROOT+'/runs/'+run['id']+'/exports',json={'kind':'eligible','columns':['name'],'confirmed':True})).status_code==403

async def test_safe_docx_and_formula_rules_validation(client):
    import io
    from zipfile import ZipFile
    await sign_in(client)
    out=io.BytesIO()
    with ZipFile(out,'w') as z:z.writestr('word/document.xml','<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>Graduate developer. Python required.</w:t></w:r></w:p></w:body></w:document>')
    upload=await client.post(ROOT+'/sources/upload',files={'file':('role.docx',out.getvalue(),'application/vnd.openxmlformats-officedocument.wordprocessingml.document')});assert upload.status_code==201,upload.text
    assert 'Python required' in upload.json()['text']
    with pytest.raises((ValueError,Exception)):Criteria(role_title='Unsafe',additional_rules={'field':'gender','operator':'eq','value':'female'})

async def test_large_run_is_queued_chunked_and_revision_bound(client,monkeypatch):
    from sqlalchemy import insert
    from backend.app.models import Student
    import uuid
    monkeypatch.setattr(service,'dispatch',lambda *args:None);await sign_in(client)
    generator=app.dependency_overrides[db]();session=await anext(generator)
    ids=[str(uuid.uuid4()) for _ in range(1001)]
    await session.execute(insert(Student),[{'id':id,'institution_id':ident('campus-a'),'full_name':'SYNTHETIC Cohort '+str(i),'roll_number':'LARGE-'+str(i),'registration_number':'LARGE-'+str(i),'status':'active','record_version':1} for i,id in enumerate(ids)])
    await session.commit();await generator.aclose()
    req=await create(client);await client.post(ROOT+'/requirements/'+req['id']+'/action',json={'expected_version':1,'action':'approve','reason':'Explicit open eligibility for job test'})
    run=(await client.post(ROOT+'/requirements/'+req['id']+'/runs',json={'student_ids':ids})).json()
    assert (await client.get(ROOT+'/runs/'+run['id'])).json()['status']=='queued'
    await execute_job(run['job_id']);status=(await client.get(ROOT+'/runs/'+run['id'])).json()
    assert status['status']=='complete' and status['progress']==1001 and status['counts']['eligible']==1001
    repeated=(await client.post(ROOT+'/requirements/'+req['id']+'/runs',json={'student_ids':list(reversed(ids))})).json();assert repeated['id']==run['id'] and repeated['reused']
    generator=app.dependency_overrides[db]();session=await anext(generator);student=await session.get(Student,ids[0]);student.record_version+=1;await session.commit();await generator.aclose()
    filtered=await client.get(ROOT+'/runs/'+run['id']+'/results',params={'outcome':'eligible','q':'SYNTHETIC Cohort','page':2,'size':20,'min_alignment':0})
    assert filtered.status_code==200 and filtered.json()['total']==1001 and len(filtered.json()['items'])==20
    assert (await client.get(ROOT+'/runs/'+run['id'])).json()['stale']

async def test_job_rechecks_actor_authorization_and_records_failure(client,monkeypatch):
    from backend.app.models import User
    from backend.app.matching.models import Run
    monkeypatch.setattr(service,'dispatch',lambda *args:None);await sign_in(client)
    req=await create(client);await client.post(ROOT+'/requirements/'+req['id']+'/action',json={'expected_version':1,'action':'approve','reason':'Reviewed criteria'})
    run=(await client.post(ROOT+'/requirements/'+req['id']+'/runs',json={})).json()
    generator=app.dependency_overrides[db]();session=await anext(generator);user=await session.get(User,ident('officer'));user.active=False;await session.commit();await generator.aclose()
    await execute_job(run['job_id'])
    generator=app.dependency_overrides[db]();session=await anext(generator);row=await session.get(Run,run['id']);assert row.status=='failed' and 'permission' in row.error;await generator.aclose()

async def test_ai_is_structured_minimal_and_rejects_extra_output(client,monkeypatch):
    import httpx
    from pydantic import SecretStr
    from backend.app.matching.schemas import Proposal
    await sign_in(client);monkeypatch.setattr(settings(),'matching_ai_url','https://ai.example.org/structured');monkeypatch.setattr(settings(),'matching_ai_key',SecretStr('test-server-only'))
    seen=[]
    class AIClient:
        async def __aenter__(self):return self
        async def __aexit__(self,*args):pass
        async def post(self,url,**kwargs):
            seen.append(kwargs['json']);return httpx.Response(200,json={'criteria':{'role_title':'Developer'},'evidence':[],'missing':[],'execute_sql':'never allowed'})
    monkeypatch.setattr(httpx,'AsyncClient',lambda **kwargs:AIClient())
    source=(await client.post(ROOT+'/sources',json={'text':'Graduate developer. Good academic record required. hr@example.org 123456789012'})).json()
    result=await client.post(ROOT+'/sources/'+source['id']+'/extract');assert result.status_code==502
    payload=str(seen[0]);assert '123456789012' not in payload and 'hr@example.org' not in payload and 'student_id' not in str(seen[0]['input'])

async def test_or_group_failure_does_not_override_passing_alternative():
    r=calculate({'additional_rules':{'op':'or','children':[{'field':'graduation_year','operator':'eq','value':2026},{'field':'graduation_year','operator':'eq','value':2027}]}})
    assert r['outcome']=='eligible'

async def test_configuration_aliases_are_case_unique_and_mapping_values_bounded():
    from backend.app.matching.schemas import Config
    with pytest.raises(ValueError):Config(aliases={'JS':'JavaScript','js':'JavaScript'})
    with pytest.raises(ValueError):Config(certification_skills={'Unbounded':['x'*201]})
    assert Config(aliases={' JS ':' JavaScript '}).aliases=={'JS':'JavaScript'}

async def test_revision_is_independent_of_connection_timezone(client):
    from sqlalchemy import text
    generator=app.dependency_overrides[db]();session=await anext(generator)
    if session.bind.dialect.name=='postgresql':
        await session.execute(text("SET TIME ZONE 'UTC'"))
        utc=await engine.revision(session,ident('campus-a'))
        await session.execute(text("SET TIME ZONE 'Asia/Kolkata'"))
        assert await engine.revision(session,ident('campus-a'))==utc
    from datetime import datetime,timezone,timedelta
    stamp=datetime(2026,10,30,10,tzinfo=timezone.utc)
    assert engine.digest(stamp)==engine.digest(stamp.astimezone(timezone(timedelta(hours=5,minutes=30))))
    await generator.aclose()

async def test_revision_does_not_depend_on_parallel_union_row_order():
    class Rows:
        def __init__(self,items):self.items=items
        def all(self):return self.items
    class Session:
        def __init__(self):self.reverse=False
        async def execute(self,query):
            rows=[('students',20000,20000,None),('student_skills',2,2,None)]
            self.reverse=not self.reverse
            return Rows(rows if self.reverse else list(reversed(rows)))
    session=Session()
    assert await engine.revision(session,ident('campus-a'))==await engine.revision(session,ident('campus-a'))

async def test_failed_brief_requires_explicit_retry_without_daily_success_lock(client,monkeypatch):
    from backend.app.matching import ai
    from fastapi import HTTPException
    await sign_in(client);row=await create(client)
    calls=[]
    async def unavailable(*args):
        calls.append(True)
        raise HTTPException(503,'Trusted AI service unavailable')
    monkeypatch.setattr(ai,'request',unavailable)
    request={'company_id':row['company_id'],'use_ai':True}
    assert (await client.post(ROOT+'/briefs',json=request)).status_code==503
    cached=await client.post(ROOT+'/briefs',json=request)
    assert cached.status_code==200 and cached.json()['suggestions']['state']=='failed' and len(calls)==1
    assert (await client.post(ROOT+'/briefs',json={**request,'refresh':True})).status_code==503
    assert len(calls)==2
