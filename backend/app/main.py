from .storage.service import generated as storage_generated
from backend.app.student360.contact_summary import enrich as enrich_student_contacts
from typing import Literal
import csv
import hashlib
import io
import json
import logging
import re
import uuid
import secrets
import time
import asyncio
from contextlib import asynccontextmanager,suppress
from collections import defaultdict, deque
from datetime import timedelta
from pathlib import Path
from fastapi import Query, FastAPI, Depends, HTTPException, Request, Response, UploadFile, File
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import StreamingResponse, FileResponse, JSONResponse
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from starlette.middleware.trustedhost import TrustedHostMiddleware
from .http_security import SecurityLimitsMiddleware,reject_protected_input
from sqlalchemy import select, func, or_, update
from sqlalchemy.exc import IntegrityError
from .core import db, settings
from .models import *
from . import tenant_guards
from .schemas import *
from .security import current, require, permissions, hasher, issue, rotate, guard_origin, password_policy
from .student360 import service as student_service
from .student360.documents import router as document_router
from .student360.exchange import router as exchange_router
from .student360.router import router as student_router
from .student360.merge import router as student_merge_router
from .student360.photos import router as photo_router
from .student360.intake import router as intake_router
from .student360.directory import router as directory_router
from .student360.data_entry import router as data_entry_router
from .student360.master_hub import router as master_hub_router
from .operations.router import router as operations_router
from .operations.calendar import router as calendar_router
from .operations.exports import router as operations_export_router
from .operations.company_files import router as company_files_router
from .operations.crm import router as crm_router, reminder_worker
from .operations.crm_lifecycle import router as crm_lifecycle_router
from .operations.drive_lifecycle import router as drive_lifecycle_router
from .operations.exports import resume_exports
from .lifecycle.router import router as lifecycle_router
from .lifecycle.offers import router as lifecycle_offer_router
from .lifecycle.bulk import router as lifecycle_bulk_router
from .lifecycle.reports import router as lifecycle_report_router
from .lifecycle.timeline import router as lifecycle_timeline_router
from .mfa import router as mfa_router, MFAFactor
from .auth_limits import enforce as auth_budget
from .recovery import run as recovery_delivery_worker
from .communications.router import router as communication_router
from .communications.worker import run as communication_worker, run_external as external_delivery_worker
from .grids.schedules import run as scheduled_report_worker
from .grids.reports import router as custom_report_router
from .grids.schedules import router as report_schedule_router
from .lifecycle.analytics import router as analytics_router
from .lifecycle.imports import router as operational_import_router

@asynccontextmanager
async def lifespan(app):
    if settings().environment=='production':
        from .database_security import verify_deployment_roles
        await verify_deployment_roles()
    recovery=asyncio.create_task(resume_exports())
    messaging=asyncio.create_task(communication_worker())
    external_messaging=asyncio.create_task(external_delivery_worker())
    scheduled_reporting=asyncio.create_task(scheduled_report_worker())
    recovery_delivery=asyncio.create_task(recovery_delivery_worker())
    crm_reminders=asyncio.create_task(reminder_worker())
    try:
        yield
    finally:
        recovery.cancel()
        messaging.cancel()
        external_messaging.cancel()
        scheduled_reporting.cancel()
        recovery_delivery.cancel()
        crm_reminders.cancel()
        with suppress(asyncio.CancelledError):
            await crm_reminders
        with suppress(asyncio.CancelledError):
            await recovery
        with suppress(asyncio.CancelledError):
            await messaging
        with suppress(asyncio.CancelledError):
            await external_messaging
        with suppress(asyncio.CancelledError):
            await scheduled_reporting
        with suppress(asyncio.CancelledError):
            await recovery_delivery


app = FastAPI(title='PlacementOfficer API', version='0.5.0', lifespan=lifespan,dependencies=[Depends(reject_protected_input)],
    docs_url=None if settings().environment=='production' else '/docs',
    redoc_url=None if settings().environment=='production' else '/redoc',
    openapi_url=None if settings().environment=='production' else '/openapi.json')
app.add_middleware(TrustedHostMiddleware,allowed_hosts=settings().allowed_hosts)
app.add_middleware(CORSMiddleware, allow_origins=settings().cors_origins, allow_credentials=True,
                   allow_methods=['GET', 'POST', 'PUT', 'PATCH', 'DELETE'], allow_headers=['Authorization', 'Content-Type', 'If-Match', 'X-Candidate-Token'])
app.add_middleware(SecurityLimitsMiddleware)
from .drive_storage import router as drive_storage_router
app.include_router(drive_storage_router)
from .quiz_reports import router as quiz_router
app.include_router(quiz_router)
from .storage.router import router as cloud_storage_router
app.include_router(cloud_storage_router)
from .setup_checklist import router as setup_checklist_router
app.include_router(setup_checklist_router)
app.include_router(document_router)
app.include_router(photo_router)
app.include_router(exchange_router)
app.include_router(student_merge_router)
app.include_router(student_router)
app.include_router(data_entry_router)
app.include_router(master_hub_router)
app.include_router(company_files_router)
app.include_router(crm_router)
app.include_router(crm_lifecycle_router)
app.include_router(drive_lifecycle_router)
app.include_router(operations_router)
app.include_router(calendar_router)
app.include_router(operations_export_router)
app.include_router(lifecycle_router)
app.include_router(lifecycle_offer_router)
app.include_router(lifecycle_bulk_router)
app.include_router(lifecycle_report_router)
app.include_router(lifecycle_timeline_router)
app.include_router(communication_router)
from .communications.chat import router as chat_router
app.include_router(chat_router)
app.include_router(mfa_router)
from .onboarding import router as onboarding_router
app.include_router(onboarding_router)
app.include_router(custom_report_router)
app.include_router(report_schedule_router)
from .readiness import router as readiness_router
app.include_router(readiness_router)
app.include_router(analytics_router)
app.include_router(operational_import_router)
from .student360.intake_attachments import router as intake_attachment_router
app.include_router(intake_attachment_router)
app.include_router(intake_router)
app.include_router(directory_router)
log = logging.getLogger('placement')
login_attempts = defaultdict(deque)


