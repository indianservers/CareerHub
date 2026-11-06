"""Approval-based college and student enrollment, through the auth connection.

Applicants are not users. Only verified, reviewed applications create access.
No public endpoint returns passwords, verification tokens or applicant lists.
"""
import hashlib
import re
import secrets
from datetime import timedelta, timezone
from pathlib import Path
from typing import Literal
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from pydantic import Field, field_validator
from sqlalchemy import CheckConstraint, DateTime, ForeignKey, JSON, String, Text, cast, func, or_, select, update
from sqlalchemy.orm import Mapped, mapped_column

from .auth_limits import enforce
from .core import Base, db, settings
from .models import Audit, Institution, Record, Refresh, Role, Student, User, UserRole, now
from .schemas import Credentials, Strict
from .security import guard_origin, hasher, password_policy, require


class Enrollment(Record, Base):
    __tablename__ = 'enrollment_requests'
    kind: Mapped[str] = mapped_column(String(16))
    # College applications have no institution until approval.
    target_id: Mapped[str | None] = mapped_column(ForeignKey('institutions.id'), index=True)
    email: Mapped[str] = mapped_column(String(254), unique=True)
    name: Mapped[str] = mapped_column(String(150))
    password_hash: Mapped[str | None] = mapped_column(String(300))
    college_name: Mapped[str] = mapped_column(String(200), default='')
    college_code: Mapped[str] = mapped_column(String(40), default='')
    location: Mapped[str] = mapped_column(String(200), default='')
    website: Mapped[str] = mapped_column(String(300), default='')
    professional_details: Mapped[dict] = mapped_column(JSON, default=dict, server_default='{}')
    roll_number: Mapped[str] = mapped_column(String(60), default='')
    registration_number: Mapped[str] = mapped_column(String(60), default='')
    status: Mapped[str] = mapped_column(String(24), default='verification_pending', index=True)
    receipt_digest: Mapped[str] = mapped_column(String(64), unique=True)
    verification_digest: Mapped[str] = mapped_column(String(64), unique=True)
    verification_expires: Mapped[object] = mapped_column(DateTime(timezone=True))
    verified_at: Mapped[object | None] = mapped_column(DateTime(timezone=True))
    reviewed_by: Mapped[str | None] = mapped_column(ForeignKey('users.id'))
    reviewed_at: Mapped[object | None] = mapped_column(DateTime(timezone=True))
    review_note: Mapped[str] = mapped_column(Text, default='')
    encrypted_token: Mapped[str | None] = mapped_column(String(500))
    delivery_status: Mapped[str] = mapped_column(String(32), default='queued')
    __table_args__ = (
        CheckConstraint("kind IN ('college','student')"),
        CheckConstraint("status IN ('verification_pending','pending','approved','rejected')"),
        CheckConstraint("kind <> 'student' OR target_id IS NOT NULL"),
    )


class Signup(Credentials):
    name: str = Field(min_length=2, max_length=150)
    email: str = Field(min_length=3, max_length=254)
    password: str = Field(min_length=12, max_length=256)

    @field_validator('email')
    @classmethod
    def email_valid(cls, value):
        value = value.lower()
        if not re.fullmatch(r'[^\s@]+@[^\s@]+\.[^\s@]+', value):
            raise ValueError('Enter a valid email address')
        return value


class CollegeSignup(Signup):
    college_name: str = Field(min_length=2, max_length=200)
    college_code: str = Field(min_length=2, max_length=40)
    address: str = Field(min_length=5, max_length=500)
    city: str = Field(min_length=2, max_length=100)
    state: str = Field(min_length=2, max_length=100)
    pincode: str = Field(pattern=r'^[1-9][0-9]{5}$')
    contact_designation: str = Field(min_length=2, max_length=100)
    contact_phone: str = Field(min_length=8, max_length=30)
    institute_email: str = Field(min_length=3, max_length=254)
    institute_phone: str = Field(min_length=8, max_length=30)
    principal_name: str = Field(min_length=2, max_length=150)
    principal_email: str = Field(min_length=3, max_length=254)
    principal_phone: str = Field(min_length=8, max_length=30)
    website: str = Field(default='', max_length=300)

    @field_validator('college_name', 'address', 'city', 'state', 'pincode',
                     'contact_designation', 'contact_phone', 'institute_email',
                     'institute_phone', 'principal_name', 'principal_email',
                     'principal_phone', 'website', mode='before')
    @classmethod
    def strip_labels(cls, value):
        return value.strip() if isinstance(value, str) else value

    @field_validator('principal_email', 'institute_email')
    @classmethod
    def official_email_valid(cls, value):
        return Signup.email_valid(value)

    @field_validator('contact_phone', 'institute_phone', 'principal_phone')
    @classmethod
    def phone_valid(cls, value):
        from .contact_validation import phone
        return phone(value)

    @field_validator('website')
    @classmethod
    def website_valid(cls, value):
        from urllib.parse import urlsplit
        if value:
            parsed = urlsplit(value)
            if parsed.scheme not in {'http', 'https'} or not parsed.hostname or parsed.username or parsed.password:
                raise ValueError('Enter a valid http:// or https:// website, or leave blank')
        return value

    @field_validator('college_code')
    @classmethod
    def code_valid(cls, value):
        value = value.strip().upper()
        if not re.fullmatch(r'[A-Z0-9][A-Z0-9_-]{1,39}', value):
            raise ValueError('Use 2–40 letters, digits, underscores or hyphens')
        return value


