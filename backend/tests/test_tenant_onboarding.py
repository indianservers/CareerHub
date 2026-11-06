"""Enrollment state machine, privilege boundaries and cross-college access."""
from pathlib import Path
import pytest
from backend.app.core import settings
from .conftest import ident, sign_in

pytestmark = pytest.mark.asyncio
PREFIX = '/api/auth/onboarding'
PASSWORD = 'EnrollmentPass123!'


async def test_subscription_pause_resume(client):
    await sign_in(client)
    assert (await client.get(PREFIX + '/tenants')).status_code == 403
    await sign_in(client, 'platform_admin')
    rows = (await client.get(PREFIX + '/tenants')).json()
    foreign = next(row for row in rows if row['id'] == ident('campus-b'))
    assert foreign['users'] == 1 and foreign['active_users'] == 1
    path = PREFIX + '/tenants/' + foreign['id']
    assert (await client.patch(path, json={'status': 'active', 'subscription_status': 'paused', 'note': 'Payment hold'})).status_code == 422
    await sign_in(client, 'otherofficer')
    token = client.headers['Authorization']
    await sign_in(client, 'platform_admin')
    assert (await client.patch(path, json={'status': 'suspended', 'subscription_status': 'paused', 'note': 'Payment hold'})).status_code == 200
    assert (await client.patch(path, json={'status': 'active', 'note': 'Resume access'})).status_code == 422
    assert (await client.patch(path, json={'status': 'active', 'subscription_status': 'active', 'note': 'Payment received'})).status_code == 200
    client.headers['Authorization'] = token
    assert (await client.get('/api/me')).status_code == 401
    await sign_in(client, 'otherofficer')


@pytest.fixture(autouse=True)
def enrollment_config(monkeypatch, tmp_path):
    monkeypatch.setattr(settings(), 'onboarding_enabled', True)
    monkeypatch.setattr(settings(), 'student_onboarding_enabled', True)
    monkeypatch.setattr(settings(), 'onboarding_outbox', str(tmp_path))
    monkeypatch.setattr(settings(), 'external_delivery_enabled', False)


async def signup(client, kind='student', email='applicant@example.com', code='TEST', **extra):
    body = dict(name='New Applicant', email=email, password=PASSWORD, college_code=code)
    body.update(dict(college_name='New College', address='123 Campus Road', city='Hyderabad', state='Telangana', pincode='500001', contact_designation='Placement Officer', contact_phone='+919876543210', institute_email='office@example.com', institute_phone='+914023456789', principal_name='Principal Example', principal_email='principal@example.com', principal_phone='+919876543211') if kind == 'college'
                else dict(roll_number='NEW1', registration_number='NEWREG1'))
    body.update(extra)
    response = await client.post(PREFIX + '/' + kind + '-signup', json=body)
    assert response.status_code == 202, response.text
    assert 'verification_token' not in response.json() and PASSWORD not in response.text
    receipt = response.json()['receipt']
    status = await client.post(PREFIX + '/status', json={'token': receipt})
    row = status.json()
    token = (Path(settings().onboarding_outbox) / (row['id'] + '.txt')).read_text()
    return row, token, receipt


async def verified(client, **kwargs):
    row, token, receipt = await signup(client, **kwargs)
    response = await client.post(PREFIX + '/verify-email', json={'token': token})
    assert response.status_code == 200, response.text
    assert (await client.post(PREFIX + '/verify-email', json={'token': token})).status_code == 400
    return row, receipt


async def test_student_has_no_access_until_verified_and_approved(client):
    row, token, receipt = await signup(client)
    response = await client.post('/api/auth/login', json={'email': 'applicant@example.com', 'password': PASSWORD})
    assert response.status_code == 401
    await sign_in(client)
    assert (await client.get(PREFIX + '/student-requests')).json() == []
    decision = {'decision': 'approve', 'note': 'Verified against official roster'}
    assert (await client.post(PREFIX + f"/student-requests/{row['id']}/review", json=decision)).status_code == 409
    assert (await client.post(PREFIX + '/verify-email', json={'token': token})).status_code == 200
    pending = (await client.get(PREFIX + '/student-requests')).json()
    assert len(pending) == 1 and 'password_hash' not in str(pending)
    response = await client.post(PREFIX + f"/student-requests/{row['id']}/review", json=decision)
    assert response.status_code == 200, response.text
    assert response.json()['status'] == 'approved'
    assert (await client.post(PREFIX + f"/student-requests/{row['id']}/review", json=decision)).status_code == 409
    login = await client.post('/api/auth/login', json={'email': 'applicant@example.com', 'password': PASSWORD})
    assert login.status_code == 200, login.text
    client.headers['Authorization'] = 'Bearer ' + login.json()['access_token']
    me = (await client.get('/api/me')).json()
    assert me['institution_id'] == ident('campus-a') and me['student_id']
    assert me['permissions'] == ['self.read', 'self.write']
    assert (await client.get('/api/students/' + ident('foreign'))).status_code in {403, 404}
    assert (await client.get(PREFIX + '/student-requests')).status_code == 403
    status = (await client.post(PREFIX + '/status', json={'token': receipt})).json()
    assert status['status'] == 'approved' and 'email' not in status


