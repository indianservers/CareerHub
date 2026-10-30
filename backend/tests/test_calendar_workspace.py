from datetime import datetime, timedelta, timezone
import pytest

from .conftest import sign_in, ident
from .test_operations_1b import recruiting_setup, ROOT
from .test_student360 import post
from .test_phase2 import candidate, LIFE

pytestmark = pytest.mark.asyncio
WORK = ROOT + '/calendar-workspace'
START = datetime(2030, 1, 7, 9, tzinfo=timezone.utc)


async def setup(client):
    await sign_in(client)
    _, _, _, _, drive, _ = await recruiting_setup(client)
    room = await post(client, ROOT+'/calendar/resources', {'name':'Interview room', 'kind':'venue','capacity':20})
    return drive, room


def event(drive, start=START, **extra):
    return {'drive_id':drive['id'], 'title':'Recruiter meeting', 'event_type':'company_visit',
        'starts_at':start.isoformat(), 'ends_at':(start+timedelta(hours=1)).isoformat(), **extra}


async def test_calendar_preferences_views_scope_and_validation(client):
    await sign_in(client)
    assert (await client.get(WORK+'/catalog')).status_code == 200
    pref = {'expected_version':0,'view':'week','timezone':'Asia/Kolkata','work_start':9,'work_end':18}
    first = await client.put(WORK+'/preferences', json=pref)
    assert first.status_code == 200, first.text
    assert (await client.put(WORK+'/preferences',json=pref)).status_code == 409
    assert (await client.put(WORK+'/preferences',json={**pref,'timezone':'Invalid/Zone'})).status_code == 422
    await post(client, WORK+'/views', {'name':'Interview week','state':pref})
    state=(await client.get(WORK+'/state')).json()
    assert len(state['views'])==1 and state['preference']['data']['view']=='week'
    await sign_in(client,'assistant')
    state=(await client.get(WORK+'/state')).json()
    assert state['preference'] is None and state['views']==[]
    await sign_in(client,'student')
    assert (await client.get(WORK+'/state')).status_code==403


async def test_calendar_blackout_checked_at_create_and_after_preview(client):
    drive,room=await setup(client)
    row=await post(client,ROOT+'/calendar',event(drive,resource_ids=[room['id']]))
    target=START+timedelta(days=1)
    proposal=await post(client,ROOT+'/calendar/'+row['id']+'/reschedule-preview',{
        'starts_at':target.isoformat(),'ends_at':(target+timedelta(hours=1)).isoformat()})
    block=await post(client,WORK+'/blocks',{'title':'University exam','kind':'exam',
        'starts_at':target.isoformat(),'ends_at':(target+timedelta(hours=2)).isoformat(),'resource_ids':[room['id']]})
    assert (await client.post(ROOT+'/calendar',json=event(drive,target,resource_ids=[room['id']]))).status_code==409
    response=await client.post(ROOT+'/calendar/'+row['id']+'/reschedule',json={'proposal_id':proposal['proposal_id']})
    assert response.status_code==409,response.text
    await sign_in(client,'otherofficer')
    assert (await client.delete(WORK+'/blocks/'+block['id'])).status_code==404


async def test_calendar_dependencies_buffers_and_versions(client):
    drive,room=await setup(client)
    first=await post(client,ROOT+'/calendar',event(drive,resource_ids=[room['id']]))
    second=await post(client,ROOT+'/calendar',event(drive,START+timedelta(hours=2),resource_ids=[room['id']]))
    detail=await client.put(WORK+'/events/'+first['id'],json={'expected_version':0,'buffer_minutes':30,'checklist':{'Panel confirmed':True}})
    assert detail.status_code==200,detail.text
    assert (await client.post(ROOT+'/calendar',json=event(drive,START+timedelta(hours=1,minutes=10),resource_ids=[room['id']]))).status_code==409
    detail=await client.put(WORK+'/events/'+second['id'],json={'expected_version':0,'predecessor_ids':[first['id']]})
    assert detail.status_code==200,detail.text
    assert (await client.put(WORK+'/events/'+second['id'],json={'expected_version':0})).status_code==409
    moved=await post(client,ROOT+'/calendar/'+first['id']+'/reschedule-preview',{
        'starts_at':(START+timedelta(hours=3)).isoformat(),'ends_at':(START+timedelta(hours=4)).isoformat()})
    assert any('Dependent' in c['reason'] for c in moved['conflicts'])
    await sign_in(client,'otherofficer')
    assert (await client.get(WORK+'/events/'+first['id'])).status_code==404