class StudentSignup(Signup):
    college_code: str = Field(min_length=2, max_length=40)
    roll_number: str = Field(min_length=1, max_length=60)
    registration_number: str = Field(min_length=1, max_length=60)

    @field_validator('roll_number', 'registration_number', 'college_code')
    @classmethod
    def strip_identifiers(cls, value):
        value = value.strip()
        if not value:
            raise ValueError('Identifier cannot be blank')
        return value


class Token(Strict):
    token: str = Field(min_length=32, max_length=200)


class Decision(Strict):
    decision: Literal['approve', 'reject']
    note: str = Field(min_length=3, max_length=1000)


class TenantState(Strict):
    status: Literal['active', 'suspended', 'closed']
    subscription_status: Literal['trial', 'active', 'paused', 'cancelled'] | None = None
    note: str = Field(min_length=3, max_length=1000)


router = APIRouter(prefix='/api/auth/onboarding', tags=['College onboarding'])


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def enabled():
    if not settings().onboarding_enabled:
        raise HTTPException(503, 'College and student signup is disabled')


def public_enrollment(institution):
    return (institution.config or {}).get('public_signup') not in (False, 0, 'false')


def location(institution):
    value = (institution.config or {}).get('location', '')
    return value[:200] if isinstance(value, str) else ''


def audit(session, actor, action, row, note=''):
    session.add(Audit(institution_id=actor.institution_id, actor_id=actor.id,
                      action=action, entity=row.__tablename__, entity_id=row.id,
                      correlation_id=secrets.token_hex(16), summary={'note': note}))


def view(row, private=False):
    result = {'id': row.id, 'kind': row.kind, 'status': row.status,
              'college_name': row.college_name, 'college_code': row.college_code,
              'location': row.location, 'created_at': row.created_at,
              'verified_at': row.verified_at, 'reviewed_at': row.reviewed_at,
              'review_note': row.review_note, 'delivery_status': row.delivery_status}
    if private:
        result['professional_details'] = row.professional_details or {}
        result.update(name=row.name, email=row.email, website=row.website,
                      roll_number=row.roll_number, registration_number=row.registration_number)
    return result


@router.get('/availability')
async def availability():
    return {'enabled': settings().onboarding_enabled}


@router.get('/colleges')
async def colleges(request: Request, q: str = Query(min_length=2, max_length=100), session=Depends(db)):
    enabled()
    await enforce(session, request, 'college-lookup', 60)
    if len(q.strip()) < 2:
        raise HTTPException(422, 'Enter at least two characters of the college name or code')
    query = q.strip().lower().replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_')
    # Do not cast arbitrary college-owned JSON to a PostgreSQL boolean: one
    # malformed setting must not break the shared public lookup for all colleges.
    visible = func.coalesce(cast(Institution.config['public_signup'].as_string(), String), 'true').not_in(['false', '0'])
    rows = (await session.scalars(select(Institution).where(Institution.status == 'active', visible,
        or_(func.lower(Institution.name).like('%' + query + '%', escape='\\'),
            func.lower(Institution.code) == q.strip().lower())).order_by(Institution.name).limit(20))).all()
    return [{'name': row.name, 'code': row.code, 'location': location(row)} for row in rows]