async def test_other_college_cannot_review_or_list_request(client):
    row, _ = await verified(client)
    await sign_in(client, 'otherofficer')
    assert (await client.get(PREFIX + '/student-requests')).json() == []
    response = await client.post(PREFIX + f"/student-requests/{row['id']}/review", json={'decision': 'approve', 'note': 'Attempted foreign review'})
    assert response.status_code == 404
    assert (await client.get('/api/students/' + ident('own'))).status_code == 404


async def test_college_approval_requires_platform_permission(client):
    row, receipt = await verified(client, kind='college', code='NEW-CAMPUS')
    await sign_in(client)
    assert (await client.get(PREFIX + '/college-requests')).status_code == 403
    review_path = PREFIX + f"/college-requests/{row['id']}/review"
    assert (await client.post(review_path, json={'decision': 'approve', 'note': 'Checked college'})).status_code == 403
    # Even a college officer cannot assign the new platform role.
    response = await client.post('/api/users', json=dict(name='Escalation', email='escalation@example.com', password=PASSWORD, role='platform_admin'))
    assert response.status_code == 422
    await sign_in(client, 'platform_admin')
    assert len((await client.get(PREFIX + '/college-requests')).json()) == 1
    response = await client.post(review_path, json={'decision': 'approve', 'note': 'Official college affiliation verified'})
    assert response.status_code == 200, response.text
    login = await client.post('/api/auth/login', json={'email': 'applicant@example.com', 'password': PASSWORD})
    assert login.status_code == 200
    client.headers['Authorization'] = 'Bearer ' + login.json()['access_token']
    me = (await client.get('/api/me')).json()
    assert me['institution_code'] == 'NEW-CAMPUS' and me['institution_id'] != ident('campus-a')
    assert 'users.write' in me['permissions'] and 'platform.manage' not in me['permissions']
    assert me['setup_required'] is True
    catalog = await client.get('/api/catalog')
    assert catalog.status_code == 200, catalog.text
    config = catalog.json()['institution']['config']
    assert config['subscription_status'] == 'trial'
    assert config['trial_started_at']
    assert config['public_signup'] is False
    assert (await client.get(PREFIX + '/college-requests')).status_code == 403
    assert (await client.get(PREFIX + '/tenants')).status_code == 403
    assert (await client.get('/api/students')).status_code==409
    from .conftest import complete_college_setup
    await complete_college_setup(client)
    students = await client.get('/api/students')
    assert students.status_code == 200 and 'Own Student' not in students.text
    assert (await client.get('/api/students/' + ident('own'))).status_code == 404
    assert (await client.get('/api/companies/' + ident('foreign-company'))).status_code == 404


async def test_rejection_and_roster_conflicts_do_not_create_access(client):
    row, receipt = await verified(client, roll_number='A1', registration_number='WRONG')
    await sign_in(client)
    response = await client.post(PREFIX + f"/student-requests/{row['id']}/review", json={'decision': 'approve', 'note': 'Roster identity reviewed'})
    assert response.status_code == 409
    assert (await client.post('/api/auth/login', json={'email': 'applicant@example.com', 'password': PASSWORD})).status_code == 401
    response = await client.post(PREFIX + f"/student-requests/{row['id']}/review", json={'decision': 'reject', 'note': 'Identifiers do not match official roster'})
    assert response.status_code == 200
    assert (await client.post(PREFIX + '/status', json={'token': receipt})).json()['status'] == 'rejected'