@app.middleware('http')
async def correlation(request, call_next):
    request.state.correlation_id = str(uuid.uuid4())
    response = await call_next(request)
    response.headers['X-Request-ID'] = request.state.correlation_id
    response.headers['X-Content-Type-Options'] = 'nosniff'
    response.headers['Cache-Control'] = 'no-store'
    response.headers['X-Frame-Options']='DENY'
    response.headers['Referrer-Policy']='no-referrer'
    response.headers['Permissions-Policy']='camera=(), microphone=(), geolocation=()'
    policy="default-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'"
    if settings().environment!='production' and request.url.path in {'/docs','/redoc','/docs/oauth2-redirect'}:
        policy="frame-ancestors 'none'; base-uri 'self'"
    response.headers.setdefault('Content-Security-Policy',policy)
    if settings().environment=='production':response.headers['Strict-Transport-Security']='max-age=31536000; includeSubDomains'
    route=getattr(request.scope.get('route'),'path',request.url.path if request.url.path in {'/api/health'} else 'unmatched')
    log.info(json.dumps({'method': request.method, 'path': route, 'status': response.status_code, 'request_id': request.state.correlation_id}))
    return response

@app.exception_handler(RequestValidationError)
async def validation_error(request,error):
    # Pydantic's default error output includes the submitted input (passwords,
    # government identifiers, document metadata). Return only field diagnostics.
    return JSONResponse(status_code=422,content={'detail':[
        {'loc':list(item['loc']),'msg':item['msg'],'type':item['type']}
        for item in error.errors()]})


@app.exception_handler(IntegrityError)
async def conflict(request, error):
    return JSONResponse(status_code=409, content={'detail': 'Duplicate identifier or invalid reference. No changes were saved.'})


@app.exception_handler(HTTPException)
async def api_error(request, error):
    return JSONResponse(status_code=error.status_code, content=jsonable_encoder({'detail': error.detail}), headers=error.headers)


def public(record, exclude=()):
    if isinstance(record, Student):
        exclude = (*exclude, 'identity')
    if record.__tablename__.startswith('student_'):
        exclude = (*exclude, 'data')
    return {column.name: getattr(record, column.name) for column in record.__table__.columns if column.name not in exclude}


def audit(session, request, user, action, record):
    session.add(Audit(institution_id=user.institution_id, actor_id=user.id, action=action, entity=record.__tablename__,
                      entity_id=record.id, correlation_id=request.state.correlation_id, summary={'changed': True}))
    if hasattr(record, 'student_id') and record.__tablename__.startswith('student_'):
        from .student360.models import ChangeHistory
        session.add(ChangeHistory(institution_id=user.institution_id, student_id=record.student_id, actor_id=user.id,
            section=record.__tablename__, entity_id=record.id, action=action, before_values={}, after_values={'source': 'legacy_api'}, correlation_id=request.state.correlation_id))


def section_values(section, values):
    # Prevent unofficial verification flags and storage references in submitted metadata.
    if len(json.dumps(values)) > 20000:
        raise HTTPException(422, 'Section metadata is too large')
    if any(key in values for key in ['verification', 'verified', 'institution_id', 'student_id', 'storage_key']):
        raise HTTPException(422, 'Protected fields cannot be submitted')
    if section == 'qualifications':
        from decimal import Decimal, InvalidOperation
        for key in ['marks', 'maximum_marks', 'percentage']:
            if values.get(key) not in (None, ''):
                try:
                    number = Decimal(str(values[key]))
                    if not number.is_finite() or number < 0 or (key == 'percentage' and number > 100):
                        raise ValueError()
                    values[key] = str(number.quantize(Decimal('.01')))
                except (ValueError, InvalidOperation):
                    raise HTTPException(422, f'Invalid {key}')
        if values.get('marks') and values.get('maximum_marks') and Decimal(values['marks']) > Decimal(values['maximum_marks']):
            raise HTTPException(422, 'Marks cannot exceed maximum marks')
    return values


async def scoped(session, model, id, user):
    id = student_service.valid_id(id)
    record = await session.scalar(select(model).where(model.id == id, model.institution_id == user.institution_id))
    if not record:
        raise HTTPException(404, 'Record not found')
    return record


async def student_access(session, id, user, write=False):
    record = await scoped(session, Student, id, user)
    perms = await permissions(session, user)
    if ('students.write' if write else 'students.read') not in perms and record.user_id != user.id:
        raise HTTPException(404, 'Record not found')
    return record


@app.get('/api/health')
async def health(session=Depends(db)):
    await session.execute(select(1))
    return {'status': 'ok', 'phase': 3}


@app.post('/api/auth/login')
async def login(data: Login, request: Request, response: Response, session=Depends(db)):
    guard_origin(request)
    await auth_budget(session,request,'login',30)
    address = request.client.host if request.client else 'unknown'
    attempts = login_attempts[address]
    while attempts and attempts[0] < time.monotonic() - 60:
        attempts.popleft()
    if len(attempts) >= 30:
        raise HTTPException(429, 'Too many sign-in attempts. Wait one minute.')
    attempts.append(time.monotonic())
    user = await session.scalar(select(User).where(User.email == data.email.lower()).with_for_update())
    valid = False
    if user and user.active and (not user.locked_until or user.locked_until.replace(tzinfo=timezone.utc) <= now()):
        try:
            valid = hasher.verify(user.password_hash, data.password)
        except Exception:
            pass
    else:
        # Equal-cost hashing also limits account enumeration by response timing.
        hasher.hash(data.password)
    if not valid:
        if user:
            user.failures += 1
            if user.failures >= 5:
                user.locked_until = now() + timedelta(minutes=15)
            await session.commit()
        raise HTTPException(401, 'Invalid credentials or temporarily locked account')
    institution = await session.get(Institution, user.institution_id)
    if not institution or institution.status != 'active':
        raise HTTPException(403, 'Your college is not active. Contact the platform administrator.')
    factor=await session.scalar(select(MFAFactor).where(MFAFactor.user_id==user.id))
    staff=bool((await permissions(session,user)) & {'students.read','companies.read','admin.write','users.write','platform.manage'})
    if factor and factor.enabled or settings().require_staff_mfa and staff:
        from .mfa import challenge
        return await challenge(session,user,data.remember)
    user.failures = 0
    user.locked_until = None
    audit(session, request, user, 'auth.login', user)
    return await issue(session, user, response,remember=data.remember)