async def submit(data, kind, request, session):
    enabled()
    guard_origin(request)
    await enforce(session, request, 'enrollment-signup', 10)
    config = settings()
    if config.environment == 'production' and not (config.external_delivery_enabled and config.smtp_host and config.mfa_encryption_key):
        raise HTTPException(503, 'Signup email delivery is not configured')
    values = data.model_dump(exclude={'password'})
    if kind == 'college':
        detail_fields = ('address', 'city', 'state', 'pincode', 'contact_designation',
                         'contact_phone', 'institute_email', 'institute_phone',
                         'principal_name', 'principal_email', 'principal_phone')
        values['professional_details'] = {key: values.pop(key) for key in detail_fields}
        values['location'] = (values['professional_details']['city'] + ', ' + values['professional_details']['state'])[:200]
    values['password_hash'] = hasher.hash(password_policy(data.password))
    values['college_code'] = data.college_code.strip().upper()
    if await session.scalar(select(User.id).where(func.lower(User.email) == data.email)) or await session.scalar(select(Enrollment.id).where(Enrollment.email == data.email)):
        raise HTTPException(409, 'This email already has an account or enrollment request. Sign in or check your request status.')
    if kind == 'student':
        institution = await session.scalar(select(Institution).where(func.upper(Institution.code) == values['college_code'], Institution.status == 'active'))
        if not institution or not public_enrollment(institution):
            raise HTTPException(422, 'Select an active college using its college code')
        values.update(target_id=institution.id, college_name=institution.name,
                      location=location(institution))
    elif await session.scalar(select(Institution.id).where(func.upper(Institution.code) == values['college_code'])):
        raise HTTPException(409, 'This college code is already registered. Contact its administrator.')
    raw, receipt = secrets.token_urlsafe(36), secrets.token_urlsafe(36)
    row = Enrollment(kind=kind, **values, receipt_digest=digest(receipt),
                     verification_digest=digest(raw), verification_expires=now() + timedelta(minutes=30))
    if config.external_delivery_enabled and config.smtp_host and config.mfa_encryption_key:
        from .mfa import cipher
        row.encrypted_token = cipher().encrypt(raw.encode()).decode()
    else:
        row.delivery_status = 'local'
    session.add(row)
    await session.flush()
    if row.delivery_status == 'local':
        # Private development outbox, never part of an HTTP response or log.
        directory = Path(config.onboarding_outbox)
        directory.mkdir(parents=True, exist_ok=True)
        (directory / (row.id + '.txt')).write_text(raw, encoding='utf-8')
    await session.commit()
    return {'receipt': receipt, 'status': row.status,
            'message': 'Verify your email, then wait for approval. Save this receipt to check your status.'}


@router.post('/college-signup', status_code=202)
async def college_signup(data: CollegeSignup, request: Request, session=Depends(db)):
    return await submit(data, 'college', request, session)


@router.post('/student-signup', status_code=202)
async def student_signup(data: StudentSignup, request: Request, session=Depends(db)):
    if not settings().student_onboarding_enabled:
        raise HTTPException(403, 'Public signup is for College TPOs only. Contact your college administrator.')
    return await submit(data, 'student', request, session)


@router.post('/verify-email')
async def verify(data: Token, request: Request, session=Depends(db)):
    enabled()
    guard_origin(request)
    await enforce(session, request, 'enrollment-verify', 15)
    row = await session.scalar(select(Enrollment).where(Enrollment.verification_digest == digest(data.token)).with_for_update())
    if not row or row.status != 'verification_pending' or row.verification_expires.replace(tzinfo=timezone.utc) <= now():
        raise HTTPException(400, 'Verification token is invalid, expired or already used')
    row.status, row.verified_at, row.encrypted_token = 'pending', now(), None
    row.delivery_status = 'verified'
    await session.commit()
    return {'status': 'pending', 'message': 'Email verified. Your application is awaiting approval.'}


@router.post('/status')
async def status(data: Token, request: Request, session=Depends(db)):
    await enforce(session, request, 'enrollment-status', 30)
    row = await session.scalar(select(Enrollment).where(Enrollment.receipt_digest == digest(data.token)))
    if not row:
        raise HTTPException(404, 'Enrollment request not found')
    return view(row)


