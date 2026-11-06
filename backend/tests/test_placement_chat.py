from datetime import timedelta

import pytest
from sqlalchemy import select

from backend.app.core import db
from backend.app.main import app
from backend.app.models import now, Institution
from backend.app.communications.chat import ChatMessage, publish_due
from .conftest import ident, sign_in

pytestmark = pytest.mark.asyncio
ROOT = '/api/auth/messaging'


async def create(client, kind='student', users=None, **extra):
    result = await client.post(ROOT + '/conversations', json={
        'kind': kind, 'title': 'Campus drive', 'user_ids': users if users is not None else [ident('student')], **extra})
    assert result.status_code == 201, result.text
    return result.json()['id']


async def send(client, thread, key='test-chat-message', **extra):
    result = await client.post(ROOT + f'/conversations/{thread}/messages', json={
        'body': 'Please confirm attendance', 'request_key': key, **extra})
    assert result.status_code == 201, result.text
    return result.json()


async def test_membership_tenant_isolation_and_read_receipts(client):
    await sign_in(client)
    thread = await create(client)
    message = await send(client, thread)
    path = ROOT + '/conversations/' + thread
    await sign_in(client, 'assistant')
    assert (await client.get(path)).status_code == 404
    assert (await client.get(ROOT + '/conversations')).json()['items'] == []
    await sign_in(client, 'otherofficer')
    assert (await client.get(path)).status_code == 404
    assert (await client.post(path + '/messages', json={'body': 'Intrusion', 'request_key': 'foreign-attempt'})).status_code == 404
    await sign_in(client, 'student')
    listing = (await client.get(ROOT + '/conversations')).json()['items']
    assert listing[0]['unread'] == 1
    assert (await client.post(path + '/read', json={'message_id': message['id']})).status_code == 200
    assert (await client.get(ROOT + '/conversations')).json()['items'][0]['unread'] == 0
    await send(client, thread, key='student-reply', body='Confirmed, thank you')
    await sign_in(client)
    detail = (await client.get(path)).json()
    assert detail['messages'][0]['read_count'] == 1
    assert len(detail['messages']) == 2


async def test_students_can_contact_staff_but_cannot_enumerate_peers_or_broadcast(client):
    await sign_in(client, 'student')
    directory = (await client.get(ROOT + '/directory')).json()
    assert directory['users'] and all(u['kind'] == 'tpo' for u in directory['users'])
    assert directory['contacts'] == []
    thread = await create(client, users=[ident('officer')])
    await send(client, thread)
    for kind in ['broadcast', 'hr', 'tpo']:
        assert (await client.post(ROOT + '/conversations', json={'kind': kind, 'title': 'Not allowed', 'user_ids': [ident('officer')]})).status_code == 403
    assert (await client.post(ROOT + '/conversations', json={'kind': 'student', 'title': 'Foreign', 'user_ids': [ident('otherofficer')]})).status_code == 404
    await sign_in(client)
    broadcast = await create(client, kind='broadcast')
    await send(client, broadcast)
    await sign_in(client, 'student')
    assert (await client.get(ROOT + '/conversations/' + broadcast)).json()['can_send'] is False
    assert (await client.post(ROOT + f'/conversations/{broadcast}/messages', json={'body': 'Reply', 'request_key': 'broadcast-reply'})).status_code == 403


async def test_schedule_visibility_cancel_idempotency_and_worker(client):
    await sign_in(client)
    thread = await create(client)
    future = (now() + timedelta(hours=1)).isoformat()
    message = await send(client, thread, scheduled_at=future)
    assert message['status'] == 'scheduled'
    assert (await send(client, thread, scheduled_at=future))['id'] == message['id']
    assert (await client.post(ROOT + f'/conversations/{thread}/messages', json={'body': 'Changed', 'request_key': 'test-chat-message'})).status_code == 409
    assert (await client.post(ROOT + f'/conversations/{thread}/messages', json={'body': 'Invalid', 'request_key': 'bad-date-test', 'scheduled_at': '2020-01-01T10:00:00'})).status_code == 422
    cancelled = await send(client, thread, key='cancel-this-message', scheduled_at=future)
    assert (await client.post(ROOT + f'/conversations/{thread}/messages/{cancelled["id"]}/cancel')).status_code == 200
    await sign_in(client, 'student')
    assert (await client.get(ROOT + '/conversations/' + thread)).json()['messages'] == []
    assert (await client.post(ROOT + f'/conversations/{thread}/messages/{message["id"]}/cancel')).status_code == 404
    async for session in app.dependency_overrides[db]():
        assert await publish_due(session) == 0
        row = await session.get(ChatMessage, message['id'])
        row.scheduled_at = now() - timedelta(seconds=1)
        await session.commit()
        assert await publish_due(session) == 1
        assert await publish_due(session) == 0
    rows = (await client.get(ROOT + '/conversations/' + thread)).json()['messages']
    assert len(rows) == 1 and rows[0]['status'] == 'available'