@app.post('/api/auth/refresh')
async def refresh(request: Request, response: Response, session=Depends(db)):
    return await rotate(request, response, session)


@app.post('/api/auth/logout')
async def logout(request: Request, response: Response, session=Depends(db)):
    guard_origin(request)
    digest = hashlib.sha256(request.cookies.get('placement_refresh', '').encode()).hexdigest()
    record = await session.scalar(select(Refresh).where(Refresh.digest == digest))
    if record:
        await session.execute(update(Refresh).where(Refresh.family == record.family).values(revoked=True))
        logout_user = await session.get(User, record.user_id)
        if logout_user:
            audit(session, request, logout_user, 'auth.logout', logout_user)
        await session.commit()
    response.delete_cookie('placement_refresh', path='/api/auth')
    response.delete_cookie('placement_remember', path='/api/auth')
    return {'ok': True}


@app.get('/api/me')
async def me(user=Depends(current), session=Depends(db)):
    student = await session.scalar(select(Student).where(Student.user_id == user.id))
    institution = await session.get(Institution, user.institution_id)
    from .setup_checklist import checklist,is_staff
    setup_required=is_staff(await permissions(session,user)) and not (await checklist(session,user.institution_id))['complete']
    return {**public(user, ('password_hash', 'failures', 'locked_until')), 'setup_required':setup_required, 'institution_name': institution.name, 'institution_code': institution.code, 'permissions': sorted(await permissions(session, user)), 'can_manage_storage': ('admin.write' in await permissions(session,user) and 'officer' in await student_service.role_names(session,user) and 'student' not in await student_service.role_names(session,user)),
            'student_id': student.id if student else None, 'editable_fields': institution.editable_fields,
            'ruhi_access': 'officer' in await student_service.role_names(session, user) and 'student' not in await student_service.role_names(session, user)}


@app.post('/api/auth/reset-request')
async def reset_request(data: ResetRequest, request: Request, session=Depends(db)):
    guard_origin(request)
    await auth_budget(session,request,'reset',10)
    # Delivery adapter is deliberately local-only until an institution configures email.
    if settings().environment not in {'development','test'} and not (settings().recovery_email_enabled and settings().external_delivery_enabled and settings().smtp_host):
        raise HTTPException(503, 'Password reset delivery is not configured. Contact your administrator.')
    user = await session.scalar(select(User).where(User.email == data.email.lower(), User.active == True))
    if user:
        recent = await session.scalar(select(PasswordReset.id).where(PasswordReset.user_id == user.id, PasswordReset.created_at > now() - timedelta(minutes=5)))
        if not recent:
            raw = secrets.token_urlsafe(48)
            reset=PasswordReset(user_id=user.id, digest=hashlib.sha256(raw.encode()).hexdigest(), expires=now() + timedelta(minutes=30))
            session.add(reset)
            if settings().recovery_email_enabled:
                from .mfa import cipher
                reset.encrypted_token=cipher().encrypt(raw.encode()).decode()
                reset.delivery_status='queued'
            else:
                folder = Path(settings().reset_outbox)
                folder.mkdir(parents=True, exist_ok=True)
                (folder / (str(uuid.uuid4()) + '.json')).write_text(json.dumps({'recipient': user.email, 'token': raw, 'expires_minutes': 30}))
            await session.commit()
    return {'message': 'If the account exists, a reset request has been prepared.'}


@app.post('/api/auth/reset-password')
async def reset_password(data: ResetPassword, request: Request, session=Depends(db)):
    guard_origin(request)
    await auth_budget(session,request,'reset-proof',10)
    password = password_policy(data.password)
    digest = hashlib.sha256(data.token.encode()).hexdigest()
    record = await session.scalar(select(PasswordReset).where(PasswordReset.digest == digest).with_for_update())
    if not record or record.used or record.expires.replace(tzinfo=timezone.utc) < now():
        raise HTTPException(400, 'Reset token is invalid or expired')
    user = await session.get(User, record.user_id)
    user.password_hash = hasher.hash(password)
    user.failures = 0
    user.locked_until = None
    await session.execute(update(PasswordReset).where(PasswordReset.user_id==user.id).values(used=True,encrypted_token=None,delivery_status='invalidated'))
    await session.execute(update(Refresh).where(Refresh.user_id == user.id).values(revoked=True))
    audit(session, request, user, 'password.reset', user)
    await session.commit()
    return {'ok': True}


@app.post('/api/auth/change-password')
async def change_password(data: PasswordChange, request: Request, response: Response, user=Depends(current), session=Depends(db)):
    guard_origin(request)
    if user.locked_until and user.locked_until.replace(tzinfo=timezone.utc)>now():
        raise HTTPException(429, 'Password attempts are temporarily locked; try later or use password reset')
    try:
        hasher.verify(user.password_hash, data.current_password)
    except Exception:
        user.failures+=1
        if user.failures>=5:user.locked_until=now()+timedelta(minutes=15)
        await session.commit()
        raise HTTPException(400, 'Current password is incorrect')
    if data.new_password == data.current_password:
        raise HTTPException(422, 'Choose a different password')
    user.password_hash = hasher.hash(password_policy(data.new_password))
    user.failures=0;user.locked_until=None
    await session.execute(update(PasswordReset).where(PasswordReset.user_id==user.id).values(used=True,encrypted_token=None,delivery_status='invalidated'))
    await session.execute(update(Refresh).where(Refresh.user_id == user.id).values(revoked=True))
    audit(session, request, user, 'password.change', user)
    response.delete_cookie('placement_refresh', path='/api/auth')
    await session.commit()
    return {'ok': True, 'sign_in_required': True}