@router.post('/resend-verification')
async def resend(data: Token, request: Request, session=Depends(db)):
    enabled()
    guard_origin(request)
    await enforce(session, request, 'enrollment-resend', 5)
    row = await session.scalar(select(Enrollment).where(Enrollment.receipt_digest == digest(data.token)).with_for_update())
    if not row or row.status != 'verification_pending':
        raise HTTPException(409, 'Only an unverified request can receive a new verification token')
    if row.verification_expires.replace(tzinfo=timezone.utc) > now() + timedelta(minutes=29):
        raise HTTPException(429, 'Wait one minute before requesting another verification email')
    config = settings()
    external = config.external_delivery_enabled and config.smtp_host and config.mfa_encryption_key
    if config.environment == 'production' and not external:
        raise HTTPException(503, 'Signup email delivery is not configured')
    if row.delivery_status in {'submitting', 'reconciliation_required'}:
        raise HTTPException(409, 'Delivery is awaiting reconciliation. Contact support.')
    raw = secrets.token_urlsafe(36)
    row.verification_digest = digest(raw)
    row.verification_expires = now() + timedelta(minutes=30)
    if external:
        from .mfa import cipher
        row.encrypted_token = cipher().encrypt(raw.encode()).decode()
        row.delivery_status = 'queued'
    else:
        directory = Path(config.onboarding_outbox)
        directory.mkdir(parents=True, exist_ok=True)
        (directory / (row.id + '.txt')).write_text(raw, encoding='utf-8')
        row.delivery_status = 'local'
    await session.commit()
    return {'message': 'A new verification token has been queued. The previous token is invalid.'}


@router.get('/college-requests')
async def college_requests(status: Literal['pending', 'verification_pending', 'approved', 'rejected'] = 'pending', user=Depends(require('platform.manage')), session=Depends(db)):
    rows = (await session.scalars(select(Enrollment).where(Enrollment.kind == 'college', Enrollment.status == status).order_by(Enrollment.created_at.desc()).limit(200))).all()
    return [view(row, True) for row in rows]


@router.get('/student-requests')
async def student_requests(user=Depends(require('users.write')), session=Depends(db)):
    rows = (await session.scalars(select(Enrollment).where(Enrollment.kind == 'student', Enrollment.target_id == user.institution_id,
        Enrollment.status == 'pending').order_by(Enrollment.created_at).limit(200))).all()
    return [view(row, True) for row in rows]


async def review(request_id, data, user, session, kind):
    statement = select(Enrollment).where(Enrollment.id == request_id, Enrollment.kind == kind)
    if kind == 'student':
        statement = statement.where(Enrollment.target_id == user.institution_id)
    row = await session.scalar(statement.with_for_update())
    if not row:
        raise HTTPException(404, 'Enrollment request not found')
    if row.status != 'pending' or not row.verified_at:
        raise HTTPException(409, 'Only verified pending applications can be reviewed')
    if data.decision == 'approve':
        if kind == 'college':
            if await session.scalar(select(Institution.id).where(func.upper(Institution.code) == row.college_code)):
                raise HTTPException(409, 'College code is already registered')
            institution = Institution(name=row.college_name, code=row.college_code,
                                      config={'location': row.location, 'website': row.website,
                                              'public_signup': False, 'subscription_status': 'trial',
                                              'trial_started_at': now().isoformat()})
            session.add(institution)
            await session.flush()
            row.target_id = institution.id
        else:
            institution = await session.scalar(select(Institution).where(Institution.id == row.target_id).with_for_update())
            if not institution or institution.status != 'active':
                raise HTTPException(409, 'College is not active')
        role = await session.scalar(select(Role).where(Role.name == ('officer' if kind == 'college' else 'student')))
        if not role:
            raise HTTPException(409, 'Initialize application roles before approving enrollment')
        if await session.scalar(select(User.id).where(func.lower(User.email) == row.email)):
            raise HTTPException(409, 'An account already uses this email')
        account = User(institution_id=row.target_id, name=row.name, email=row.email, password_hash=row.password_hash)
        session.add(account)
        await session.flush()
        session.add(UserRole(user_id=account.id, role_id=role.id))
        if kind == 'student':
            # Reviewers match an existing roster; neither identifier alone claims it.
            matches = (await session.scalars(select(Student).where(Student.institution_id == row.target_id,
                or_(func.lower(func.trim(Student.roll_number)) == row.roll_number.lower(),
                    func.lower(func.trim(Student.registration_number)) == row.registration_number.lower())).with_for_update())).all()
            if matches:
                if len(matches) != 1 or matches[0].roll_number.strip().lower() != row.roll_number.lower() or matches[0].registration_number.strip().lower() != row.registration_number.lower() or matches[0].user_id or matches[0].status == 'archived' or matches[0].archived_at:
                    raise HTTPException(409, 'Identifiers conflict with the college roster or the student already has an account')
                matches[0].user_id = account.id
            else:
                session.add(Student(institution_id=row.target_id, user_id=account.id, full_name=row.name,
                                    first_name=row.name, record_version=1, profile_verification_status='pending',
                                    created_by=user.id, updated_by=user.id,
                                    roll_number=row.roll_number, registration_number=row.registration_number))
        row.status = 'approved'
    else:
        row.status = 'rejected'
    row.password_hash = None
    row.reviewed_by, row.reviewed_at, row.review_note = user.id, now(), data.note
    audit(session, user, 'enrollment.' + row.status, row, data.note)
    await session.commit()
    return view(row)


