import asyncio
import io
from datetime import timedelta
import pytest
from openpyxl import load_workbook
from backend.app.models import now
from backend.app.operations.eligibility import validate_rule,evaluate
from .conftest import sign_in,ident
from .test_student360 import post,grading,degree,semester,subject,attempt,BASE,OWN,PEER

pytestmark=pytest.mark.asyncio
ROOT='/api/v1/operations'


async def eligible_student(client):
    await sign_in(client)
    assert(await client.patch(BASE+'?expected_version=1',json={'expected_graduation_year':2026})).status_code==200
    for kind in ['class10','class12']:
        row=await post(client,BASE+'/qualifications',{'qualification_type':kind,'institution_name':'Synthetic School','percentage':'85.000','education_gap_months':0})
        await post(client,BASE+'/qualifications/'+row['id']+'/verify?expected_version=1',{})
    d=await degree(client,await grading(client));await post(client,BASE+'/degrees/'+d['id']+'/verify?expected_version=1',{})
    s=await semester(client,d);sub=await subject(client,s);a=await attempt(client,sub)
    await post(client,BASE+'/attempts/'+a['id']+'/verify?expected_version=1',{})


async def recruiting_setup(client):
    company=await post(client,ROOT+'/companies',{'name':'SYNTHETIC Acme Labs','website':'https://acme.example','industry':'Software','status':'active'})
    h1=await post(client,ROOT+'/companies/'+company['id']+'/contacts',{'full_name':'Synthetic Recruiter One','official_email':'hr1@acme.example','is_primary':True})
    h2=await post(client,ROOT+'/companies/'+company['id']+'/contacts',{'full_name':'Synthetic Recruiter Two','official_email':'hr2@acme.example'})
    job=await post(client,ROOT+'/jobs',{'company_id':company['id'],'job_title':'Software Engineer','job_code':'SE-2026','description':'Build tested business software systems.','recruitment_process':'Aptitude, technical and HR interviews',
        'fixed_compensation':'700000.00','variable_compensation':'50000.00','vacancies':10,'application_deadline':(now()+timedelta(days=10)).isoformat(),
        'minimum_class10_percentage':'70','minimum_class12_percentage':'70','minimum_degree_cgpa':'7','maximum_active_backlogs':0})
    drive=await post(client,ROOT+'/drives/wizard',{'drive':{'company_id':company['id'],'hr_contact_id':h1['id'],'title':'SYNTHETIC Recruitment Drive',
        'application_start':(now()-timedelta(days=1)).isoformat(),'application_end':(now()+timedelta(days=10)).isoformat(),'scheduled_at':(now()+timedelta(days=12)).isoformat()},
        'job_opening_ids':[job['id']],'expression':{'field':'graduation_year','operator':'eq','value':2026},'publish':True})
    detail=(await client.get(ROOT+'/drives/'+drive['id'])).json();role=detail['roles'][0];return company,h1,h2,job,drive,role