async def test_calendar_series_atomic_replay_and_occurrence_exception(client):
    drive,room=await setup(client)
    await post(client,WORK+'/blocks',{'title':'Second day exam','kind':'exam',
        'starts_at':(START+timedelta(days=1)).isoformat(),'ends_at':(START+timedelta(days=1,hours=2)).isoformat()})
    data={'event':event(drive,resource_ids=[room['id']]),'count':2,'interval_days':1,'idempotency_key':'test-series-1234567890'}
    response=await client.post(WORK+'/series',json=data)
    assert response.status_code==409,response.text
    rows=(await client.get(ROOT+'/calendar',params={'date_from':START.isoformat(),'date_to':(START+timedelta(hours=2)).isoformat()})).json()
    assert rows['items']==[]
    data['interval_days']=7
    created=await post(client,WORK+'/series',data)
    replay=await post(client,WORK+'/series',data)
    assert len(created['items'])==2 and {r['id'] for r in created['items']}=={r['id'] for r in replay['items']}


async def test_calendar_half_open_ranges_overnight_and_pagination(client):
    drive,_=await setup(client)
    night=START.replace(hour=23)
    for i in range(3):
        await post(client,ROOT+'/calendar',event(drive,night+timedelta(minutes=10*i),ends_at=(night+timedelta(hours=2)).isoformat()))
    params={'date_from':night.replace(hour=0).isoformat(),'date_to':(night.replace(hour=0)+timedelta(days=1)).isoformat(),'size':2}
    page=(await client.get(ROOT+'/calendar',params=params)).json()
    assert len(page['items'])==2 and page['truncated'] is True and page['total']==3
    next_page=(await client.get(ROOT+'/calendar',params={**params,'page':2})).json()
    assert len(next_page['items'])==1
    midnight=night.replace(hour=0)+timedelta(days=1)
    next_day=(await client.get(ROOT+'/calendar',params={'date_from':midnight.isoformat(),'date_to':(midnight+timedelta(days=1)).isoformat()})).json()
    assert len(next_day['items'])==3


async def test_calendar_slot_booking_public_confirmation_and_replay(client):
    drive,room=await setup(client)
    payload={'drive_id':drive['id'],'starts_at':START.isoformat(),'ends_at':(START+timedelta(hours=3)).isoformat(),
        'duration_minutes':30,'timezone':'UTC','resource_ids':[room['id']]}
    available=await post(client,WORK+'/slots',payload)
    assert available['items']
    booking=await post(client,WORK+'/bookings',{**payload,'title':'Recruiter interview planning'})
    token=booking['path'].split('/')[-1]
    client.headers.pop('Authorization',None)
    public=await client.get(WORK+'/booking/public/'+token)
    assert public.status_code==200 and 'drive_id' not in public.json() and 'resource_ids' not in public.json()
    response=await client.post(WORK+'/booking/public/'+token,json={'response':'accepted','slot':0,'name':'Recruiter'})
    assert response.status_code==200,response.text
    assert (await client.post(WORK+'/booking/public/'+token,json={'response':'accepted','slot':0,'name':'Recruiter'})).status_code==409
    assert (await client.get(WORK+'/booking/public/not-a-token')).status_code==404
    await sign_in(client)
    assert (await client.get(ROOT+'/calendar',params={'date_from':START.isoformat(),'date_to':(START+timedelta(hours=3)).isoformat()})).json()['total']==1


async def test_calendar_ics_review_duplicate_protection_and_unsupported_recurrence(client):
    drive,_=await setup(client)
    content='BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:external-123\r\nDTSTART:20300107T090000Z\r\nDTEND:20300107T100000Z\r\nSUMMARY:Recruiter\\, planning\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n'
    payload={'drive_id':drive['id'],'content':content}
    preview=await post(client,WORK+'/ics/preview',payload)
    assert preview['items'][0]['title']=='Recruiter, planning'
    first=await post(client,WORK+'/ics/commit',payload)
    second=await post(client,WORK+'/ics/commit',payload)
    assert first['items'][0]['id']==second['items'][0]['id']
    assert (await client.post(WORK+'/ics/preview',json={**payload,'content':content.replace('UID:external-123','RRULE:FREQ=DAILY\r\nUID:external-123')})).status_code==422
    assert (await client.post(WORK+'/ics/commit',json={**payload,'content':content.replace('090000','093000')})).status_code==409


async def test_calendar_batch_preview_does_not_schedule_and_confirm_is_idempotent(client):
    _,drive,role,application=await candidate(client)
    round=await post(client,LIFE+'/rounds',{'job_role_id':role['id'],'name':'Technical interview','sequence':1,'assessment_type':'technical_interview','duration_minutes':30})
    data={'round_id':round['id'],'application_ids':[application['id']],'starts_at':START.isoformat(),
        'ends_at':(START+timedelta(hours=3)).isoformat(),'timezone':'UTC','panels':[{'venue':'Interview room','interviewer_name':'Panel A'}]}
    preview=await post(client,WORK+'/batch/preview',data)
    assert len(preview['preview'])==1
    assert (await client.get(LIFE+'/interviews')).json()['total']==0
    committed=await post(client,WORK+'/batch/'+preview['id']+'/confirm',{})
    replay=await post(client,WORK+'/batch/'+preview['id']+'/confirm',{})
    assert committed['result']['successes']==1 and replay['id']==committed['id']
    assert (await client.get(LIFE+'/interviews')).json()['total']==1