@app.get('/api/catalog')
async def catalog(user=Depends(current), session=Depends(db)):
    institution_row=await session.get(Institution,user.institution_id)
    from .student360.entry_catalog import entry_catalog
    from .student360.master_hub import catalogs
    result = {'institution': public(institution_row), 'entry_choices':entry_catalog(institution_row.config),'master_hub':await catalogs(session,user,institution_row.config)}
    for key, model in [('departments', Department), ('courses', Course), ('batches', Batch)]:
        result[key] = [public(x) for x in (await session.scalars(select(model).where(model.institution_id == user.institution_id))).all()]
    return result


@app.put('/api/institution')
async def institution(data: InstitutionInput, request: Request, user=Depends(require('admin.write')), session=Depends(db)):
    if set(data.editable_fields) - set(SECTION_MODELS):
        raise HTTPException(422, 'Only profile section names can be student-editable')
    record = await session.get(Institution, user.institution_id)
    for key, value in data.model_dump().items():
        setattr(record, key, value)
    audit(session, request, user, 'update', record)
    await session.commit()
    return public(record)


@app.post('/api/catalog/{kind}')
async def add_catalog(kind: str, data: dict, request: Request, user=Depends(require('admin.write')), session=Depends(db)):
    model, allowed = {'departments': (Department, {'name', 'code'}), 'courses': (Course, {'name', 'semesters'}), 'batches': (Batch, {'name', 'admission_year', 'graduation_year'})}.get(kind, (None, set()))
    if not model or set(data) - allowed or not data.get('name'):
        raise HTTPException(422, 'Invalid catalog fields')
    from .setup_checklist import clean_catalog
    data=clean_catalog(kind,data)
    record = model(institution_id=user.institution_id, **data)
    session.add(record)
    await session.flush()
    audit(session, request, user, 'create', record)
    await session.commit()
    return public(record)


async def validate_references(session, data, user):
    for key, model in [('department_id', Department), ('course_id', Course), ('batch_id', Batch)]:
        if data.get(key):
            await scoped(session, model, data[key], user)


@app.get('/api/students')
async def students(q: str = '', academic_filters: str | None = Query(None, max_length=16000), department_id: str = '', batch_id: str = '', course_id: str = '', status: str = 'active',
                   min_cgpa: float | None = None, max_backlogs: int | None = None, verification: str = '',
                   page: int = 1, size: int = 20, sort: str = 'full_name', user=Depends(require('students.read')), session=Depends(db)):
    if page < 1 or not 1 <= size <= 100:
        raise HTTPException(422, 'Invalid pagination')
    query = select(Student).where(Student.institution_id == user.institution_id)
    if q:
        query = query.where(or_(Student.full_name.ilike(f'%{q}%'), Student.roll_number.ilike(f'%{q}%'), Student.registration_number.ilike(f'%{q}%')))
    for key, value in [('department_id', department_id), ('batch_id', batch_id), ('course_id', course_id), ('status', status)]:
        if value:
            query = query.where(getattr(Student, key) == value)
    if min_cgpa is not None:
        if not 0 <= min_cgpa <= 10:
            raise HTTPException(422, 'CGPA must be between 0 and 10')
        latest = select(Semester.cgpa).where(Semester.student_id == Student.id).order_by(Semester.number.desc()).limit(1).scalar_subquery()
        query = query.where(latest >= min_cgpa)
    if max_backlogs is not None:
        if max_backlogs < 0:
            raise HTTPException(422, 'Backlog count must be nonnegative')
        active = select(func.count()).select_from(Backlog).where(Backlog.student_id == Student.id, Backlog.cleared_at.is_(None)).scalar_subquery()
        query = query.where(active <= max_backlogs)
    if verification:
        if verification not in {'verified', 'pending'}:
            raise HTTPException(422, 'Invalid verification filter')
        query = query.where(select(Semester.id).where(Semester.student_id == Student.id, Semester.verification == verification).exists())
    from backend.app.student360.academic_filters import internal_columns, compile_expression
    condition = await compile_expression(session, user, academic_filters, internal_columns(Student.id, user.institution_id))
    if condition is not None: query = query.where(condition)
    total = await session.scalar(select(func.count()).select_from(query.subquery()))
    order = getattr(Student, sort.lstrip('-'), None) if sort.lstrip('-') in {'full_name', 'roll_number', 'created_at'} else None
    if order is None:
        raise HTTPException(422, 'Invalid sort')
    rows = (await session.scalars(query.order_by(order.desc() if sort.startswith('-') else order).offset((page - 1) * size).limit(size))).all()
    return {'items': await enrich_student_contacts(session, user, [await student_service.serialize(session, user, 'master', x) for x in rows], key='id'), 'total': total, 'page': page}


@app.post('/api/students', status_code=201)
async def add_student(data: StudentInput, request: Request, user=Depends(require('students.write')), session=Depends(db)):
    await validate_references(session, data.model_dump(), user)
    from .student360.compatibility import section_values as compat_values
    values = {'first_name': data.full_name, 'roll_number': data.roll_number, 'university_registration_number': data.registration_number,
        'department_id': data.department_id, 'course_id': data.course_id, 'academic_batch_id': data.batch_id}
    for key, value in data.identity.items():
        target = {'graduation_year': 'expected_graduation_year'}.get(key, key)
        if target in student_service.Master.model_fields:
            values[target] = value
        else:
            raise HTTPException(422, 'Use supported typed identity fields')
    record = await student_service.master_create(session, user, values, request)
    await session.commit()
    return await student_service.serialize(session, user, 'master', record)


@app.get('/api/students/{id}')
async def student_detail(id: str, user=Depends(current), session=Depends(db)):
    record = await student_access(session, id, user)
    result = await student_service.serialize(session, user, 'master', record)
    for key, model in {**SECTION_MODELS, 'semesters': Semester, 'backlogs': Backlog, 'history': PlacementEvent}.items():
        result[key] = [await student_service.serialize(session, user, key, x) for x in (await session.scalars(select(model).where(model.student_id == id, model.institution_id == user.institution_id))).all()]
    return result


