import pytest
from datetime import timedelta
from .conftest import sign_in
from .test_student360 import post
from .test_operations_1b import recruiting_setup
from backend.app.models import now
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/operations'

async def setup(client):
    await sign_in(client)
    return await recruiting_setup(client)

async def test_duplicate_template_copies_roles_and_criteria_as_new_draft(client):
    company,h1,h2,job,drive,role=await setup(client)
    start=now()+timedelta(days=2)
    data={'expected_version':drive['record_version'],'reason':'Reviewed repeat campus engagement','drive':{
        'company_id':company['id'],'hr_contact_id':h1['id'],'backup_hr_contact_id':h2['id'],'title':'Copied campus drive',
        'application_start':start.isoformat(),'application_end':(start+timedelta(days=3)).isoformat(),'scheduled_at':(start+timedelta(days=5)).isoformat()}}
    copied=await post(client,ROOT+'/drives/'+drive['id']+'/clone',data)
    assert copied['status']=='draft' and copied['id']!=drive['id']
    detail=(await client.get(ROOT+'/drives/'+copied['id'])).json()
    assert len(detail['roles'])==1
    assert detail['roles'][0]['opening']['id']!=job['id']
    assert detail['roles'][0]['rule']['expression']==role['rule']['expression']
    assert detail['roles'][0]['opening']['application_deadline']==data['drive']['application_end']
    source=(await client.get(ROOT+'/drives/'+drive['id'])).json()
    assert source['status']=='published' and source['record_version']==drive['record_version']
    matching=(await client.get(ROOT+'/drives?q=Copied%20campus')).json()
    assert matching['total']==1 and matching['items'][0]['id']==copied['id']
    assert (await client.get(ROOT+'/drives?q=Unmatched%20title')).json()['total']==0

async def test_deadline_extension_updates_opening_and_records_notification(client):
    company,h1,h2,job,drive,role=await setup(client)
    end=now()+timedelta(days=11)
    changed=await post(client,ROOT+'/drives/'+drive['id']+'/registration-window',{'application_end':end.isoformat(),'expected_version':drive['record_version'],'reason':'Company approved extension for pending students'})
    assert changed['application_end']==end.isoformat()
    detail=(await client.get(ROOT+'/drives/'+drive['id'])).json()
    assert detail['roles'][0]['opening']['application_deadline']==end.isoformat()
    assert (await client.post(ROOT+'/drives/'+drive['id']+'/registration-window',json={'application_end':(end+timedelta(days=10)).isoformat(),'expected_version':changed['record_version'],'reason':'Invalid date'})).status_code==422
    await sign_in(client,'assistant')
    assert (await client.post(ROOT+'/drives/'+drive['id']+'/registration-window',json={'application_end':end.isoformat(),'expected_version':changed['record_version'],'reason':'Unauthorized'})).status_code==403

async def test_postponement_releases_booking_and_requires_reconfirmation(client):
    company,h1,h2,job,drive,role=await setup(client)
    resource=await post(client,ROOT+'/calendar/resources',{'name':'Shared auditorium','kind':'venue','capacity':80})
    start=now()+timedelta(days=12)
    event=await post(client,ROOT+'/calendar',{'drive_id':drive['id'],'title':'Pre-placement talk','event_type':'pre_placement_talk','starts_at':start.isoformat(),'ends_at':(start+timedelta(hours=1)).isoformat(),'resource_ids':[resource['id']]})
    postponed=await post(client,ROOT+'/drives/'+drive['id']+'/status',{'status':'postponed','expected_version':drive['record_version'],'reason':'Recruiter requested new schedule'})
    assert postponed['status']=='postponed' and postponed['approved_at'] is None
    events=(await client.get(ROOT+'/calendar')).json()['items']
    assert next(x for x in events if x['id']==event['id'])['status']=='cancelled'
    assert (await client.post(ROOT+'/drives/'+drive['id']+'/status',json={'status':'scheduled','expected_version':postponed['record_version']})).status_code==422
    reopened=await post(client,ROOT+'/drives/'+drive['id']+'/status',{'status':'scheduled','expected_version':postponed['record_version'],'reason':'Company requirements and dates reconfirmed'})
    assert reopened['status']=='scheduled'
    assert (await client.post(ROOT+'/drives/'+drive['id']+'/status',json={'status':'cancelled','expected_version':reopened['record_version']})).status_code==422