async def test_end_to_end_company_drive_eligibility_shortlist_export_calendar_application(client,tmp_path,monkeypatch):
    from backend.app.core import settings
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    await eligible_student(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    rule=role['rule']
    result=await post(client,ROOT+'/rule-versions/'+rule['id']+'/evaluate',{})
    assert result['counts']=={'eligible':1,'ineligible':0,'pending':1}
    listed=(await client.get(ROOT+'/rule-versions/'+rule['id']+'/students?outcome=eligible')).json()
    assert listed['total']==1 and listed['items'][0]['student_id']==OWN
    assert all('explanation'in reason for reason in listed['items'][0]['reasons'])
    template=await post(client,ROOT+'/rule-sets',{'name':'SYNTHETIC company template','company_id':company['id'],'is_template':True,'expression':rule['expression']})
    shortlist=await post(client,ROOT+'/shortlists',{'name':'Synthetic shortlist','job_role_id':role['id'],'rule_version_id':rule['id'],'student_ids':[OWN],'finalized':True})
    assert shortlist['member_count']==1
    export=await client.post(ROOT+'/exports',json={'shortlist_id':shortlist['id'],'fields':['name','roll_number','degree_cgpa'],'format':'xlsx'})
    assert export.status_code==202,export.text
    downloaded=await client.get(ROOT+'/exports/'+export.json()['id']+'/download')
    assert downloaded.status_code==200
    workbook=load_workbook(io.BytesIO(downloaded.content));assert workbook['Eligible students'].max_row==2
    assert 'Aadhaar'not in str(list(workbook['Eligible students'].values))
    resource=await post(client,ROOT+'/calendar/resources',{'name':'Synthetic Hall','kind':'venue','capacity':100})
    starts=now()+timedelta(days=12);ends=starts+timedelta(hours=1)
    event=await post(client,ROOT+'/calendar',{'drive_id':drive['id'],'title':'Synthetic aptitude test','event_type':'aptitude_test','starts_at':starts.isoformat(),'ends_at':ends.isoformat(),'resource_ids':[resource['id']]})
    calendar=(await client.get(ROOT+'/calendar')).json()['items']
    assert sum(item['event_type']=='aptitude_test'for item in calendar)==1
    assert any(item['event_type']=='application_deadline'and item['read_only']for item in calendar)
    collision=await client.post(ROOT+'/calendar',json={'drive_id':drive['id'],'title':'Conflicting test','event_type':'aptitude_test','starts_at':starts.isoformat(),'ends_at':ends.isoformat(),'resource_ids':[resource['id']]})
    assert collision.status_code==409
    proposal=await post(client,ROOT+'/calendar/'+event['id']+'/reschedule-preview',{'starts_at':(starts+timedelta(days=1)).isoformat(),'ends_at':(ends+timedelta(days=1)).isoformat()})
    assert len(proposal['affected_students'])==1 and proposal['notifications_sent']is False
    moved=await post(client,ROOT+'/calendar/'+event['id']+'/reschedule',{'proposal_id':proposal['proposal_id']})
    assert moved['record_version']==2
    await sign_in(client,'assistant')
    assert(await client.get(ROOT+'/companies')).status_code==200
    assert(await client.get(ROOT+'/rule-versions/'+rule['id']+'/students')).status_code==200
    assert(await client.put('/api/institution',json={'name':'Illegal','code':'BAD'})).status_code==403
    assert(await client.post(ROOT+'/exports',json={'shortlist_id':shortlist['id'],'fields':['contact_number']})).status_code==403
    await sign_in(client,'student')
    opportunities=(await client.get(ROOT+'/opportunities')).json()['items']
    assert opportunities[0]['eligibility']['outcome']=='eligible'
    assert 'contacts'not in opportunities[0]['company']
    application=await post(client,ROOT+'/job-roles/'+role['id']+'/apply',{})
    assert application['status']=='submitted'
    assert(await client.post(ROOT+'/job-roles/'+role['id']+'/apply')).status_code==409
    assert len((await client.get(ROOT+'/applications')).json()['items'])==1
    assert(await client.post(ROOT+'/rule-sets',json={'name':'Escalation','expression':rule['expression']})).status_code==403


async def test_rules_three_valued_nested_groups_and_invalid_input(client):
    await sign_in(client)
    rule=validate_rule({'op':'and','children':[{'field':'degree_cgpa','operator':'gte','value':'7'},{'op':'or','children':[{'field':'department','operator':'in','value':['CSE','IT']},{'field':'skills','operator':'contains','value':['Python']}]}]})
    assert evaluate(rule,{'degree_cgpa':None,'department':'CSE','skills':[]})[0]is None
    assert evaluate(rule,{'degree_cgpa':'8.5','department':'ECE','skills':['Python']})[0]is True
    assert evaluate(rule,{'degree_cgpa':'6','department':None,'skills':[]})[0]is False
    for expression in [{'field':'aadhaar','operator':'exists'},{'field':'degree_cgpa','operator':'gte','value':'7 OR 1=1'},{'field':'degree_cgpa','operator':'contains','value':'7'}]:
        response=await client.post(ROOT+'/rule-sets',json={'name':'Invalid','expression':expression})
        assert response.status_code==422
    assert(await client.get(ROOT+'/companies?q=%27%20OR%201%3D1--')).json()['total']==0


async def test_rule_versions_do_not_rewrite_final_shortlist_and_duplicate_application_race(client):
    await eligible_student(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    first=role['rule'];shortlist=await post(client,ROOT+'/shortlists',{'name':'Frozen','job_role_id':role['id'],'rule_version_id':first['id'],'student_ids':[OWN],'finalized':True})
    changed=await post(client,ROOT+'/rule-sets/'+first['rule_set_id']+'/versions',{'expression':{'field':'degree_cgpa','operator':'gte','value':'9'}})
    assert changed['version']==2
    frozen=(await client.get(ROOT+'/shortlists/'+shortlist['id'])).json()
    assert frozen['rule_version_id']==first['id'] and frozen['members'][0]['evaluation']['facts']['degree_cgpa']=='8.000'
    assert(await client.post(ROOT+'/shortlists/'+shortlist['id']+'/members/'+OWN+'/remove',json={'reason':'Should fail'})).status_code==409
    restored=await post(client,ROOT+'/rule-sets/'+first['rule_set_id']+'/versions',{'restore_version_id':first['id']})
    assert restored['version']==3
    await sign_in(client,'student')
    responses=await asyncio.gather(client.post(ROOT+'/job-roles/'+role['id']+'/apply'),client.post(ROOT+'/job-roles/'+role['id']+'/apply'))
    assert sorted(response.status_code for response in responses)==[201,409]


async def test_cross_institution_operations_and_unauthorized_access(client):
    assert(await client.post(ROOT+'/companies',json={'name':'Anonymous'})).status_code==401
    await sign_in(client)
    company=await post(client,ROOT+'/companies',{'name':'Scoped Company'})
    assert(await client.get(ROOT+'/companies/'+ident('foreign-company'))).status_code==404
    await sign_in(client,'otherofficer')
    assert(await client.get(ROOT+'/companies/'+ident('foreign-company'))).status_code==200
    assert(await client.get(ROOT+'/companies/'+company['id'])).status_code==404
    await sign_in(client,'student')
    assert(await client.post(ROOT+'/companies',json={'name':'Unauthorized Student Company'})).status_code==403
    assert(await client.post(ROOT+'/exports',json={'fields':['name'],'rule_version_id':ident('foreign-company')})).status_code==403
    assert(await client.post(ROOT+'/calendar',json={'drive_id':ident('foreign-company'),'title':'Unauthorized event','event_type':'aptitude_test','starts_at':now().isoformat(),'ends_at':(now()+timedelta(hours=1)).isoformat()})).status_code==403


async def test_ineligible_student_and_expired_job_publication(client):
    await eligible_student(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    peer='/api/v1/students/'+PEER
    assert(await client.patch(peer+'?expected_version=1',json={'expected_graduation_year':2025})).status_code==200
    await post(client,'/api/users',{'name':'Ineligible Synthetic','email':'ineligible@test.local','password':'TestPassword123!','role':'student','student_id':PEER})
    login=await client.post('/api/auth/login',json={'email':'ineligible@test.local','password':'TestPassword123!'})
    client.headers['Authorization']='Bearer '+login.json()['access_token']
    rejected=await client.post(ROOT+'/job-roles/'+role['id']+'/apply')
    assert rejected.status_code==422 and rejected.json()['detail']['status']=='ineligible'
    assert any('2025 eq 2026'in reason['explanation']for reason in rejected.json()['detail']['reasons'])
    await sign_in(client)
    expired=await post(client,ROOT+'/jobs',{'company_id':company['id'],'job_title':'Expired opening','job_code':'EXPIRED','description':'Expired synthetic job opening','vacancies':1,'application_deadline':(now()-timedelta(days=1)).isoformat()})
    response=await client.post(ROOT+'/drives/wizard',json={'drive':{'company_id':company['id'],'title':'Should roll back','hr_contact_id':h1['id'],'application_start':now().isoformat(),'application_end':(now()+timedelta(days=2)).isoformat(),'scheduled_at':(now()+timedelta(days=3)).isoformat()},'job_opening_ids':[expired['id']],'publish':True})
    assert response.status_code==422
    assert(await client.get(ROOT+'/drives')).json()['total']==1


async def test_calendar_race_conflicts_cancellation_and_export_field_safety(client):
    await eligible_student(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    resource=await post(client,ROOT+'/calendar/resources',{'name':'Only available room'})
    payload={'drive_id':drive['id'],'title':'Concurrent event','event_type':'technical_interview','starts_at':(now()+timedelta(days=12)).isoformat(),'ends_at':(now()+timedelta(days=12,hours=1)).isoformat(),'resource_ids':[resource['id']]}
    responses=await asyncio.gather(client.post(ROOT+'/calendar',json=payload),client.post(ROOT+'/calendar',json=payload))
    assert sorted(r.status_code for r in responses)==[201,409]
    assert(await client.post(ROOT+'/exports',json={'fields':['name','aadhaar'],'rule_version_id':role['rule']['id']})).status_code==422
    cancelled=await post(client,ROOT+'/drives/'+drive['id']+'/status',{'status':'cancelled','expected_version':1,'reason':'Synthetic test cancellation'})
    assert cancelled['status']=='cancelled'
    assert(await client.get(ROOT+'/calendar')).json()['items'][0]['status']=='cancelled'