@app.put('/api/students/{id}')
async def edit_student(id: str, data: StudentInput, request: Request, user=Depends(require('students.write')), session=Depends(db)):
    from .student360.compatibility import legacy_version
    record = await student_access(session, id, user, True)
    values = {'roll_number': data.roll_number, 'university_registration_number': data.registration_number,
        'department_id': data.department_id, 'course_id': data.course_id, 'academic_batch_id': data.batch_id}
    if data.full_name != record.full_name:
        values.update(first_name=data.full_name, middle_name=None, last_name=None)
    for key, value in data.identity.items():
        values[{'graduation_year': 'expected_graduation_year'}.get(key, key)] = value
    await student_service.master_patch(session, user, record, values, legacy_version(request), request)
    await session.commit()
    return await student_service.serialize(session, user, 'master', record)


@app.post('/api/students/{id}/archive')
async def archive_student(id: str, request: Request, user=Depends(require('students.archive')), session=Depends(db)):
    record = await scoped(session, Student, id, user)
    record.status = 'archived'
    audit(session, request, user, 'archive', record)
    await session.commit()
    return {'ok': True}


@app.post('/api/students/{id}/sections/{section}')
async def add_section(id: str, section: str, data: SectionInput, request: Request, user=Depends(current), session=Depends(db)):
    from .student360.compatibility import section_values as compat_values
    owner = await student_access(session, id, user, True)
    if section not in SECTION_MODELS:
        raise HTTPException(404, 'Unknown section')
    values = compat_values(section, data.data)
    record = await student_service.section_create(session, user, owner, section, values, request)
    await session.commit()
    return await student_service.serialize(session, user, section, record)


@app.put('/api/students/{id}/sections/{section}/{record_id}')
async def update_section(id: str, section: str, record_id: str, data: SectionInput, request: Request, user=Depends(current), session=Depends(db)):
    from .student360.compatibility import section_values as compat_values, legacy_version
    owner = await student_access(session, id, user, True)
    if section not in SECTION_MODELS:
        raise HTTPException(404, 'Unknown section')
    record = await scoped(session, SECTION_MODELS[section], record_id, user)
    if record.student_id != owner.id:
        raise HTTPException(404, 'Record not found')
    await student_service.section_patch(session, user, owner, section, record, compat_values(section, data.data), legacy_version(request), request)
    await session.commit()
    return await student_service.serialize(session, user, section, record)


@app.post('/api/students/{id}/semesters')
async def semester(id: str, data: SemesterInput, request: Request, user=Depends(require('academics.write')), session=Depends(db)):
    await student_access(session, id, user, True)
    if data.earned_credits > data.total_credits:
        raise HTTPException(422, 'Earned credits cannot exceed total credits')
    record = await session.scalar(select(Semester).where(Semester.student_id == id, Semester.number == data.number))
    before = {k: str(getattr(record, k)) for k in ['sgpa', 'cgpa', 'earned_credits', 'total_credits']} if record else {}
    if not record:
        record = Semester(institution_id=user.institution_id, student_id=id, **data.model_dump())
        session.add(record)
    else:
        for key, value in data.model_dump().items():
            setattr(record, key, value)
        record.verification = 'pending'
    await session.flush()
    audit(session, request, user, 'academic.update', record)
    session.add(Audit(institution_id=user.institution_id, actor_id=user.id, action='academic.values', entity='student_semesters', entity_id=record.id,
        correlation_id=request.state.correlation_id, summary={'before': before, 'after': {k: str(getattr(record, k)) for k in ['sgpa', 'cgpa', 'earned_credits', 'total_credits']}}))
    await session.commit()
    return public(record)


@app.post('/api/students/{id}/backlogs')
async def backlog(id: str, data: dict, request: Request, user=Depends(require('academics.write')), session=Depends(db)):
    await student_access(session, id, user, True)
    if not data.get('subject') or not isinstance(data.get('semester'), int) or not 1 <= data['semester'] <= 20:
        raise HTTPException(422, 'Subject and semester (1–20) required')
    record = Backlog(institution_id=user.institution_id, student_id=id, subject=data['subject'], semester=data['semester'])
    session.add(record)
    await session.flush()
    audit(session, request, user, 'backlog.create', record)
    await session.commit()
    return public(record)


@app.post('/api/backlogs/{id}/clear')
async def clear_backlog(id: str, request: Request, user=Depends(require('academics.write')), session=Depends(db)):
    record = await scoped(session, Backlog, id, user)
    record.cleared_at = now()
    audit(session, request, user, 'backlog.clear', record)
    await session.commit()
    return public(record)


@app.post('/api/verify/{section}/{id}')
async def verify(section: str, id: str, request: Request, user=Depends(require('academics.write')), session=Depends(db)):
    if section == 'documents' and 'documents.read' not in await permissions(session, user):
        raise HTTPException(403, 'Certificate verification requires protected-document access')
    model = {**SECTION_MODELS, 'semesters': Semester, 'documents': Document}.get(section)
    if not model:
        raise HTTPException(404, 'Unknown section')
    record = await scoped(session, model, id, user)
    record.verification = 'verified'
    audit(session, request, user, 'verify', record)
    await session.commit()
    return public(record)


@app.get('/api/companies')
async def companies(q: str = '', status: str = '', user=Depends(require('companies.read')), session=Depends(db)):
    query = select(Company).where(Company.institution_id == user.institution_id)
    if q:
        query = query.where(Company.name.ilike(f'%{q}%'))
    if status:
        query = query.where(Company.status == status)
    rows = (await session.scalars(query.order_by(Company.name).limit(200))).all()
    return {'items': [public(x) for x in rows]}


