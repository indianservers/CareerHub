import io
import pytest
from datetime import timedelta
from .conftest import sign_in, ident
from .test_student360 import post
from .test_crm_workspaces import setup
from .test_operations_1b import recruiting_setup
from backend.app.models import now
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/crm'
OPS='/api/v1/operations'

async def test_person_associations_transfer_verification_and_historical_drive(client):
    await sign_in(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    new=await post(client,OPS+'/companies',{'name':'New employer'})
    verified=await post(client,ROOT+'/contacts/'+h1['id']+'/relationship-action',{'action':'verify','expected_version':h1['record_version'],'reason':'Confirmed business contact by telephone'})
    assert verified['verified_at']
    moved=await post(client,ROOT+'/contacts/'+h1['id']+'/associations',{'company_id':new['id'],'expected_version':verified['record_version'],'move':True,'reason':'Recruiter confirmed new employer','official_email':'new@example.test','designation':'HR Director','responsibilities':'Campus recruitment'})
    assert moved['person_id']==h1['id'] and moved['verified_at'] is None
    original=(await client.get(ROOT+'/contacts/'+h1['id'])).json()
    assert original['contact_status']=='inactive' and original['association_ended_at']
    assert len(original['relationships'])==2
    assert (await client.get(OPS+'/drives/'+drive['id'])).json()['hr_contact_id']==h1['id']
    assert (await client.post(ROOT+'/contacts/'+moved['id']+'/associations',json={'company_id':company['id'],'expected_version':1,'reason':'Parallel division relationship','move':False})).status_code==201
    assert (await client.post(ROOT+'/contacts/'+moved['id']+'/associations',json={'company_id':company['id'],'expected_version':2,'reason':'Duplicate relationship'})).status_code==409
    await sign_in(client,'assistant')
    assert (await client.post(ROOT+'/contacts/'+moved['id']+'/relationship-action',json={'action':'verify','expected_version':2,'reason':'Unauthorized'})).status_code==403

async def test_contact_update_invalidates_verification_and_primary_replacement(client):
    company,contact=await setup(client)
    other=await post(client,ROOT+'/contacts',{'company_id':company['id'],'full_name':'Backup recruiter','official_email':'backup@example.local'})
    verified=await post(client,ROOT+'/contacts/'+contact['id']+'/relationship-action',{'action':'verify','expected_version':1,'reason':'Confirmed with HR lead'})
    data=await post(client,ROOT+'/contacts/query',{'verified_only':True})
    assert data['total']==1
    changed=await client.patch(ROOT+'/contacts/'+contact['id'],json={'company_id':company['id'],'full_name':contact['full_name'],'expected_version':verified['record_version'],'official_email':'updated@example.local','designation':'Senior HR'})
    assert changed.status_code==200,changed.text
    assert changed.json()['verified_at'] is None
    assert (await post(client,ROOT+'/contacts/query',{'verified_only':True}))['total']==0
    payload={'action':'deactivate','expected_version':changed.json()['record_version'],'reason':'Replaced contact confirmed'}
    assert (await client.post(ROOT+'/contacts/'+contact['id']+'/relationship-action',json=payload)).status_code==422
    await post(client,ROOT+'/contacts/'+contact['id']+'/relationship-action',{**payload,'replacement_id':other['id']})
    detail=(await client.get(ROOT+'/companies/'+company['id'])).json()
    assert detail['primary_contact']['id']==other['id']
    history=(await client.get(ROOT+'/contacts/'+contact['id'])).json()['activity']
    assert any(e['details'].get('previous',{}).get('official_email')=='crm@example.local' for e in history)

async def test_company_merge_preserves_contacts_jobs_drives_and_replays(client):
    await sign_in(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    target=await post(client,OPS+'/companies',{'name':'Consolidated employer'})
    preview=await post(client,ROOT+'/companies/'+company['id']+'/merge/preview',{'target_id':target['id'],'reason':'Verified duplicate registration'})
    assert preview['references']['recruitment_drives.company_id']==1
    result=await post(client,ROOT+'/company-merges/'+preview['token']+'/confirm',{})
    assert result['merged']
    assert (await post(client,ROOT+'/company-merges/'+preview['token']+'/confirm',{}))['replayed']
    detail=(await client.get(ROOT+'/companies/'+target['id'])).json()
    assert len(detail['contacts'])==2
    assert (await client.get(OPS+'/drives/'+drive['id'])).json()['company_id']==target['id']
    assert (await client.get(OPS+'/drives/'+drive['id'])).json()['hr_contact_id']==h1['id']
    assert (await client.get(ROOT+'/companies/'+company['id'])).json()['details']['merged_into']==target['id']
    assert (await client.post(ROOT+'/companies/'+target['id']+'/merge/preview',json={'target_id':ident('foreign-company'),'reason':'Cross college'})).status_code==404

async def test_company_merge_blocks_stale_review(client):
    company,contact=await setup(client)
    target=await post(client,OPS+'/companies',{'name':'Target company'})
    preview=await post(client,ROOT+'/companies/'+company['id']+'/merge/preview',{'target_id':target['id'],'reason':'Verified same company'})
    await post(client,ROOT+'/contacts',{'company_id':company['id'],'full_name':'New recruiter'})
    assert (await client.post(ROOT+'/company-merges/'+preview['token']+'/confirm',json={})).status_code==409
    assert len((await client.get(ROOT+'/companies/'+company['id'])).json()['contacts'])==2

async def test_engagement_participants_facilities_outcomes_followups_and_conflicts(client):
    company,contact=await setup(client)
    resource=await post(client,OPS+'/calendar/resources',{'name':'Visit meeting room','kind':'venue','capacity':20})
    start=now()+timedelta(days=2)
    payload={'title':'Company campus visit','starts_at':start.isoformat(),'ends_at':(start+timedelta(hours=1)).isoformat(),
        'event_type':'campus_visit','contact_ids':[contact['id']],'user_ids':[ident('officer')],'resource_ids':[resource['id']],
        'request_key':'visit-acceptance-1','status':'scheduled','notes':'Tour lab and discuss graduate roles',
        'follow_up':{'company_id':company['id'],'contact_id':contact['id'],'title':'Confirm hiring requirements','due_at':(start+timedelta(days=1)).isoformat(),'assigned_to':ident('officer')}}
    event=await post(client,ROOT+'/companies/'+company['id']+'/engagements',payload)
    assert event['invitation_state']=='internal_only'
    replay=await post(client,ROOT+'/companies/'+company['id']+'/engagements',payload)
    assert replay['id']==event['id']
    assert (await client.post(ROOT+'/companies/'+company['id']+'/engagements',json={**payload,'request_key':'visit-acceptance-2'})).status_code==409
    update={**payload,'expected_version':1,'status':'completed','starts_at':(now()-timedelta(hours=1)).isoformat(),'ends_at':now().isoformat(),'outcome':'Approved two graduate hiring roles','follow_up':None}
    changed=await client.put(ROOT+'/engagements/'+event['id'],json=update)
    assert changed.status_code==200,changed.text
    assert changed.json()['outcome']==update['outcome']
    assert len((await client.get(ROOT+'/follow-ups?bucket=all')).json()['items'])==1
    assert len((await client.get(ROOT+'/companies/'+company['id']+'/engagements')).json()['items'])==1

async def test_internships_require_terms_and_drive_backup_mapping(client):
    await sign_in(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    payload={'company_id':company['id'],'job_title':'Intern engineering','job_code':'INTERN','description':'Synthetic engineering internship','employment_type':'internship_to_full_time','vacancies':3,'application_deadline':(now()+timedelta(days=3)).isoformat()}
    assert (await client.post(OPS+'/jobs',json=payload)).status_code==422
    created=await post(client,OPS+'/jobs',{**payload,'internship_duration_months':6,'monthly_stipend':'20000','conversion_conditions':'Performance review and available headcount','hr_contact_ids':[h1['id']]})
    assert created['requirements']['monthly_stipend']=='20000'
    from .test_operations_1b import ROOT as _
    dates={'company_id':company['id'],'title':'Drive with primary and backup','hr_contact_id':h1['id'],'backup_hr_contact_id':h2['id'],'application_start':now().isoformat(),'application_end':(now()+timedelta(days=2)).isoformat(),'scheduled_at':(now()+timedelta(days=3)).isoformat()}
    saved=await post(client,OPS+'/drives',dates)
    assert saved['backup_hr_contact_id']==h2['id']
    assert (await client.post(OPS+'/drives',json={**dates,'backup_hr_contact_id':h1['id']})).status_code==422

async def test_import_existing_identity_and_verified_export_fields(client):
    company,contact=await setup(client)
    other=await post(client,OPS+'/companies',{'name':'New association imported employer'})
    text='company_id,existing_person_id,full_name,official_email\n'+other['id']+','+contact['id']+',Synthetic Recruiter,other@example.local\n'
    preview=await client.post(ROOT+'/contacts/import/preview',files={'file':('contacts.csv',text)})
    assert preview.status_code==200,preview.text
    assert not preview.json()['errors']
    result=await post(client,ROOT+'/contacts/import/confirm',{'id':preview.json()['id']})
    assert result['created']==1
    mapped=(await post(client,ROOT+'/contacts/query',{'company_id':other['id']}))['items'][0]
    assert mapped['person_id']==contact['id'] and mapped['verified_at'] is None
    await post(client,ROOT+'/contacts/'+mapped['id']+'/relationship-action',{'action':'verify','expected_version':1,'reason':'Confirmed imported mapping with recruiter'})
    fields=['company_name','full_name','official_email','verified_at']
    response=await client.post(ROOT+'/contacts/export',json={'query':{'verified_only':True},'columns':fields,'format':'csv'})
    assert response.status_code==200,response.text
    import csv
    rows=list(csv.reader(io.StringIO(response.content.decode('utf-8-sig'))))
    assert rows[0]==fields and len(rows)==2 and rows[1][0]==other['name']
    invalid=await client.post(ROOT+'/contacts/export',json={'query':{'verified_only':True},'ids':[contact['id']],'columns':fields})
    assert invalid.status_code==404
    legacy=await client.patch(OPS+'/companies/'+other['id']+'/contacts/'+mapped['id']+'?expected_version=2',json={'full_name':'Synthetic Recruiter','official_email':'changed@example.local'})
    assert legacy.status_code==200,legacy.text
    assert legacy.json()['verified_at'] is None

async def test_conversation_keeps_drive_context_and_followup_matches(client):
    await sign_in(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    payload={'company_id':company['id'],'contact_id':h1['id'],'drive_id':drive['id'],'direction':'outbound','occurred_at':now().isoformat(),'duration_seconds':120,'outcome':'connected','notes':'Confirmed role-specific technical round','request_key':'drive-call-qa-0001',
        'follow_up':{'company_id':company['id'],'contact_id':h1['id'],'drive_id':drive['id'],'title':'Share revised round instructions','due_at':(now()+timedelta(days=1)).isoformat(),'assigned_to':ident('officer')}}
    saved=await post(client,ROOT+'/calls',payload)
    assert saved['event']['details']['drive_id']==drive['id'] and saved['follow_up']['drive_id']==drive['id']
    invalid={**payload,'request_key':'drive-call-qa-0002','follow_up':{**payload['follow_up'],'drive_id':None}}
    assert (await client.post(ROOT+'/calls',json=invalid)).status_code==422