async def test_calendar_capacity_is_enforced_for_single_and_recurring_bookings(client):
    company,h1,h2,job,drive,role=await setup(client)
    resource=await post(client,ROOT+'/calendar/resources',{'name':'Lab 30 working systems','kind':'lab','capacity':30})
    start=now()+timedelta(days=9)
    event={'drive_id':drive['id'],'title':'Technical assessment batch','event_type':'online_assessment','starts_at':start.isoformat(),'ends_at':(start+timedelta(hours=1)).isoformat(),'resource_ids':[resource['id']],'expected_attendees':40}
    assert (await client.post(ROOT+'/calendar',json=event)).status_code==422
    series={'event':event,'count':1,'interval_days':1,'idempotency_key':'capacity-test-unique'}
    assert (await client.post(ROOT+'/calendar-workspace/series',json=series)).status_code==422
    accepted=await post(client,ROOT+'/calendar-workspace/series',{**series,'event':{**event,'expected_attendees':30}})
    assert accepted['items'][0]['participants']['expected_attendees']==30

async def test_deadline_notification_includes_eligible_non_applicants(client):
    from .test_operations_1b import eligible_student
    from .test_student360 import OWN
    from backend.app.main import app
    from backend.app.core import db
    from backend.app.communications.worker import process
    from backend.app.communications.models import MessageDelivery
    from sqlalchemy import select
    await eligible_student(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    await post(client,ROOT+'/rule-versions/'+role['rule']['id']+'/evaluate',{})
    await post(client,ROOT+'/drives/'+drive['id']+'/registration-window',{'application_end':(now()+timedelta(days=11)).isoformat(),'expected_version':drive['record_version'],'reason':'Extension includes students who have not yet applied'})
    dependency=app.dependency_overrides[db]();session=await anext(dependency)
    try:
        await process(session);await process(session)
        deliveries=(await session.scalars(select(MessageDelivery).where(MessageDelivery.student_id==OWN,MessageDelivery.category=='drive.deadline_changed',MessageDelivery.channel=='in_app'))).all()
        assert len(deliveries)==1 and deliveries[0].status=='available'
    finally:await dependency.aclose()

async def test_withdrawal_reason_is_visible_and_coordinator_notified(client):
    from .test_operations_1b import eligible_student
    from .conftest import ident
    from backend.app.main import app
    from backend.app.core import db
    from backend.app.operations.models import Drive
    from backend.app.communications.models import MessageDelivery
    from sqlalchemy import select
    await eligible_student(client)
    company,h1,h2,job,drive,role=await recruiting_setup(client)
    dependency=app.dependency_overrides[db]();session=await anext(dependency)
    try:
        record=await session.get(Drive,drive['id']);record.coordinator_id=ident('officer');await session.commit()
    finally:await dependency.aclose()
    await sign_in(client,'student')
    application=await post(client,ROOT+'/job-roles/'+role['id']+'/apply',{})
    reason='University exam conflicts with the drive'
    await post(client,'/api/v1/lifecycle/applications/'+application['id']+'/withdraw',{'status':'withdrawn','expected_version':1,'reason':reason})
    detail=(await client.get('/api/v1/lifecycle/applications/'+application['id'])).json()
    assert detail['history'][-1]['reason']==reason
    dependency=app.dependency_overrides[db]();session=await anext(dependency)
    try:
        notice=await session.scalar(select(MessageDelivery).where(MessageDelivery.user_id==ident('officer'),MessageDelivery.category=='application.withdrawn.coordinator'))
        assert notice and reason in notice.body and notice.status=='available'
    finally:await dependency.aclose()