async def company_save(session, data, user, request, record=None):
    normalized = re.sub(r'[^a-z0-9]', '', data.name.lower())
    website = data.website.lower().removeprefix('https://').removeprefix('http://').removeprefix('www.').rstrip('/')
    duplicate = await session.scalar(select(Company).where(Company.institution_id == user.institution_id,
        or_(Company.normalized_name == normalized, Company.website == website) if website else Company.normalized_name == normalized,
        Company.id != (record.id if record else '00000000-0000-0000-0000-000000000000')))
    if duplicate:
        raise HTTPException(409, 'A matching company name or website already exists')
    if not record:
        record = Company(institution_id=user.institution_id, normalized_name=normalized, **data.model_dump())
        session.add(record)
    else:
        for key, value in data.model_dump().items():
            setattr(record, key, value)
        record.normalized_name = normalized
    record.website = website
    await session.flush()
    audit(session, request, user, 'company.save', record)
    await session.commit()
    return public(record)


@app.post('/api/companies', status_code=201)
async def add_company(data: CompanyInput, request: Request, user=Depends(require('companies.write')), session=Depends(db)):
    return await company_save(session, data, user, request)


@app.put('/api/companies/{id}')
async def edit_company(id: str, data: CompanyInput, request: Request, user=Depends(require('companies.write')), session=Depends(db)):
    return await company_save(session, data, user, request, await scoped(session, Company, id, user))


@app.get('/api/companies/{id}')
async def company_detail(id: str, user=Depends(require('companies.read')), session=Depends(db)):
    result = public(await scoped(session, Company, id, user))
    for key, model in COMPANY_MODELS.items():
        result[key] = [public(x) for x in (await session.scalars(select(model).where(model.company_id == id))).all()]
    return result


@app.post('/api/companies/{id}/{section}')
async def company_section(id: str, section: str, data: SectionInput, request: Request, user=Depends(require('companies.write')), session=Depends(db)):
    await scoped(session, Company, id, user)
    model = COMPANY_MODELS.get(section)
    if not model:
        raise HTTPException(404, 'Unknown company section')
    record = model(institution_id=user.institution_id, company_id=id, data=data.data)
    session.add(record)
    await session.flush()
    audit(session, request, user, 'company.section.create', record)
    await session.commit()
    return public(record)


@app.put('/api/companies/{id}/{section}/{record_id}')
async def update_company_section(id: str, section: str, record_id: str, data: SectionInput, request: Request, user=Depends(require('companies.write')), session=Depends(db)):
    await scoped(session, Company, id, user)
    model = COMPANY_MODELS.get(section)
    if not model:
        raise HTTPException(404, 'Unknown section')
    record = await scoped(session, model, record_id, user)
    if record.company_id != id:
        raise HTTPException(404, 'Record not found')
    record.data = data.data
    audit(session, request, user, 'company.section.update', record)
    await session.commit()
    return public(record)


@app.get('/api/students/{id}/documents')
async def list_documents(id: str, user=Depends(require('documents.read')), session=Depends(db)):
    await scoped(session, Student, id, user)
    return [public(x, ('storage_key',)) for x in (await session.scalars(select(Document).where(Document.student_id == id, Document.institution_id == user.institution_id))).all()]


@app.get('/api/dashboard')
async def dashboard(user=Depends(current), session=Depends(db)):
    if 'students.read' not in await permissions(session, user):
        student = await session.scalar(select(Student).where(Student.user_id == user.id))
        if not student:
            return {'student': None}
        detail=await student_detail(student.id,user,session)
        detail['academic_summaries']=await student_service.academic_summary(session,user,student.id)
        from .student360.placement_models import Application, Interview, InterviewRound, Offer, JobRole, Drive
        from .operations.models import JobOpening
        from datetime import timezone, timedelta
        instant=now(); actions=[]
        interviews=(await session.execute(select(Interview,Company.name,InterviewRound.name).join(InterviewRound,InterviewRound.id==Interview.round_id).join(JobRole,JobRole.id==InterviewRound.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).where(Interview.institution_id==user.institution_id,Interview.student_id==student.id,Interview.status=='scheduled',Interview.ends_at>=instant).order_by(Interview.scheduled_at).limit(3))).all()
        for row,company,round_name in interviews:
            actions.append({'kind':'interview','title':f'{company} · {round_name}','at':row.scheduled_at,'route':'/interviews'})
        offers=(await session.execute(select(Offer,Company.name).join(Application,Application.id==Offer.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).where(Offer.institution_id==user.institution_id,Offer.student_id==student.id,Offer.released_by.is_not(None),Offer.status.in_(['released','viewed']),Offer.acceptance_deadline>instant).order_by(Offer.acceptance_deadline).limit(3))).all()
        for row,company in offers:
            actions.append({'kind':'offer','title':f'{company} · Offer decision due','at':row.acceptance_deadline,'route':'/offers'})
        if student.status=='active':
            applied=select(Application.job_role_id).where(Application.institution_id==user.institution_id,Application.student_id==student.id)
            openings=(await session.execute(select(JobRole,Drive,JobOpening,Company.name).join(Drive,Drive.id==JobRole.drive_id).join(JobOpening,JobOpening.id==JobRole.job_opening_id).join(Company,Company.id==Drive.company_id).where(Drive.institution_id==user.institution_id,Drive.status.in_(['published','applications_open']),Drive.application_start<=instant,Drive.application_end>instant,JobOpening.application_deadline>instant,JobRole.id.not_in(applied)).order_by(Drive.application_end))).all()
            for role,drive,opening,company in openings:
                deadline=min(drive.application_end,opening.application_deadline).replace(tzinfo=timezone.utc)
                if (drive.eligible_batch_ids and student.batch_id not in drive.eligible_batch_ids) or deadline>instant+timedelta(days=7):continue
                actions.append({'kind':'application','title':f'{company} · {role.title} · Check eligibility before applying','at':deadline,'route':'/opportunities'})
        actions.sort(key=lambda row: row['at'].replace(tzinfo=timezone.utc))
        detail['required_actions']=actions[:9]
        await session.commit()
        return {'student':detail}
    from .operations.models import Drive,Application,CalendarEvent
    async def count(model, *conditions):
        return await session.scalar(select(func.count()).select_from(model).where(model.institution_id == user.institution_id, *conditions))
    departments = (await session.execute(select(Department.name, func.count(Student.id)).outerjoin(Student, (Student.department_id == Department.id) & (Student.status == 'active'))
        .where(Department.institution_id == user.institution_id).group_by(Department.id))).all()
    recent = (await session.scalars(select(Student).where(Student.institution_id == user.institution_id).order_by(Student.updated_at.desc()).limit(5))).all()
    recent_companies = (await session.scalars(select(Company).where(Company.institution_id == user.institution_id).order_by(Company.created_at.desc()).limit(5))).all()
    return {'students': await count(Student, Student.status == 'active'), 'companies': await count(Company, Company.status != 'archived'),
            'active_companies': await count(Company, Company.status == 'active'), 'users': await count(User, User.active == True),
            'unverified_semesters': await count(Semester, Semester.verification == 'pending'),
            'departments': [{'name': name, 'count': number} for name, number in departments],
            'recent_students': [public(x) for x in recent], 'recent_companies': [public(x) for x in recent_companies],
            'drives':await count(Drive,Drive.status!='archived'),'applications':await count(Application),
            'upcoming_activities':[public(x)for x in(await session.scalars(select(CalendarEvent).where(CalendarEvent.institution_id==user.institution_id,CalendarEvent.starts_at>=now(),CalendarEvent.status!='cancelled').order_by(CalendarEvent.starts_at).limit(5))).all()]}