async def test_suspend_revokes_access_and_refresh(client):
    await sign_in(client, 'otherofficer')
    old_token = client.headers['Authorization']
    old_refresh = client.cookies.get('placement_refresh')
    await sign_in(client, 'platform_admin')
    response = await client.patch(PREFIX + '/tenants/' + ident('campus-b'), json={'status': 'suspended', 'note': 'College access suspended for review'})
    assert response.status_code == 200, response.text
    client.headers['Authorization'] = old_token
    assert (await client.get('/api/me')).status_code == 401
    client.cookies.clear()
    client.cookies.set('placement_refresh', old_refresh)
    assert (await client.post('/api/auth/refresh')).status_code == 401
    assert (await client.post('/api/auth/login', json={'email': 'otherofficer@test.local', 'password': 'TestPassword123!'})).status_code == 403
    assert (await client.get(PREFIX + '/colleges?q=OTHER')).json() == []


async def test_tenant_identifier_injection_and_signup_flag(client, monkeypatch):
    response = await client.post(PREFIX + '/student-signup', json=dict(name='Attacker', email='attack@example.com', password=PASSWORD, college_code='TEST', roll_number='X', registration_number='Y', institution_id=ident('campus-b')))
    assert response.status_code == 422
    assert (await client.get(PREFIX + '/student-requests')).status_code == 401
    monkeypatch.setattr(settings(), 'onboarding_enabled', False)
    assert (await client.get(PREFIX + '/availability')).json() == {'enabled': False}
    assert (await client.get(PREFIX + '/colleges?q=TEST')).status_code == 503


async def test_scoping_survives_alternating_colleges_and_blocks_platform_demotions(client):
    for role, expected in [('officer', {'Own Student', 'Other Student'}), ('otherofficer', {'Foreign Student'}), ('officer', {'Own Student', 'Other Student'})]:
        await sign_in(client, role)
        rows = (await client.get('/api/students')).json()['items']
        assert {row['full_name'] for row in rows} == expected
    response = await client.patch('/api/users/' + ident('platform_admin'), json={'active': False, 'role': 'student'})
    assert response.status_code == 403


async def test_expired_verification_can_be_rotated_using_private_receipt(client):
    from datetime import timedelta
    from backend.app.core import db
    from backend.app.main import app
    from backend.app.models import now
    from backend.app.onboarding import Enrollment
    row, old_token, receipt = await signup(client)
    async for session in app.dependency_overrides[db]():
        enrollment = await session.get(Enrollment, row['id'])
        enrollment.verification_expires = now() - timedelta(seconds=1)
        await session.commit()
    assert (await client.post(PREFIX + '/verify-email', json={'token': old_token})).status_code == 400
    response = await client.post(PREFIX + '/resend-verification', json={'token': receipt})
    assert response.status_code == 200
    assert (await client.post(PREFIX + '/verify-email', json={'token': old_token})).status_code == 400
    token = (Path(settings().onboarding_outbox) / (row['id'] + '.txt')).read_text()
    assert token != old_token
    assert (await client.post(PREFIX + '/verify-email', json={'token': token})).status_code == 200


async def test_cross_college_relationships_rejected_before_save(client):
    await sign_in(client, 'otherofficer')
    response = await client.post('/api/catalog/departments', json={'name': 'Foreign Department', 'code': 'FOREIGN'})
    assert response.status_code == 200, response.text
    department = response.json()['id']
    await sign_in(client)
    response = await client.post('/api/students', json={'full_name': 'Invalid Relationship', 'roll_number': 'CROSS', 'registration_number': 'CROSSREG', 'department_id': department})
    assert response.status_code in {404, 422}, response.text
    assert 'Invalid Relationship' not in (await client.get('/api/students')).text


async def test_suspended_college_queued_notifications_are_suppressed(client):
    from backend.app.core import db
    from backend.app.main import app
    from backend.app.models import Institution, User
    from backend.app.lifecycle.models import NotificationEvent
    from backend.app.communications.models import MessageDelivery
    from backend.app.communications.worker import process
    from backend.app.security import permissions
    async for session in app.dependency_overrides[db]():
        event = NotificationEvent(institution_id=ident('campus-a'), event_type='student.updated',
                                  entity_id=ident('own'), payload={'student_id': ident('own')}, status='pending')
        session.add(event)
        await session.flush()
        delivery = MessageDelivery(institution_id=ident('campus-a'), student_id=ident('own'),
                                   user_id=ident('student'), channel='in_app', subject='Private update', body='Private body', status='queued')
        session.add(delivery)
        institution = await session.get(Institution, ident('campus-a'))
        institution.status = 'suspended'
        await session.commit()
        actor = await session.get(User, ident('officer'))
        assert await permissions(session, actor) == set()
        await process(session)
        assert event.status == 'tenant_inactive'
        assert delivery.status == 'suppressed' and delivery.error_code == 'tenant_inactive'