async def test_suspended_tenant_reminder_never_publishes(client):
    await sign_in(client)
    thread = await create(client)
    message = await send(client, thread, scheduled_at=(now() + timedelta(hours=1)).isoformat())
    async for session in app.dependency_overrides[db]():
        row = await session.get(ChatMessage, message['id'])
        row.scheduled_at = now() - timedelta(seconds=1)
        campus = await session.get(Institution, ident('campus-a'))
        campus.status = 'suspended'
        await session.commit()
        await publish_due(session)
        assert row.status == 'blocked'


async def test_private_attachments_cannot_be_reused_or_downloaded_by_nonmembers(client):
    await sign_in(client)
    thread = await create(client)
    path = ROOT + '/conversations/' + thread
    response = await client.post(path + '/attachments', files={'file': ('instructions.txt', b'Bring two resumes', 'text/plain')})
    assert response.status_code == 201, response.text
    attachment = response.json()
    url = path + '/attachments/' + attachment['id']
    await sign_in(client, 'student')
    assert (await client.get(url)).status_code == 404
    await sign_in(client)
    await send(client, thread, attachment_ids=[attachment['id']])
    assert (await client.post(path + '/messages', json={'body': 'Reuse', 'request_key': 'reuse-attachment', 'attachment_ids': [attachment['id']]})).status_code == 404
    await sign_in(client, 'student')
    assert (await client.get(url)).content == b'Bring two resumes'
    await sign_in(client, 'assistant')
    assert (await client.get(url)).status_code == 404
    await sign_in(client, 'otherofficer')
    assert (await client.get(url)).status_code == 404
    await sign_in(client)
    bad = await client.post(path + '/attachments', files={'file': ('pretend.png', b'not an image', 'image/png')})
    assert bad.status_code == 422


async def test_hr_contact_link_is_staff_only(client):
    from backend.app.operations.models import HR
    await sign_in(client)
    async for session in app.dependency_overrides[db]():
        contact = HR(institution_id=ident('campus-a'), full_name='Example Recruiter', whatsapp_number='+919876543210', data={})
        session.add(contact)
        await session.commit()
        contact_id = contact.id
    directory = (await client.get(ROOT + '/directory')).json()
    assert directory['contacts'][0]['name'] == 'Example Recruiter'
    thread = await create(client, kind='hr', users=[ident('assistant')], contact_id=contact_id)
    assert (await client.get(ROOT + '/conversations/' + thread)).json()['contact']['whatsapp_number'] == '+919876543210'
    invalid = await client.post(ROOT + '/conversations', json={'kind': 'hr', 'title': 'Private', 'user_ids': [ident('student')], 'contact_id': contact_id})
    assert invalid.status_code == 422
    await sign_in(client, 'student')
    assert (await client.get(ROOT + '/conversations/' + thread)).status_code == 404


async def test_broadcast_recipient_identities_are_private(client):
    from backend.app.models import User, UserRole
    await sign_in(client)
    async for session in app.dependency_overrides[db]():
        student = await session.get(User, ident('student'))
        peer = User(id=ident('chat-peer'), institution_id=ident('campus-a'), name='Private Peer',
                    email='chat-peer@example.test', password_hash=student.password_hash)
        session.add(peer)
        await session.flush()
        session.add(UserRole(user_id=peer.id, role_id=ident('role.student')))
        await session.commit()
    thread = await create(client, kind='broadcast', users=[ident('student'), ident('chat-peer')])
    await send(client, thread)
    await sign_in(client, 'student')
    result = (await client.get(ROOT + '/conversations/' + thread)).json()
    assert result['member_count'] == 3
    assert {m['id'] for m in result['members']} == {ident('officer'), ident('student')}
    assert 'Private Peer' not in str(result)


async def test_provider_broadcast_waits_for_schedule(client):
    from backend.app.communications.models import MessageDelivery
    from backend.app.communications.worker import process
    await sign_in(client)
    root = '/api/v1/communications'
    templates = (await client.post(root + '/templates/initialize')).json()['items']
    template = next(t for t in templates if t['key'] == 'interview' and t['channel'] == 'in_app')
    payload = {'template_id': template['id'], 'channel': 'in_app', 'audience': {'kind': 'individual', 'student_ids': [ident('own')]},
               'scheduled_at': (now() + timedelta(hours=1)).isoformat(), 'idempotency_key': 'scheduled-broadcast'}
    preview = (await client.post(root + '/audience-preview', json=payload)).json()
    result = await client.post(root + '/batches', json={**payload, 'review_token': preview['review_token']})
    assert result.status_code == 202, result.text
    async for session in app.dependency_overrides[db]():
        await process(session)
        row = await session.scalar(select(MessageDelivery).where(MessageDelivery.batch_id == result.json()['id']))
        assert row.status == 'queued'
        row.next_attempt_at = now() - timedelta(seconds=1)
        await session.commit()
        await process(session)
        await session.refresh(row)
        assert row.status == 'available'