@app.get('/api/users')
async def users(user=Depends(require('users.write')), session=Depends(db)):
    result = []
    for record in (await session.scalars(select(User).where(User.institution_id == user.institution_id))).all():
        roles = (await session.scalars(select(Role.name).join(UserRole, UserRole.role_id == Role.id).where(UserRole.user_id == record.id))).all()
        result.append({**public(record, ('password_hash', 'failures', 'locked_until')), 'roles': list(roles)})
    return result


@app.patch('/api/users/{id}')
async def update_user(id: str, data: UserUpdate, request: Request, user=Depends(require('users.write')), session=Depends(db)):
    from sqlalchemy import delete
    id = student_service.valid_id(id)
    if id == user.id:
        raise HTTPException(422, 'You cannot change your own administrative access')
    record = await scoped(session, User, id, user)
    if 'platform.manage' in await permissions(session, record):
        raise HTTPException(403, 'Platform administrator accounts require platform operator management')
    role = await session.scalar(select(Role).where(Role.name == data.role))
    if not role or data.role not in {'officer', 'assistant', 'student'}:
        raise HTTPException(422, 'Unknown role')
    linked_student = await session.scalar(select(Student.id).where(Student.user_id == id, Student.institution_id == user.institution_id))
    if data.role == 'student' and not linked_student:
        raise HTTPException(422, 'Link a student profile before assigning the student role')
    record.active = data.active
    await session.execute(delete(UserRole).where(UserRole.user_id == id))
    session.add(UserRole(user_id=id, role_id=role.id))
    await session.execute(update(Refresh).where(Refresh.user_id == id).values(revoked=True))
    audit(session, request, user, 'user.access.update', record)
    await session.commit()
    return {'ok': True}


@app.post('/api/users', status_code=201)
async def add_user(data: UserInput, request: Request, user=Depends(require('users.write')), session=Depends(db)):
    role = await session.scalar(select(Role).where(Role.name == data.role))
    if not role or data.role not in {'officer', 'assistant', 'student'}:
        raise HTTPException(422, 'Invalid role')
    student = await scoped(session, Student, data.student_id, user) if data.student_id else None
    if data.role == 'student' and not student:
        raise HTTPException(422, 'A student account must be linked to a student record')
    if student and student.user_id:
        raise HTTPException(409, 'Student already has an account')
    record = User(institution_id=user.institution_id, name=data.name, email=data.email.lower(), password_hash=hasher.hash(password_policy(data.password)))
    session.add(record)
    await session.flush()
    session.add(UserRole(user_id=record.id, role_id=role.id))
    if student:
        student.user_id = record.id
    audit(session, request, user, 'user.create', record)
    await session.commit()
    return public(record, ('password_hash', 'failures', 'locked_until'))


@app.get('/api/audit')
async def audits(user=Depends(require('audit.read')), session=Depends(db)):
    return [public(x) for x in (await session.scalars(select(Audit).where(Audit.institution_id == user.institution_id).order_by(Audit.created_at.desc()).limit(100))).all()]


