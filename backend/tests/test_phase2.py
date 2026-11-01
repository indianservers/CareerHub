import asyncio, io, secrets
from datetime import timedelta
import pytest
from pypdf import PdfWriter
from backend.app.models import now
from .conftest import sign_in, ident
from .test_student360 import post, BASE, OWN
from .test_operations_1b import eligible_student, recruiting_setup, ROOT

pytestmark=pytest.mark.asyncio
LIFE='/api/v1/lifecycle'

async def bulk(client,kind,drive,payload,confirm=True):
    preview=await post(client,LIFE+'/bulk/preview',{'kind':kind,'drive_id':drive,'payload':payload,'idempotency_key':secrets.token_hex(16)})
    assert preview['status']=='preview'and preview['preview']
    return await post(client,LIFE+'/bulk/'+preview['id']+'/confirm',{})if confirm else preview

async def candidate(client):
    await eligible_student(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    await sign_in(client,'student');application=await post(client,ROOT+'/job-roles/'+role['id']+'/apply',{})
    await sign_in(client)
    drive=await post(client,ROOT+'/drives/'+drive['id']+'/status',{'status':'applications_open','expected_version':1})
    drive=await post(client,ROOT+'/drives/'+drive['id']+'/status',{'status':'applications_closed','expected_version':drive['record_version']})
    await bulk(client,'application_status',drive['id'],{'application_ids':[application['id']],'status':'shortlisted'})
    return company,drive,role,application

async def round_candidate(client,drive,role,application,sequence=1,kind='aptitude_test',start=None):
    round=await post(client,LIFE+'/rounds',{'job_role_id':role['id'],'name':f'Synthetic round {sequence}','sequence':sequence,'assessment_type':kind,'maximum_score':'100','passing_score':'60','duration_minutes':30,'rubric':[{'name':'Knowledge','maximum':'60'},{'name':'Communication','maximum':'40'}]})
    result=await bulk(client,'schedule',drive['id'],{'round_id':round['id'],'application_ids':[application['id']],'starts_at':(start or now()+timedelta(minutes=1)).isoformat(),'venue':'Synthetic Interview Hall','interviewer_name':'Synthetic Interviewer'})
    interview=result['result']['items'][0]
    return round,interview

async def complete_round(client,drive,interview,next_status='shortlisted'):
    await bulk(client,'attendance',drive['id'],{'rows':[{'interview_id':interview['id'],'status':'present','expected_version':1,'reason':'Synthetic attendance'}]})
    await bulk(client,'results',drive['id'],{'rows':[{'interview_id':interview['id'],'expected_version':1,'scores':{'Knowledge':'50','Communication':'35'},'recommendation':'qualified','factual_notes':'Synthetic score evidence','confidential_comments':'CONFIDENTIAL interviewer note'}]})
    await post(client,LIFE+'/interviews/'+interview['id']+'/progress',{'status':next_status,'expected_version':2})

def offer_data(application):
    return {'application_id':application['id'],'offered_at':now().date().isoformat(),'offered_location':'Synthetic City','annual_ctc':'750000.00','fixed_compensation':'700000.00','variable_compensation':'50000.00','joining_bonus':'10000.00','joining_date':(now()+timedelta(days=60)).date().isoformat(),'acceptance_deadline':(now()+timedelta(days=10)).isoformat(),'authorized_notes':'PRIVATE offer preparation note'}

async def released_offer(client,application):
    row=await post(client,LIFE+'/offers',offer_data(application))
    writer=PdfWriter();writer.add_blank_page(width=72,height=72);buffer=io.BytesIO();writer.write(buffer)
    response=await client.post(LIFE+'/offers/'+row['id']+'/letter',files={'file':('synthetic-offer.pdf',buffer.getvalue(),'application/pdf')},data={'expected_version':'1'})
    assert response.status_code==201,response.text
    row=await post(client,LIFE+'/offers/'+row['id']+'/status',{'status':'approved','expected_version':2})
    row=await post(client,LIFE+'/offers/'+row['id']+'/status',{'status':'released','expected_version':row['record_version']})
    return row

async def test_complete_aptitude_technical_hr_offer_joining_lifecycle(client,tmp_path,monkeypatch):
    from backend.app.core import settings
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    company,drive,role,application=await candidate(client)
    shortlist=await post(client,ROOT+'/shortlists',{'name':'Phase2 frozen shortlist','job_role_id':role['id'],'rule_version_id':role['rule']['id'],'student_ids':[OWN],'finalized':True})
    export=await client.post(ROOT+'/exports',json={'shortlist_id':shortlist['id'],'format':'xlsx','fields':['name','roll_number']});assert export.status_code==202
    for sequence,kind in enumerate(['aptitude_test','technical_interview','hr_interview'],1):
        round,interview=await round_candidate(client,drive,role,application,sequence,kind,now()+timedelta(hours=sequence))
        await complete_round(client,drive,interview,'selected'if sequence==3 else'shortlisted')
    row=await released_offer(client,application)
    assert(await client.get(LIFE+'/dashboard')).json()['metrics']['students_placed']==1
    await sign_in(client,'student')
    detail=(await client.get(LIFE+'/interviews/'+interview['id'])).json()
    assert 'CONFIDENTIAL'not in str(detail)
    offers=(await client.get(LIFE+'/offers')).json()['items'];assert len(offers)==1 and 'authorized_notes'not in offers[0]
    assert(await client.get(LIFE+'/offers/'+row['id']+'/letter')).status_code==200
    viewed=await post(client,LIFE+'/offers/'+row['id']+'/view',{})
    accepted=await post(client,LIFE+'/offers/'+row['id']+'/decision',{'status':'accepted','expected_version':viewed['record_version']})
    assert accepted['status']=='accepted'
    await sign_in(client)
    joined=await post(client,LIFE+'/offers/'+row['id']+'/joining',{'status':'joined','joining_date':row['joining_date'],'expected_version':accepted['record_version']})
    timeline=(await client.get(LIFE+'/students/'+OWN+'/timeline')).json()
    assert timeline['metrics']['unique_companies_attended']==1
    assert timeline['metrics']['tests_attended']==1 and timeline['metrics']['interviews_attended']==2
    assert timeline['metrics']['joined_companies']==1 and timeline['metrics']['offers_accepted']==1
    for kind in ['company','department','batch','eligible_applied','conversion','attendance','round_results','selection','offers_issued','offers_accepted','placed','not_placed','packages']:
        response=await client.get(LIFE+'/reports/'+kind);assert response.status_code==200,response.text
    response=await client.get(LIFE+'/reports/offers_accepted?format=xlsx');assert response.status_code==200

async def test_bulk_preview_is_transactional_scoped_idempotent_and_detects_stale_rows(client):
    company,drive,role,application=await candidate(client)
    preview=await bulk(client,'application_status',drive['id'],{'application_ids':[application['id']],'status':'rejected'},False)
    assert(await client.get(LIFE+'/applications/'+application['id'])).json()['status']=='shortlisted'
    first=await post(client,LIFE+'/bulk/'+preview['id']+'/confirm',{})
    second=await post(client,LIFE+'/bulk/'+preview['id']+'/confirm',{})
    assert first['id']==second['id']and second['result']['successes']==1
    assert(await client.post(LIFE+'/bulk/preview',json={'kind':'application_status','drive_id':ident('foreign-company'),'payload':{'application_ids':[application['id']],'status':'under_review'},'idempotency_key':secrets.token_hex(12)})).status_code in {404,422}
    await sign_in(client,'student')
    assert(await client.post(LIFE+'/bulk/'+preview['id']+'/confirm')).status_code==403

async def test_round_prerequisites_conflicts_reschedule_and_attendance_history(client):
    company,drive,role,application=await candidate(client)
    first,interview=await round_candidate(client,drive,role,application)
    second=await post(client,LIFE+'/rounds',{'job_role_id':role['id'],'name':'Technical','sequence':2,'assessment_type':'technical_interview'})
    response=await client.post(LIFE+'/interviews/schedule',json={'round_id':second['id'],'application_ids':[application['id']],'starts_at':(now()+timedelta(hours=2)).isoformat(),'venue':'Another Hall'})
    assert response.status_code==409
    proposal=await post(client,LIFE+'/interviews/'+interview['id']+'/reschedule-preview',{'starts_at':(now()+timedelta(hours=3)).isoformat(),'expected_version':1})
    confirmed=await post(client,LIFE+'/bulk/'+proposal['id']+'/confirm',{})
    assert confirmed['result']['successes']==1
    await post(client,LIFE+'/interviews/'+interview['id']+'/attendance',{'status':'absent','expected_version':1,'reason':'Synthetic absence'})
    await post(client,LIFE+'/interviews/'+interview['id']+'/attendance',{'status':'excused','expected_version':2,'reason':'Synthetic correction'})
    history=(await client.get(LIFE+'/interviews/'+interview['id'])).json()
    assert len(history['attendance_history'])==2 and len(history['schedule_history'])==1

async def test_signed_checkin_is_bound_to_student_and_single_use(client):
    company,drive,role,application=await candidate(client)
    round,interview=await round_candidate(client,drive,role,application,start=now())
    token=await post(client,LIFE+'/interviews/'+interview['id']+'/checkin-token',{})
    await sign_in(client,'student')
    assert(await client.post(LIFE+'/checkin',json={'token':token['token']+'bad'})).status_code==422
    assert(await client.post(LIFE+'/checkin',json={'token':token['token']})).status_code==200
    assert(await client.post(LIFE+'/checkin',json={'token':token['token']})).status_code==409

async def test_student_assistant_and_institution_restrictions(client,tmp_path,monkeypatch):
    from backend.app.core import settings
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    company,drive,role,application=await candidate(client)
    round,interview=await round_candidate(client,drive,role,application)
    await sign_in(client,'student')
    assert(await client.post(LIFE+'/interviews/'+interview['id']+'/attendance',json={'status':'present','expected_version':1})).status_code==403
    assert(await client.post(LIFE+'/interviews/'+interview['id']+'/evaluation',json={'scores':{'Overall':'90'},'recommendation':'qualified','expected_version':1})).status_code==403
    assert(await client.get(LIFE+'/reports/placed')).status_code==403
    assert(await client.post(LIFE+'/offers',json=offer_data(application))).status_code==403
    await sign_in(client,'assistant')
    assert(await client.get(LIFE+'/interviews')).status_code==200
    assert(await client.post(LIFE+'/policies',json={'name':'Escalation','rules':{}})).status_code==403
    assert(await client.post(ROOT+'/drives/'+drive['id']+'/status',json={'status':'published','expected_version':3})).status_code==403
    await sign_in(client,'otherofficer')
    assert(await client.get(LIFE+'/interviews/'+interview['id'])).status_code==404
    assert(await client.get(LIFE+'/applications/'+application['id'])).status_code==404

async def test_policy_versions_withdrawal_and_invalid_transitions(client):
    await eligible_student(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    policy=await post(client,LIFE+'/policies',{'name':'Officer approval required','rules':{'restricted_company_ids':[company['id']],'maximum_accepted_offers':1}})
    await sign_in(client,'student')
    assert(await client.post(ROOT+'/job-roles/'+role['id']+'/apply')).status_code==409
    await sign_in(client)
    await post(client,LIFE+'/policy-exceptions',{'policy_id':policy['id'],'student_id':OWN,'job_role_id':role['id'],'rule_keys':['restricted_company_ids'],'reason':'Synthetic authorized exception','expires_at':(now()+timedelta(days=1)).isoformat()})
    await sign_in(client,'student');application=await post(client,ROOT+'/job-roles/'+role['id']+'/apply',{})
    withdrawn=await post(client,LIFE+'/applications/'+application['id']+'/withdraw',{'status':'withdrawn','expected_version':1})
    assert withdrawn['status']=='withdrawn'
    await sign_in(client)
    assert(await client.post(LIFE+'/applications/'+application['id']+'/status',json={'status':'selected','expected_version':2})).status_code==409


async def test_acceptance_policy_serializes_two_competing_offers(client,tmp_path,monkeypatch):
    from backend.app.core import settings
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    company,drive,role,application=await candidate(client)
    current=(await client.get(LIFE+'/applications/'+application['id'])).json()
    await post(client,LIFE+'/applications/'+application['id']+'/status',{'status':'selected','expected_version':current['record_version']})
    first=await released_offer(client,application);second=await released_offer(client,application)
    await post(client,LIFE+'/policies',{'name':'One accepted offer','rules':{'maximum_accepted_offers':1}})
    await sign_in(client,'student')
    responses=await asyncio.gather(*[client.post(LIFE+'/offers/'+offer['id']+'/decision',json={'status':'accepted','expected_version':offer['record_version']})for offer in [first,second]])
    assert sorted(response.status_code for response in responses)==[200,409]
    offers=(await client.get(LIFE+'/offers')).json()['items']
    assert sum(offer['status']=='accepted'for offer in offers)==1
    blocked=next(offer for offer in offers if offer['status'] in {'released','viewed'})
    assert blocked['acceptance_blockers'][0]['rule']=='maximum_accepted_offers'
    await sign_in(client)
    assert(await client.get(LIFE+'/dashboard')).json()['metrics']['students_placed']==1


async def test_unreleased_withdrawn_and_expired_offers_are_protected(client,tmp_path,monkeypatch):
    from backend.app.core import settings,db
    from backend.app.main import app
    from backend.app.student360.placement_models import Offer
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    company,drive,role,application=await candidate(client)
    current=(await client.get(LIFE+'/applications/'+application['id'])).json()
    await post(client,LIFE+'/applications/'+application['id']+'/status',{'status':'selected','expected_version':current['record_version']})
    draft=await post(client,LIFE+'/offers',offer_data(application))
    await post(client,LIFE+'/offers/'+draft['id']+'/status',{'status':'withdrawn','expected_version':1,'reason':'Synthetic withdrawn draft'})
    live=await released_offer(client,application)
    dependency=app.dependency_overrides[db]();session=await anext(dependency)
    try:
        row=await session.get(Offer,live['id']);row.acceptance_deadline=now()-timedelta(seconds=1);await session.commit()
    finally:await dependency.aclose()
    await sign_in(client,'student')
    assert(await client.get(LIFE+'/offers/'+draft['id'])).status_code==404
    assert(await client.get(LIFE+'/offers/'+draft['id']+'/letter')).status_code==404
    assert 'PRIVATE offer preparation note'not in str((await client.get(BASE+'/placement-history')).json())
    assert(await client.post(LIFE+'/offers/'+live['id']+'/decision',json={'status':'accepted','expected_version':live['record_version']})).status_code==409
    await sign_in(client,'assistant')
    assert(await client.post(LIFE+'/offers/'+live['id']+'/status',json={'status':'released','expected_version':live['record_version']})).status_code==403
    assert(await client.post(LIFE+'/offers/'+live['id']+'/letter',files={'file':('offer.pdf',b'%PDF-test','application/pdf')},data={'expected_version':str(live['record_version'])})).status_code==403


async def test_calendar_reschedule_updates_interview_and_rejects_student_overlap(client):
    company,drive,role,application=await candidate(client)
    round,interview=await round_candidate(client,drive,role,application,start=now()+timedelta(days=2))
    start=now()+timedelta(days=3)
    proposal=await post(client,ROOT+'/calendar/'+interview['calendar_event_id']+'/reschedule-preview',{'starts_at':start.isoformat(),'ends_at':(start+timedelta(minutes=30)).isoformat()})
    await post(client,ROOT+'/calendar/'+interview['calendar_event_id']+'/reschedule',{'proposal_id':proposal['proposal_id']})
    detail=(await client.get(LIFE+'/interviews/'+interview['id'])).json()
    assert detail['interview']['scheduled_at']==start.isoformat()
    conflict=now()+timedelta(days=5)
    await post(client,ROOT+'/calendar',{'drive_id':drive['id'],'title':'Another test for this student','event_type':'aptitude_test','starts_at':conflict.isoformat(),'ends_at':(conflict+timedelta(minutes=30)).isoformat()})
    response=await client.post(LIFE+'/interviews/'+interview['id']+'/reschedule-preview',json={'starts_at':conflict.isoformat(),'expected_version':detail['interview']['record_version']})
    assert response.status_code==409


async def test_bulk_result_csv_template_preview_and_stale_rejection(client):
    company,drive,role,application=await candidate(client)
    round,interview=await round_candidate(client,drive,role,application)
    await post(client,LIFE+'/interviews/'+interview['id']+'/attendance',{'status':'present','expected_version':1})
    template=await client.get(LIFE+'/results/template?round_id='+round['id'])
    assert template.status_code==200 and 'score:Knowledge'in template.text
    content=f"interview_id,expected_version,recommendation,score:Knowledge,score:Communication\n{interview['id']},1,qualified,50,35\n"
    response=await client.post(LIFE+'/results/import-preview',files={'file':('round.csv',content)},data={'drive_id':drive['id']})
    assert response.status_code==200,response.text
    assert(await client.get(LIFE+'/interviews/'+interview['id'])).json()['interview']['result']is None
    await post(client,LIFE+'/bulk/'+response.json()['id']+'/confirm',{})
    assert(await client.get(LIFE+'/interviews/'+interview['id'])).json()['interview']['result']=='cleared'
    stale=await client.post(LIFE+'/results/import-preview',files={'file':('round.csv',content)},data={'drive_id':drive['id']})
    assert stale.status_code==409


async def test_advanced_snapshot_filters_and_scoped_exports(client):
    import json
    company,drive,role,application=await candidate(client)
    rule=role['rule']
    await post(client,ROOT+'/rule-versions/'+rule['id']+'/evaluate',{})
    expression={'op':'and','children':[{'field':'degree_cgpa','operator':'between','value':['7','9']},{'field':'class10_percentage','operator':'gte','value':'80'}]}
    response=await client.get(ROOT+'/rule-versions/'+rule['id']+'/students',params={'filter':json.dumps(expression),'sort':'-degree_cgpa,name'})
    assert response.status_code==200 and response.json()['total']==1,response.text
    view=await post(client,ROOT+'/eligibility-views',{'name':'Advanced view','rule_version_id':rule['id'],'filters':{'expression':expression,'columns':['degree_cgpa','class10_percentage'],'sort':'-degree_cgpa,name'}})
    assert view['filters']['expression']==expression
    response=await client.post(ROOT+'/exports',json={'rule_version_id':rule['id'],'format':'csv','fields':['name','roll_number'],'filters':{'expression':expression}})
    assert response.status_code==202 and response.json()['row_count']==1,response.text
    bad=await client.get(ROOT+'/rule-versions/'+rule['id']+'/students',params={'filter':'{"field":"password_hash","operator":"exists"}'})
    assert bad.status_code==422


async def test_bulk_stale_versions_and_communication_preparation_permissions(client):
    company,drive,role,application=await candidate(client)
    preview=await bulk(client,'application_status',drive['id'],{'application_ids':[application['id']],'status':'rejected'},False)
    current=(await client.get(LIFE+'/applications/'+application['id'])).json()
    await post(client,LIFE+'/applications/'+application['id']+'/status',{'status':'selected','expected_version':current['record_version']})
    assert(await client.post(LIFE+'/bulk/'+preview['id']+'/confirm')).status_code==409
    await sign_in(client,'assistant')
    draft=await post(client,LIFE+'/communications',{'drive_id':drive['id'],'subject':'Synthetic preparation','body':'Synthetic message preparation with no external delivery.','channel':'email','application_statuses':['selected']})
    assert draft['recipient_count']==1 and draft['delivered']is False
    assert(await client.post(LIFE+'/communications/'+draft['id']+'/prepare')).status_code==403
    await sign_in(client)
    prepared=await post(client,LIFE+'/communications/'+draft['id']+'/prepare',{})
    assert prepared['status']=='ready'and prepared['delivered']is False
    await sign_in(client,'student')
    assert(await client.get(LIFE+'/communications')).status_code==403

async def test_offer_requires_letter_before_approval_and_can_return_to_draft(client,tmp_path,monkeypatch):
    from backend.app.core import settings
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    company,drive,role,application=await candidate(client)
    current=(await client.get(LIFE+'/applications/'+application['id'])).json()
    await post(client,LIFE+'/applications/'+application['id']+'/status',{'status':'selected','expected_version':current['record_version']})
    row=await post(client,LIFE+'/offers',offer_data(application))
    blocked=await client.post(LIFE+'/offers/'+row['id']+'/status',json={'status':'approved','expected_version':row['record_version'],'reason':'Synthetic review'})
    assert blocked.status_code==409 and 'official offer letter' in blocked.json()['detail']
    unchanged=(await client.get(LIFE+'/offers/'+row['id'])).json()['offer']
    assert unchanged['status']=='draft' and unchanged['record_version']==row['record_version']
    writer=PdfWriter();writer.add_blank_page(width=72,height=72);buffer=io.BytesIO();writer.write(buffer)
    uploaded=await client.post(LIFE+'/offers/'+row['id']+'/letter',files={'file':('synthetic.pdf',buffer.getvalue(),'application/pdf')},data={'expected_version':str(row['record_version'])})
    assert uploaded.status_code==201
    approved=await post(client,LIFE+'/offers/'+row['id']+'/status',{'status':'approved','expected_version':uploaded.json()['record_version'],'reason':'Reviewed letter'})
    draft=await post(client,LIFE+'/offers/'+row['id']+'/status',{'status':'draft','expected_version':approved['record_version'],'reason':'Correct test letter'})
    assert draft['status']=='draft' and draft['approved_by'] is None
    assert (await client.post(LIFE+'/offers/'+row['id']+'/status',json={'status':'released','expected_version':draft['record_version']})).status_code==409
    again=await post(client,LIFE+'/offers/'+row['id']+'/status',{'status':'approved','expected_version':draft['record_version'],'reason':'Re-reviewed letter'})
    released=await post(client,LIFE+'/offers/'+row['id']+'/status',{'status':'released','expected_version':again['record_version'],'reason':'Synthetic release'})
    assert released['status']=='released'


async def test_student_actions_and_company_role_drive_search(client):
    await eligible_student(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    await sign_in(client,'student')
    # A current un-applied opening appears on the student dashboard.
    dashboard=await client.get('/api/dashboard')
    assert dashboard.status_code==200,dashboard.text
    # Shorten the drive window to place the opportunity inside the 7-day summary.
    from backend.app.core import db
    from backend.app.main import app
    from backend.app.student360.placement_models import Drive
    dependency=app.dependency_overrides[db]();session=await anext(dependency)
    try:
        row=await session.get(Drive,drive['id']);row.application_end=now()+timedelta(days=2);await session.commit()
    finally:await dependency.aclose()
    dashboard=(await client.get('/api/dashboard')).json()
    assert any(action['kind']=='application' and company['name'] in action['title'] for action in dashboard['student']['required_actions'])
    application=await post(client,ROOT+'/job-roles/'+role['id']+'/apply',{})
    for term in [company['name'],role['title'],drive['title']]:
        response=await client.get(LIFE+'/applications',params={'q':term})
        assert response.status_code==200,response.text
        assert application['id'] in [row['id'] for row in response.json()['items']]
    assert not [a for a in (await client.get('/api/dashboard')).json()['student']['required_actions'] if a['kind']=='application' and company['name'] in a['title']]