@router.post('/college-requests/{request_id}/review')
async def review_college(request_id: UUID, data: Decision, user=Depends(require('platform.manage')), session=Depends(db)):
    return await review(str(request_id), data, user, session, 'college')


@router.post('/student-requests/{request_id}/review')
async def review_student(request_id: UUID, data: Decision, user=Depends(require('users.write')), session=Depends(db)):
    return await review(str(request_id), data, user, session, 'student')


@router.get('/tenants')
async def tenants(user=Depends(require('platform.manage')), session=Depends(db)):
    rows = (await session.scalars(select(Institution).order_by(Institution.name).limit(200))).all()
    counts = dict((await session.execute(select(User.institution_id, func.count(User.id)).group_by(User.institution_id))).all())
    active = dict((await session.execute(select(User.institution_id, func.count(User.id)).where(User.active.is_(True)).group_by(User.institution_id))).all())
    return [{'id': row.id, 'name': row.name, 'code': row.code, 'status': row.status,
             'created_at': row.created_at, 'users': counts.get(row.id, 0),
             'active_users': active.get(row.id, 0),
             'subscription_status': (row.config or {}).get('subscription_status', 'unconfigured'),
             'trial_started_at': (row.config or {}).get('trial_started_at'),
             'subscription_updated_at': (row.config or {}).get('subscription_updated_at')}
            for row in rows]


@router.patch('/tenants/{tenant_id}')
async def tenant_state(tenant_id: UUID, data: TenantState, user=Depends(require('platform.manage')), session=Depends(db)):
    row = await session.scalar(select(Institution).where(Institution.id == str(tenant_id)).with_for_update())
    if not row:
        raise HTTPException(404, 'College not found')
    if row.id == user.institution_id and data.status != 'active':
        raise HTTPException(409, 'You cannot suspend your own platform administrator institution')
    if data.subscription_status in {'paused', 'cancelled'} and data.status == 'active':
        raise HTTPException(422, 'Paused or cancelled subscriptions require suspended or closed access')
    if data.status == 'active' and (data.subscription_status or (row.config or {}).get('subscription_status')) in {'paused', 'cancelled'}:
        raise HTTPException(422, 'Resume the subscription before activating college access')
    before = {'status': row.status, 'subscription_status': (row.config or {}).get('subscription_status')}
    row.status = data.status
    if data.subscription_status is not None:
        row.config = {**(row.config or {}), 'subscription_status': data.subscription_status,
                      'subscription_updated_at': now().isoformat()}
    if row.status != 'active':
        ids = select(User.id).where(User.institution_id == row.id)
        await session.execute(update(Refresh).where(Refresh.user_id.in_(ids)).values(revoked=True))
    audit(session, user, 'institution.' + row.status, row, data.note + ' | previous=' + str(before) + ' | subscription=' + str((row.config or {}).get('subscription_status')))
    await session.commit()
    return {'status': row.status}


async def process_delivery(session):
    """Called by the existing auth delivery worker; never log secret content."""
    await session.execute(update(Enrollment).where(Enrollment.status == 'verification_pending', Enrollment.verification_expires <= now()).values(encrypted_token=None, delivery_status='expired'))
    await session.execute(update(Enrollment).where(Enrollment.delivery_status == 'submitting', Enrollment.updated_at < now() - timedelta(minutes=5)).values(delivery_status='reconciliation_required'))
    await session.commit()
    config = settings()
    if not (config.external_delivery_enabled and config.smtp_host and config.mfa_encryption_key):
        return
    from .mfa import cipher
    from .communications.providers import SMTPAdapter
    for _ in range(10):
        row = await session.scalar(select(Enrollment).where(Enrollment.delivery_status == 'queued', Enrollment.status == 'verification_pending', Enrollment.verification_expires > now()).order_by(Enrollment.created_at).limit(1).with_for_update(skip_locked=True))
        if not row:
            break
        token = cipher().decrypt(row.encrypted_token.encode()).decode()
        row.delivery_status = 'submitting'
        await session.commit()
        try:
            await SMTPAdapter().send(row.email, 'CampusHub email verification',
                'Enter this token in Verify signup email: ' + token + '\nIt expires in 30 minutes. College access requires separate approval.', delivery_id=row.id)
            row.delivery_status, row.encrypted_token = 'submitted', None
        except Exception:
            row.delivery_status = 'reconciliation_required'
        await session.commit()