@app.get('/api/export/students')
async def export_students(request: Request, format: str = 'csv', ids: str = '', user=Depends(require('reports.read')), session=Depends(db)):
    if format not in {'csv', 'xlsx'}:
        raise HTTPException(422, 'Supported formats are csv and xlsx')
    query = select(Student).where(Student.institution_id == user.institution_id, Student.status == 'active')
    if ids:
        query = query.where(Student.id.in_(ids.split(',')[:1000]))
    rows = (await session.scalars(query)).all()
    output = io.StringIO()
    writer = csv.writer(output)
    writer.writerow(['full_name', 'roll_number', 'registration_number', 'status'])
    def safe(value):
        return "'" + value if value.startswith(('=', '+', '-', '@', '\t', '\r')) else value
    for row in rows:
        writer.writerow([safe(row.full_name), safe(row.roll_number), safe(row.registration_number), row.status])
    session.add(Audit(institution_id=user.institution_id, actor_id=user.id, action='export', entity='students', entity_id=str(uuid.uuid4()),
                      correlation_id=request.state.correlation_id, summary={'count': len(rows), 'fields': ['full_name', 'roll_number', 'registration_number', 'status']}))
    await session.commit()
    if format == 'xlsx':
        from openpyxl import Workbook
        workbook = Workbook()
        sheet = workbook.active
        sheet.title = 'Students'
        sheet.append(['full_name', 'roll_number', 'registration_number', 'status'])
        for row in rows:
            sheet.append([safe(row.full_name), safe(row.roll_number), safe(row.registration_number), row.status])
        sheet.freeze_panes = 'A2'
        sheet.auto_filter.ref = sheet.dimensions
        for column in 'ABCD':
            sheet.column_dimensions[column].width = 28
        buffer = io.BytesIO()
        workbook.save(buffer)
        return await storage_generated(StreamingResponse(iter([buffer.getvalue()]), media_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', headers={'Content-Disposition': 'attachment; filename=students.xlsx'}), user, 'exports')
    return await storage_generated(StreamingResponse(iter([output.getvalue().encode('utf-8-sig')]), media_type='text/csv', headers={'Content-Disposition': 'attachment; filename=students.csv'}), user, 'exports')


@app.get('/api/import/students/template')
async def student_import_template(format:Literal['csv','xlsx']='csv',user=Depends(require('students.write')),session=Depends(db)):
    if not await student_service.is_officer(session,user):raise HTTPException(403,'Student master imports require officer permission')
    from .import_templates import template_response,field_guide,STUDENT_COLUMNS
    return template_response('student-import-template',STUDENT_COLUMNS,format,sheet_name='Students',guide=field_guide(StudentInput,STUDENT_COLUMNS),notes=['Maximum 1000 rows and 2 MB. For complete linked profiles use the Student 360 workbook instead.'])


@app.post('/api/import/students')
async def import_students(request: Request, commit: bool = False, file: UploadFile = File(...), user=Depends(require('students.write')), session=Depends(db)):
    if not await student_service.is_officer(session, user):
        raise HTTPException(403, 'Student master imports require officer permission')
    content = await file.read(2_000_001)
    if len(content) > 2_000_000:
        raise HTTPException(413, 'Maximum import size is 2 MB')
    from .lifecycle.imports import read_rows
    rows=await read_rows(UploadFile(filename=file.filename,file=io.BytesIO(content)),max_rows=1000)
    if not 1 <= len(rows) <= 1000:
        raise HTTPException(422, 'Import must have between 1 and 1000 rows')
    errors, records, rolls, registrations = [], [], set(), set()
    for number, row in enumerate(rows, 2):
        try:
            data = StudentInput(**{k:v for k,v in row.items() if v not in (None,'')})
            await validate_references(session, data.model_dump(), user)
            duplicate = await session.scalar(select(Student.id).where(Student.institution_id == user.institution_id,
                or_(Student.roll_number == data.roll_number, Student.registration_number == data.registration_number)))
            if duplicate or data.roll_number in rolls or data.registration_number in registrations:
                raise ValueError('Duplicate roll or registration number')
            rolls.add(data.roll_number)
            registrations.add(data.registration_number)
            records.append(data)
        except Exception as error:
            errors.append({'row': number, 'error': 'Duplicate or invalid student fields' if not isinstance(error, ValueError) else str(error)[:300]})
    if errors or not commit:
        return {'valid': len(records), 'errors': errors, 'committed': False, 'preview': [x.model_dump() for x in records[:10]]}
    for data in records:
        await student_service.master_create(session, user, {'first_name': data.full_name, 'roll_number': data.roll_number,
            'university_registration_number': data.registration_number, 'department_id': data.department_id,
            'course_id': data.course_id, 'academic_batch_id': data.batch_id}, request)
    session.add(Audit(institution_id=user.institution_id, actor_id=user.id, action='import', entity='students', entity_id=str(uuid.uuid4()), correlation_id=request.state.correlation_id, summary={'count': len(records)}))
    await session.commit()
    return {'valid': len(records), 'errors': [], 'committed': True}


@app.get('/api/filter-presets')
async def filter_presets(user=Depends(require('students.read')), session=Depends(db)):
    return [public(x) for x in (await session.scalars(select(FilterPreset).where(FilterPreset.institution_id == user.institution_id, FilterPreset.user_id == user.id))).all()]


@app.post('/api/filter-presets')
async def save_preset(data: dict, user=Depends(require('students.read')), session=Depends(db)):
    if not data.get('name') or len(data['name']) > 100 or not isinstance(data.get('filters'), dict):
        raise HTTPException(422, 'Preset name and filters required')
    from .student360.academic_filters import internal_columns,compile_expression
    await compile_expression(session,user,data['filters'].get('academic_filters'),internal_columns(Student.id,user.institution_id))
    record = FilterPreset(institution_id=user.institution_id, user_id=user.id, name=data['name'], filters=data['filters'])
    session.add(record)
    await session.commit()
    return public(record)


@app.post('/api/students/{id}/documents')
async def upload_document(id: str, request: Request, file: UploadFile = File(...), user=Depends(current), session=Depends(db)):
    from .student360.documents import upload
    owner = await student_access(session, id, user, True)
    return await upload(session, user, owner, file, 'certification_evidence', request)


@app.get('/api/documents/{id}')
async def download_document(id: uuid.UUID, request: Request, user=Depends(require('documents.read')), session=Depends(db)):
    from .student360.documents import download
    return await download(id=id, request=request, version=None, actor=user, session=session)

from .operations.selection import router as selection_router
app.include_router(selection_router)

from .grids.router import router as grid_router
app.include_router(grid_router)

from .discovery.router import router as discovery_router
app.include_router(discovery_router)

from .recruiters.router import router as recruiter_router
app.include_router(recruiter_router)

from .matching.router import router as matching_router
app.include_router(matching_router)

from .outreach.router import router as outreach_router
app.include_router(outreach_router)
from .outreach.analytics import router as outreach_analytics_router
app.include_router(outreach_analytics_router)
from .ruhi import router as ruhi_router
app.include_router(ruhi_router)
from .pool.router import router as pool_router
app.include_router(pool_router)
from .operations.calendar_workspace import router as calendar_workspace_router
app.include_router(calendar_workspace_router)
from .operations.calendar_connections import router as calendar_connections_router
app.include_router(calendar_connections_router)



from .google_auth import router as google_auth_router
app.include_router(google_auth_router)