async def test_internal_platform_institution_cannot_receive_public_student_signups(client):
    from backend.app.core import db
    from backend.app.main import app
    from backend.app.models import Institution
    async for session in app.dependency_overrides[db]():
        row = await session.get(Institution, ident('campus-b'))
        row.config = {'public_signup': False}
        await session.commit()
    assert (await client.get(PREFIX + '/colleges?q=OTHER')).json() == []
    response = await client.post(PREFIX + '/student-signup', json={'name': 'Applicant', 'email': 'internal@example.com', 'password': PASSWORD, 'college_code': 'OTHER', 'roll_number': 'X', 'registration_number': 'Y'})
    assert response.status_code == 422


async def test_malformed_college_settings_cannot_break_shared_lookup(client):
    from backend.app.core import db
    from backend.app.main import app
    from backend.app.models import Institution
    async for session in app.dependency_overrides[db]():
        row = await session.get(Institution, ident('campus-b'))
        row.config = {'public_signup': 'invalid boolean', 'location': {'invalid': 'shape'}}
        await session.commit()
    response = await client.get(PREFIX + '/colleges?q=OTHER')
    assert response.status_code == 200
    assert response.json() == [{'name': 'Other College', 'code': 'OTHER', 'location': ''}]


async def test_public_tpo_signup_blocks_students_and_privilege_injection(client, monkeypatch):
    monkeypatch.setattr(settings(), 'student_onboarding_enabled', False)
    response = await client.post(PREFIX + '/student-signup', json=dict(
        name='Student Applicant', email='blocked@example.com', password=PASSWORD,
        college_code='TEST', roll_number='X', registration_number='Y'))
    assert response.status_code == 403
    for extra in [{'institution_id': ident('campus-a')}, {'role': 'platform_admin'}]:
        response = await client.post(PREFIX + '/college-signup', json=dict(
            name='TPO Applicant', email='tpo@example.com', password=PASSWORD,
            college_name='Trial College', college_code='TRIAL', location='Hyderabad', **extra))
        assert response.status_code == 422
    await signup(client, kind='college', code='TRIAL')


async def test_professional_details_are_private_and_visible_to_platform_reviewer(client):
    row, receipt = await verified(client, kind='college', code='PROFESSIONAL')
    public = (await client.post(PREFIX + '/status', json={'token': receipt})).json()
    assert 'professional_details' not in public
    assert 'principal@example.com' not in str(public)
    await sign_in(client)
    assert (await client.get(PREFIX + '/college-requests')).status_code == 403
    await sign_in(client, 'platform_admin')
    request = (await client.get(PREFIX + '/college-requests')).json()[0]
    assert request['professional_details']['pincode'] == '500001'
    assert request['professional_details']['principal_email'] == 'principal@example.com'
    assert request['professional_details']['contact_designation'] == 'Placement Officer'
    assert request['website'] == ''


@pytest.mark.parametrize('field,value', [
    ('pincode', '000000'), ('pincode', '50001'), ('principal_email', 'invalid'),
    ('institute_email', 'bad'), ('contact_phone', '123'), ('principal_phone', 'abc'),
    ('website', 'javascript:alert(1)'), ('address', '  '), ('principal_name', ' '),
])
async def test_professional_signup_validation(client, field, value):
    body = dict(name='TPO Example', email='tpo@example.com', password=PASSWORD,
        college_name='Institute Example', college_code='VALID', address='123 Campus Road',
        city='Hyderabad', state='Telangana', pincode='500001', contact_designation='TPO',
        contact_phone='+919876543210', institute_email='office@example.com',
        institute_phone='+914023456789', principal_name='Principal Example',
        principal_email='principal@example.com', principal_phone='+919876543211')
    body[field] = value
    response = await client.post(PREFIX + '/college-signup', json=body)
    assert response.status_code == 422
