from ..storage.service import generated as storage_generated
"""Scoped staff operations and a separate, capability-based candidate gateway."""
import csv
import hashlib
import io
import json
import secrets
from zipfile import BadZipFile
from openpyxl.utils.exceptions import InvalidFileException
from datetime import timedelta, timezone, date
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Query, Request, UploadFile, File
from fastapi.responses import StreamingResponse
from starlette.responses import Response
from sqlalchemy import and_, select, func, or_, cast, String, case
from sqlalchemy.exc import IntegrityError
from pydantic import ValidationError
from ..core import db, settings, Session
from ..models import Company, Student, User, Department, Batch, now
from ..operations.models import Drive
from ..operations.service import raw, jsonable
from ..security import require, current, permissions
from ..auth_limits import enforce
from .models import *
from .schemas import *
from .service import evaluate, validate_values, transition, safe_cell

router = APIRouter(prefix='/api/v1/pool', tags=['Pool recruitment and forms'])
reader = require('companies.read')
writer = require('companies.write')
publisher = require('admin.write')


def public(row):
    return jsonable(raw(row))


def scope(model, actor):
    # Super-admin management still follows the institution selected by the session.
    return model.institution_id == actor.institution_id


async def get(session, model, identity, institution, lock=False):
    query = select(model).where(model.id == str(identity), model.institution_id == institution)
    row = await session.scalar(query.with_for_update() if lock else query)
    if not row:
        raise HTTPException(404, 'Record not found')
    return row


async def commit(session):
    try:
        await session.commit()
    except IntegrityError:
        await session.rollback()
        raise HTTPException(409, 'A record with this identity already exists')


def audit(session, tenant, actor, event, detail, application=None):
    session.add(RecruitmentAudit(institution_id=tenant, actor_id=actor.id if actor else None,
                                 application_id=application, event=event, detail=detail))


def version(row, expected):
    if expected != row.record_version:
        raise HTTPException(409, 'This record changed. Reload before saving.')


@router.get('/catalog')
async def catalog(actor=Depends(reader), session=Depends(db)):
    companies = (await session.scalars(select(Company).where(scope(Company, actor)).order_by(Company.name).limit(2000))).all()
    colleges = (await session.scalars(select(College).where(scope(College, actor)).order_by(College.name).limit(2000))).all()
    return {'companies': [public(x) for x in companies], 'colleges': [public(x) for x in colleges],
            'form_versions': [public(x) for x in (await session.scalars(select(FormVersion).where(scope(FormVersion, actor)).order_by(FormVersion.created_at.desc()).limit(500))).all()],
            'field_types': FIELD_TYPES, 'templates': template_catalog(),
            'auth_providers': [{'id': x, 'enabled': False} for x in ['google', 'microsoft', 'college_sso']],
            'assessment_contract': AssessmentContract.model_json_schema()}


@router.get('/qr')
async def registration_qr(path: str = Query(max_length=300), actor=Depends(reader)):
    import re
    if not re.fullmatch(r'/public/(?:pool|forms)/[A-Za-z0-9_-]{32,80}(?:\?campaign=[A-Za-z0-9_-]{32,80})?', path):
        raise HTTPException(422, 'Use a published registration path')
    import qrcode
    origin = settings().cors_origins[0].rstrip('/')
    output = io.BytesIO()
    qrcode.make(origin + path).save(output, format='PNG')
    return Response(output.getvalue(), media_type='image/png', headers={'Cache-Control': 'no-store'})


@router.post('/colleges', status_code=201)
async def college_create(data: CollegeInput, actor=Depends(writer), session=Depends(db)):
    row = College(institution_id=actor.institution_id, **data.model_dump())
    session.add(row)
    await commit(session)
    return public(row)


@router.get('/drives')
async def drives(q: str = Query('', max_length=200), status: str = '', company_id: UUID | None = None,
                 college_id: UUID | None = None, department: str = '', batch: str = '', type: str = '',
                 academic_year: str = '', date_from: date | None = None, date_to: date | None = None,
                 page: int = Query(1, ge=1), size: int = Query(20, ge=1, le=100), actor=Depends(reader), session=Depends(db)):
    query = select(PoolDrive, Drive).join(Drive, Drive.id == PoolDrive.drive_id).where(scope(PoolDrive, actor), scope(Drive, actor))
    if q:
        company_matches = select(Company.id).where(scope(Company, actor), Company.name.ilike('%' + q + '%'))
        query = query.where(or_(Drive.title.ilike('%' + q + '%'), PoolDrive.code.ilike('%' + q + '%'), PoolDrive.job_title.ilike('%' + q + '%'), Drive.venue.ilike('%' + q + '%'), Drive.company_id.in_(company_matches)))
    if status:
        query = query.where(Drive.status == status)
    if company_id:
        query = query.where(Drive.company_id == str(company_id))
    if college_id:
        query = query.where(PoolDrive.id.in_(select(Participation.drive_id).where(scope(Participation, actor), Participation.college_id == str(college_id))))
    if department:
        query = query.where(cast(PoolDrive.eligibility['branches'], String).ilike('%' + department + '%'))
    if batch:
        query = query.where(cast(PoolDrive.eligibility['graduation_years'], String).ilike('%' + batch + '%'))
    if type in {'multi', 'single'}:
        participants = select(func.count()).select_from(Participation).where(Participation.drive_id == PoolDrive.id, scope(Participation, actor)).scalar_subquery()
        query = query.where(or_(PoolDrive.open_colleges == True, participants > 1) if type == 'multi' else (PoolDrive.open_colleges == False) & (participants <= 1))
    if academic_year:
        query = query.where(Drive.academic_year == academic_year)
    if date_from:
        query = query.where(func.date(Drive.scheduled_at) >= date_from)
    if date_to:
        query = query.where(func.date(Drive.scheduled_at) <= date_to)
    if date_from and date_to and date_from > date_to:
        raise HTTPException(422, 'Start date must precede end date')
    total = await session.scalar(select(func.count()).select_from(query.subquery()))
    rows = (await session.execute(query.order_by(Drive.scheduled_at, PoolDrive.id).offset((page - 1) * size).limit(size))).all()
    ids = [p.id for p, d in rows]
    counts = (await session.execute(select(PoolApplication.drive_id, PoolApplication.stage, func.count()).where(scope(PoolApplication, actor), PoolApplication.drive_id.in_(ids)).group_by(PoolApplication.drive_id, PoolApplication.stage))).all()
    applications, placed = {}, {}
    for drive_id, stage, count in counts:
        applications[drive_id] = applications.get(drive_id, 0) + count
        if stage in {'offered', 'joined'}:
            placed[drive_id] = placed.get(drive_id, 0) + count
    from ..student360.placement_models import JobRole
    packages = dict((await session.execute(select(JobRole.drive_id, func.max(JobRole.annual_ctc)).where(scope(JobRole, actor), JobRole.drive_id.in_([d.id for p, d in rows])).group_by(JobRole.drive_id))).all())
    all_eligibility = (await session.scalars(select(PoolDrive.eligibility).where(scope(PoolDrive, actor)))).all()
    partner_count = await session.scalar(select(func.count(func.distinct(Drive.company_id))).join(PoolDrive, PoolDrive.drive_id == Drive.id).where(scope(PoolDrive, actor), scope(Drive, actor)))
    return {'items': [{**public(p), 'title': d.title, 'status': d.status, 'scheduled_at': d.scheduled_at, 'application_start': d.application_start, 'application_end': d.application_end, 'venue': d.venue, 'company_id': d.company_id, 'record_version': d.record_version, 'applications': applications.get(p.id, 0), 'placed': placed.get(p.id, 0), 'annual_ctc': packages.get(d.id)} for p, d in rows], 'total': total, 'page': page,
            'partner_companies': partner_count, 'departments': sorted({str(branch) for rules in all_eligibility for branch in (rules or {}).get('branches', [])}),
            'batches': sorted({str(year) for rules in all_eligibility for year in (rules or {}).get('graduation_years', [])})}


async def save_drive(data, actor, session, row=None):
    await get(session, Company, data.company_id, actor.institution_id)
    if data.form_version_id:
        await get(session, FormVersion, data.form_version_id, actor.institution_id)
    if row:
        drive = await get(session, Drive, row.drive_id, actor.institution_id, True)
        version(drive, data.expected_version)
        if drive.status != 'draft':
            unchanged = (row.eligibility == data.eligibility.model_dump() and row.stages == data.stages
                         and row.form_version_id == (str(data.form_version_id) if data.form_version_id else None)
                         and row.open_colleges == data.open_colleges and drive.company_id == str(data.company_id))
            if not unchanged:
                raise HTTPException(409, 'Published eligibility, company, stages and form version are immutable; create a new drive')
    else:
        drive = Drive(institution_id=actor.institution_id, status='draft', record_version=0, created_by=actor.id)
        session.add(drive)
    for key in ['title', 'scheduled_at', 'application_start', 'application_end', 'venue']:
        setattr(drive, key, getattr(data, key))
    drive.company_id = str(data.company_id)
    drive.record_version += 1
    drive.updated_by = actor.id
    await session.flush()
    if not row:
        row = PoolDrive(institution_id=actor.institution_id, drive_id=drive.id, registration_token=secrets.token_urlsafe(32))
        session.add(row)
    for key in ['code', 'job_title', 'description', 'open_colleges', 'stages']:
        setattr(row, key, getattr(data, key))
    row.eligibility = data.eligibility.model_dump()
    row.form_version_id = str(data.form_version_id) if data.form_version_id else None
    audit(session, actor.institution_id, actor, 'drive.saved', {'drive_id': drive.id})
    await commit(session)
    return {**public(row), 'record_version': drive.record_version}


@router.post('/drives', status_code=201)
async def drive_create(data: DriveInput, actor=Depends(writer), session=Depends(db)):
    return await save_drive(data, actor, session)


@router.put('/drives/{identity}')
async def drive_update(identity: UUID, data: DriveInput, actor=Depends(writer), session=Depends(db)):
    return await save_drive(data, actor, session, await get(session, PoolDrive, identity, actor.institution_id, True))


@router.post('/drives/{identity}/publish')
async def drive_publish(identity: UUID, actor=Depends(publisher), session=Depends(db)):
    row = await get(session, PoolDrive, identity, actor.institution_id, True)
    drive = await get(session, Drive, row.drive_id, actor.institution_id, True)
    if drive.status != 'draft' or drive.application_end.replace(tzinfo=timezone.utc) <= now():
        raise HTTPException(409, 'Only a current draft can be published')
    if not row.open_colleges:
        count = await session.scalar(select(func.count()).select_from(Participation).where(Participation.drive_id == row.id, Participation.institution_id == actor.institution_id, Participation.status == 'approved'))
        if not count:
            raise HTTPException(422, 'Approve a participating college or enable open registration')
    drive.status = 'published'
    drive.published_by = actor.id
    drive.published_at = now()
    drive.record_version += 1
    audit(session, actor.institution_id, actor, 'drive.published', {'drive_id': row.id})
    await commit(session)
    return {'status': drive.status, 'public_path': '/public/pool/' + row.registration_token}


@router.put('/drives/{identity}/colleges')
async def participate(identity: UUID, data: ParticipationInput, actor=Depends(publisher), session=Depends(db)):
    row = await get(session, PoolDrive, identity, actor.institution_id, True)
    await get(session, College, data.college_id, actor.institution_id)
    member = await session.scalar(select(Participation).where(Participation.drive_id == row.id, Participation.college_id == str(data.college_id), scope(Participation, actor)))
    if not member:
        member = Participation(institution_id=actor.institution_id, drive_id=row.id, college_id=str(data.college_id))
        session.add(member)
    member.status, member.coordinator, member.capacity = data.status, data.coordinator, data.capacity
    audit(session, actor.institution_id, actor, 'college.participation', data.model_dump(mode='json'))
    await commit(session)
    return public(member)


@router.get('/external-candidates')
async def external_candidates(q: str = Query('', max_length=200), college_id: UUID | None = None, degree: str = '', branch: str = '', graduation_year: int | None = None, verified: bool | None = None, review_status: str = '', applied: bool | None = None, placed: bool | None = None, filters: DirectoryFilters = Depends(), page: int = Query(1, ge=1), size: int = Query(25, ge=1, le=100), actor=Depends(require('students.read')), session=Depends(db)):
    validate_directory_dates(filters)
    query = select(ExternalCandidate).where(scope(ExternalCandidate, actor))
    if q:
        query = query.join(College, College.id == ExternalCandidate.college_id).where(scope(College, actor), or_(ExternalCandidate.full_name.ilike('%' + q + '%'), ExternalCandidate.email.ilike('%' + q + '%'), ExternalCandidate.mobile.ilike('%' + q + '%'), College.name.ilike('%' + q + '%')))
    if college_id:
        query = query.where(ExternalCandidate.college_id == str(college_id))
    for key, value in [('degree', degree), ('branch', branch)]:
        if value:
            query = query.where(ExternalCandidate.profile[key].as_string() == value)
    if graduation_year:
        query = query.where(ExternalCandidate.profile['graduation_year'].as_integer() == graduation_year)
    if verified is not None:
        query = query.where(ExternalCandidate.verified_at.is_not(None) if verified else ExternalCandidate.verified_at.is_(None))
    if review_status:
        query = query.where(ExternalCandidate.review_status == review_status)
    for key in ['city', 'state', 'roll_number']:
        if getattr(filters, key):
            query = query.where(ExternalCandidate.profile[key].as_string() == getattr(filters, key))
    for key, column in [('email', ExternalCandidate.email), ('mobile', ExternalCandidate.mobile), ('name', ExternalCandidate.full_name), ('reference', ExternalCandidate.id)]:
        if getattr(filters, key):
            value = getattr(filters, key)
            query = query.where(column == (str(value) if key == 'reference' else value))
    for parameter, key, minimum in [('min_tenth', 'tenth', True), ('min_twelfth', 'twelfth', True), ('min_cgpa', 'cgpa', True), ('max_active_backlogs', 'active_backlogs', False), ('max_historical_backlogs', 'historical_backlogs', False)]:
        value = getattr(filters, parameter)
        if value is not None:
            expression = ExternalCandidate.profile[key].as_float()
            query = query.where(expression >= value if minimum else expression <= value)
    if filters.registered_after:
        query = query.where(ExternalCandidate.created_at >= filters.registered_after)
    if filters.registered_before:
        query = query.where(ExternalCandidate.created_at <= filters.registered_before)
    if filters.drive_id or filters.stage or filters.eligibility:
        conditions = [PoolApplication.external_id == ExternalCandidate.id, PoolApplication.institution_id == actor.institution_id]
        if filters.drive_id:
            conditions.append(PoolApplication.drive_id == str(filters.drive_id))
        if filters.stage:
            conditions.append(PoolApplication.stage == filters.stage)
        if filters.eligibility:
            conditions.append(PoolApplication.eligibility['outcome'].as_string() == filters.eligibility)
        query = query.where(select(PoolApplication.id).where(*conditions).exists())
    if applied is not None:
        exists = select(PoolApplication.id).where(scope(PoolApplication, actor), PoolApplication.external_id == ExternalCandidate.id).exists()
        query = query.where(exists if applied else ~exists)
    if placed is not None:
        exists = select(PoolApplication.id).where(scope(PoolApplication,actor),PoolApplication.external_id==ExternalCandidate.id,PoolApplication.stage.in_(['offered','joined'])).exists()
        query=query.where(exists if placed else ~exists)
    from ..student360.academic_filters import external_columns, compile_expression
    condition=await compile_expression(session,actor,filters.academic_filters,external_columns(ExternalCandidate))
    if condition is not None:query=query.where(condition)
    total = await session.scalar(select(func.count()).select_from(query.subquery()))
    rows = (await session.scalars(query.order_by(ExternalCandidate.created_at.desc(), ExternalCandidate.id).offset((page - 1) * size).limit(size))).all()
    all_rows = (await session.scalars(select(ExternalCandidate).where(scope(ExternalCandidate, actor)))).all()
    colleges = {r.id:r.name for r in (await session.scalars(select(College).where(scope(College,actor)))).all()}
    stats = (await session.execute(select(PoolApplication.external_id,func.count(PoolApplication.id),func.max(case((PoolApplication.eligibility['outcome'].as_string()=='eligible',1),else_=0)),func.max(case((PoolApplication.eligibility['outcome'].as_string()=='ineligible',1),else_=0)),func.max(case((PoolApplication.stage.in_(['offered','joined']),1),else_=0))).where(scope(PoolApplication,actor),PoolApplication.external_id.is_not(None)).group_by(PoolApplication.external_id))).all()
    stats = {r[0]:r[1:] for r in stats}
    def enriched(row):
        count,eligible,ineligible,placed = stats.get(row.id,(0,0,0,0))
        return {**public(row),'source':'external','college_name':colleges.get(row.college_id,''),'applications_count':count,'eligibility_status':'eligible' if eligible else 'ineligible' if ineligible else 'pending','placed':bool(placed)}
    courses = {}
    for row in all_rows:
        degree=row.profile.get('degree') or 'Not specified'
        courses[degree]=courses.get(degree,0)+1
    return {'items':[enriched(x) for x in rows],'total':total,'page':page,
        'summary':{'total':len(all_rows),'eligible':sum(bool(stats.get(r.id,(0,0,0,0))[1]) for r in all_rows),'ineligible':sum(bool(stats.get(r.id,(0,0,0,0))[2]) and not bool(stats.get(r.id,(0,0,0,0))[1]) for r in all_rows),'applied':sum(bool(stats.get(r.id,(0,0,0,0))[0]) for r in all_rows),'placed':sum(bool(stats.get(r.id,(0,0,0,0))[3]) for r in all_rows)},
        'courses':courses,'years':sorted({r.profile['graduation_year'] for r in all_rows if r.profile.get('graduation_year')})}


@router.post('/external-candidates',status_code=201)
async def create_staff_candidate(data: StaffCandidate,actor=Depends(require('students.write')),session=Depends(db)):
    await get(session,College,data.college_id,actor.institution_id)
    if await session.scalar(select(ExternalCandidate.id).where(scope(ExternalCandidate,actor),ExternalCandidate.email==data.email.lower()).limit(1)):raise HTTPException(409,'This email already exists in the external registry')
    row=ExternalCandidate(institution_id=actor.institution_id,full_name=data.full_name,email=data.email.lower(),mobile=data.mobile,college_id=str(data.college_id),profile=data.profile.model_dump())
    session.add(row)
    await session.flush()
    audit(session,actor.institution_id,actor,'candidate.created',{'candidate_id':row.id,'source':'staff'})
    await commit(session)
    return public(row)


@router.post('/external-candidates/import',status_code=201)
async def import_staff_candidates(data: StaffCandidateBatch,actor=Depends(require('students.write')),session=Depends(db)):
    emails=[r.email.lower() for r in data.items]
    if len(emails)!=len(set(emails)):raise HTTPException(422,'Duplicate email addresses in the import')
    if await session.scalar(select(ExternalCandidate.id).where(scope(ExternalCandidate,actor),ExternalCandidate.email.in_(emails)).limit(1)):raise HTTPException(409,'An email address already exists in the external registry')
    for college_id in {r.college_id for r in data.items}:await get(session,College,college_id,actor.institution_id)
    for entry in data.items:session.add(ExternalCandidate(institution_id=actor.institution_id,full_name=entry.full_name,email=entry.email.lower(),mobile=entry.mobile,college_id=str(entry.college_id),profile=entry.profile.model_dump()))
    audit(session,actor.institution_id,actor,'candidate.imported',{'count':len(data.items)})
    await commit(session)
    return {'created':len(data.items)}



@router.get('/external-template')
async def external_template(actor=Depends(require('students.write'))):
    from openpyxl import Workbook
    workbook=Workbook();sheet=workbook.active;sheet.title='External Students'
    sheet.append(['full_name','email','mobile','college_code','degree','branch','graduation_year','cgpa'])
    output=io.BytesIO();workbook.save(output)
    return Response(output.getvalue(),media_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',headers={'Content-Disposition':'attachment; filename="external-students-template.xlsx"'})


@router.post('/external-import',status_code=201)
async def external_import(file:UploadFile=File(...),actor=Depends(require('students.write')),session=Depends(db)):
    content=await file.read(2000001)
    if len(content)>2000000:raise HTTPException(413,'Choose a file no larger than 2 MB')
    try:
        if (file.filename or '').lower().endswith('.xlsx'):
            from openpyxl import load_workbook
            book=load_workbook(io.BytesIO(content),read_only=True,data_only=True)
            values=book.active.iter_rows(values_only=True);headers=[str(x or '').strip() for x in next(values)]
            rows=[]
            for values_row in values:
                if any(v is not None for v in values_row):rows.append(dict(zip(headers,values_row)))
                if len(rows)>500:raise HTTPException(422,'Import at most 500 rows')
            book.close()
        elif (file.filename or '').lower().endswith('.csv'):
            rows=list(csv.DictReader(io.StringIO(content.decode('utf-8-sig'))))
        else:raise HTTPException(422,'Choose an Excel (.xlsx) or CSV file')
        colleges={c.code:c.id for c in (await session.scalars(select(College).where(scope(College,actor)))).all()}
        parsed=[]
        for index,row in enumerate(rows,2):
            if str(row.get('college_code','')).strip() not in colleges:raise HTTPException(422,f'Row {index}: choose an existing college code')
            profile={k:row[k] for k in ['degree','branch','graduation_year','cgpa'] if row.get(k) not in [None,'']}
            parsed.append(StaffCandidate(full_name=row.get('full_name') or '',email=row.get('email') or '',mobile=str(row.get('mobile') or ''),college_id=colleges[str(row['college_code']).strip()],profile=profile))
        batch=StaffCandidateBatch(items=parsed)
    except HTTPException:raise
    except (ValueError,KeyError,StopIteration,TypeError,BadZipFile,InvalidFileException):raise HTTPException(422,'Check the template headers, email addresses and academic values')
    return await import_staff_candidates(batch,actor,session)


@router.get('/external-candidates/{identity}')
async def external_detail(identity: UUID, actor=Depends(require('students.read')), session=Depends(db)):
    row = await get(session, ExternalCandidate, identity, actor.institution_id)
    college = await get(session, College, row.college_id, actor.institution_id)
    applications = (await session.scalars(select(PoolApplication).where(scope(PoolApplication, actor), PoolApplication.external_id == row.id))).all()
    return {**public(row), 'college': public(college), 'source': 'external', 'applications': [public(a) for a in applications]}


@router.get('/applications')
async def applications(drive_id: UUID | None = None, stage: str = '', source: Literal['internal', 'external'] | None = None,
                       q:str=Query('',max_length=200),academic_filters:str|None=Query(None,max_length=16000),eligibility:Literal['','eligible','ineligible']='',company_id:UUID|None=None,college_id:UUID|None=None,department_id:UUID|None=None,batch_id:UUID|None=None,
                       date_from:date|None=None,date_to:date|None=None,format:Literal['','csv','xlsx']='',page: int = Query(1, ge=1), size: int = Query(25, ge=1, le=100), actor=Depends(require('students.read')), session=Depends(db)):
    query=select(PoolApplication,ExternalCandidate,Student,College,PoolDrive,Drive,Company).select_from(PoolApplication).join(PoolDrive,(PoolDrive.id==PoolApplication.drive_id)&scope(PoolDrive,actor)).join(Drive,(Drive.id==PoolDrive.drive_id)&scope(Drive,actor)).join(Company,(Company.id==Drive.company_id)&scope(Company,actor)).outerjoin(ExternalCandidate,(ExternalCandidate.id==PoolApplication.external_id)&scope(ExternalCandidate,actor)).outerjoin(Student,(Student.id==PoolApplication.student_id)&scope(Student,actor)).outerjoin(College,(College.id==ExternalCandidate.college_id)&scope(College,actor)).where(scope(PoolApplication,actor))
    if eligibility:query=query.where(PoolApplication.eligibility['outcome'].as_string()==eligibility)
    if drive_id:query=query.where(PoolApplication.drive_id==str(drive_id))
    if stage:query=query.where(PoolApplication.stage==stage)
    if source:query=query.where(PoolApplication.external_id.is_not(None) if source=='external' else PoolApplication.student_id.is_not(None))
    if company_id:query=query.where(Company.id==str(company_id))
    if college_id:query=query.where(College.id==str(college_id))
    if department_id:query=query.where(Student.department_id==str(department_id))
    if batch_id:query=query.where(Student.batch_id==str(batch_id))
    if date_from and date_to and date_from>date_to:raise HTTPException(422,'Start date must precede end date')
    if date_from:query=query.where(func.date(PoolApplication.created_at)>=date_from)
    if date_to:query=query.where(func.date(PoolApplication.created_at)<=date_to)
    if q.strip():
        value='%'+q.strip().replace('\\','\\\\').replace('%','\\%').replace('_','\\_')+'%'
        query=query.where(or_(ExternalCandidate.full_name.ilike(value,escape='\\'),ExternalCandidate.email.ilike(value,escape='\\'),ExternalCandidate.mobile.ilike(value,escape='\\'),Student.full_name.ilike(value,escape='\\'),Student.roll_number.ilike(value,escape='\\')))
    from ..student360.academic_filters import external_columns, internal_columns, compile_expression
    if academic_filters:
        internal=await compile_expression(session,actor,academic_filters,internal_columns(Student.id,actor.institution_id))
        external=await compile_expression(session,actor,academic_filters,external_columns(ExternalCandidate))
        if internal is not None and external is not None:
            query=query.where(or_(and_(PoolApplication.student_id.is_not(None),internal),and_(PoolApplication.external_id.is_not(None),external)))
    scoped=query.with_only_columns(PoolApplication.id).order_by(None).subquery()
    total=await session.scalar(select(func.count()).select_from(scoped))
    if format:
        if 'reports.read' not in await permissions(session,actor):raise HTTPException(403,'Report export permission required')
        if total>10000:raise HTTPException(422,'Narrow the export to at most 10000 applications')
    rows=(await session.execute(query.order_by(PoolApplication.created_at.desc(),PoolApplication.id).offset(0 if format else (page-1)*size).limit(10000 if format else size))).all()
    from ..student360.contact_summary import summaries
    contact_details=await summaries(session,actor,[student.id for _,_,student,_,_,_,_ in rows if student])
    items=[]
    for row,candidate,student,college,pool,drive,company in rows:
        items.append({**public(row),'full_name':candidate.full_name if candidate else student.full_name,'email':candidate.email if candidate else contact_details.get(student.id,{}).get('email'), 'phone':candidate.mobile if candidate else contact_details.get(student.id,{}).get('phone'), 'roll_number':student.roll_number if student else candidate.profile.get('roll_number',''), 'source':'external' if candidate else 'internal','college_name':college.name if college else 'Host institution','college_id':college.id if college else None,'drive_title':drive.title,'drive_code':pool.code,'company_name':company.name,'company_id':company.id,'profile':candidate.profile if candidate else {},'stages':pool.stages})
    if format:
        headers=['full_name','email','phone','roll_number','college_name','drive_title','company_name','source','stage','created_at']
        values=[[safe_cell(item.get(k,'')) for k in headers] for item in items]
        if format=='csv':
            output=io.StringIO();writer=csv.writer(output);writer.writerow(headers);writer.writerows(values)
            return await storage_generated(Response(output.getvalue(),media_type='text/csv',headers={'Content-Disposition':'attachment; filename="drive-applications.csv"'}), actor, 'pool')
        from openpyxl import Workbook
        book=Workbook();sheet=book.active;sheet.title='Drive Applications';sheet.append(headers)
        for row in values:sheet.append(row)
        output=io.BytesIO();book.save(output)
        return await storage_generated(Response(output.getvalue(),media_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',headers={'Content-Disposition':'attachment; filename="drive-applications.xlsx"'}), actor, 'pool')
    stages=dict((await session.execute(select(PoolApplication.stage,func.count()).where(PoolApplication.id.in_(select(scoped.c.id))).group_by(PoolApplication.stage))).all())
    sources=dict((await session.execute(select(PoolApplication.external_id.is_not(None),func.count()).where(PoolApplication.id.in_(select(scoped.c.id))).group_by(PoolApplication.external_id.is_not(None)))).all())
    trend=(await session.execute(select(func.date(PoolApplication.created_at),func.count()).where(PoolApplication.id.in_(select(scoped.c.id))).group_by(func.date(PoolApplication.created_at)).order_by(func.date(PoolApplication.created_at)).limit(366))).all()
    colleges_count=await session.scalar(select(func.count(func.distinct(ExternalCandidate.college_id))).select_from(PoolApplication).join(ExternalCandidate,ExternalCandidate.id==PoolApplication.external_id).where(PoolApplication.id.in_(select(scoped.c.id)),scope(ExternalCandidate,actor)))
    drives=(await session.execute(select(PoolDrive.id,Drive.title,PoolDrive.code).join(Drive,(Drive.id==PoolDrive.drive_id)&scope(Drive,actor)).where(scope(PoolDrive,actor)).order_by(Drive.title).limit(2000))).all()
    departments=(await session.scalars(select(Department).where(scope(Department,actor)).order_by(Department.name))).all()
    batches=(await session.scalars(select(Batch).where(scope(Batch,actor)).order_by(Batch.name))).all()
    return {'items':items,'total':total,'page':page,'summary':{'total':total,'pending':stages.get('verification_pending',0)+stages.get('registered',0),'shortlisted':stages.get('shortlisted',0),'rejected':stages.get('rejected',0)+stages.get('ineligible',0),'interview':stages.get('interview',0),'selected':sum(stages.get(k,0) for k in ['selected','offered','joined']),'colleges':colleges_count},'application_stages':stages,'sources':{'external':sources.get(True,0),'internal':sources.get(False,0)},'trend':[{'date':str(day),'count':count} for day,count in trend],'options':{'drives':[{'id':id,'title':title,'code':code} for id,title,code in drives],'departments':[{'id':r.id,'name':r.name} for r in departments],'batches':[{'id':r.id,'name':r.name} for r in batches]}}


async def add_staff_application(data,actor,session):
    if 'students.read' not in await permissions(session,actor):raise HTTPException(403,'Student registry access required')
    pool=await get(session,PoolDrive,data.drive_id,actor.institution_id)
    drive=await get(session,Drive,pool.drive_id,actor.institution_id)
    if drive.status in {'cancelled','completed','archived'}:raise HTTPException(409,'This drive no longer accepts applications')
    if data.external_id:
        person=await get(session,ExternalCandidate,data.external_id,actor.institution_id)
        if not person.verified_at:raise HTTPException(409,'Verify the external candidate email before adding an application')
        facts=person.profile
    else:
        person=await get(session,Student,data.student_id,actor.institution_id)
        from ..operations.eligibility import bulk_facts
        from ..models import Course
        raw_facts=(await bulk_facts(session,actor.institution_id,[person.id]))[person.id]
        course=await session.get(Course,person.course_id) if person.course_id else None
        facts={'degree':course.name if course else '', 'branch':raw_facts.get('department'),'graduation_year':raw_facts.get('graduation_year'),'skills':raw_facts.get('skills') or [],'certifications':raw_facts.get('certifications') or []}
        for target,key in [('tenth','class10_percentage'),('twelfth','class12_percentage'),('cgpa','degree_cgpa'),('active_backlogs','active_backlogs'),('historical_backlogs','historical_backlogs')]:facts[target]=float(raw_facts[key]) if raw_facts.get(key) is not None else None
    if data.external_id and not pool.open_colleges:
        approved=await session.scalar(select(Participation.id).where(scope(Participation,actor),Participation.drive_id==pool.id,Participation.college_id==person.college_id,Participation.status=='approved'))
        if not approved:raise HTTPException(409,'Approve this college for the drive first')
    duplicate=await session.scalar(select(PoolApplication.id).where(scope(PoolApplication,actor),PoolApplication.drive_id==pool.id,PoolApplication.external_id==str(data.external_id) if data.external_id else PoolApplication.student_id==str(data.student_id)))
    if duplicate:raise HTTPException(409,'This candidate already applied to this drive')
    row=PoolApplication(institution_id=actor.institution_id,drive_id=pool.id,external_id=str(data.external_id) if data.external_id else None,student_id=str(data.student_id) if data.student_id else None,stage='verification_pending',eligibility=evaluate(pool.eligibility,facts))
    session.add(row);await session.flush()
    audit(session,actor.institution_id,actor,'application.staff_created',{'source':'external' if data.external_id else 'internal','drive_id':pool.id},row.id)
    return row


@router.post('/applications',status_code=201)
async def staff_application(data:StaffApplication,actor=Depends(writer),session=Depends(db)):
    try:
        row=await add_staff_application(data,actor,session);await commit(session);return public(row)
    except IntegrityError:
        await session.rollback();raise HTTPException(409,'This candidate already applied to this drive')


@router.get('/application-template')
async def application_template(actor=Depends(writer)):
    from openpyxl import Workbook
    book=Workbook();sheet=book.active;sheet.title='Drive Applications';sheet.append(['drive_code','source','candidate_reference'])
    notes=book.create_sheet('Instructions');notes.append(['source: external or internal']);notes.append(['candidate_reference: verified external email or internal roll number']);notes.append(['drive_code: the pool drive code; maximum 500 rows'])
    output=io.BytesIO();book.save(output)
    return Response(output.getvalue(),media_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',headers={'Content-Disposition':'attachment; filename="drive-applications-template.xlsx"'})


@router.post('/application-import',status_code=201)
async def application_import(file:UploadFile=File(...),actor=Depends(writer),session=Depends(db)):
    if 'students.read' not in await permissions(session,actor):raise HTTPException(403,'Student registry access required')
    content=await file.read(2000001)
    if len(content)>2000000:raise HTTPException(413,'Choose a file no larger than 2 MB')
    try:
        if (file.filename or '').lower().endswith('.xlsx'):
            from openpyxl import load_workbook
            book=load_workbook(io.BytesIO(content),read_only=True,data_only=True);values=book.active.iter_rows(values_only=True)
            headers=[str(x or '').strip() for x in next(values)];rows=[]
            for values_row in values:
                if any(v is not None for v in values_row):rows.append(dict(zip(headers,values_row)))
                if len(rows)>500:raise HTTPException(422,'Import at most 500 applications')
            book.close()
        elif (file.filename or '').lower().endswith('.csv'):rows=list(csv.DictReader(io.StringIO(content.decode('utf-8-sig'))))
        else:raise HTTPException(422,'Choose an Excel (.xlsx) or CSV file')
        if not 1<=len(rows)<=500:raise HTTPException(422,'Import between 1 and 500 applications')
    except HTTPException:raise
    except (ValueError,KeyError,StopIteration,TypeError,BadZipFile,InvalidFileException):raise HTTPException(422,'Use the application import template')
    seen=set()
    try:
        for index,entry in enumerate(rows,2):
            pool=await session.scalar(select(PoolDrive).where(scope(PoolDrive,actor),PoolDrive.code==str(entry.get('drive_code','')).strip()))
            source=str(entry.get('source','')).strip().lower();reference=str(entry.get('candidate_reference','')).strip()
            if not pool or source not in {'external','internal'}:raise HTTPException(422,f'Row {index}: check drive code and source')
            model=ExternalCandidate if source=='external' else Student
            condition=ExternalCandidate.email==reference.lower() if source=='external' else Student.roll_number==reference
            person=await session.scalar(select(model).where(scope(model,actor),condition))
            if not person:raise HTTPException(422,f'Row {index}: candidate was not found')
            identity=(pool.id,source,person.id)
            if identity in seen:raise HTTPException(422,f'Row {index}: duplicate application in file')
            seen.add(identity)
            await add_staff_application(StaffApplication(drive_id=pool.id,external_id=person.id if source=='external' else None,student_id=person.id if source=='internal' else None),actor,session)
        await commit(session)
    except IntegrityError:
        await session.rollback();raise HTTPException(409,'An application already exists; no rows imported')
    return {'created':len(rows)}


@router.post('/applications/{identity}/stage')
async def stage_change(identity: UUID, data: StageInput, actor=Depends(writer), session=Depends(db)):
    row = await get(session, PoolApplication, identity, actor.institution_id, True)
    pool = await get(session, PoolDrive, row.drive_id, actor.institution_id)
    version(row, data.expected_version)
    if row.external_id:
        candidate = await get(session, ExternalCandidate, row.external_id, actor.institution_id)
        if not candidate.verified_at:
            raise HTTPException(409, 'Email verification is required before advancing')
    transition(row.stage, data.stage, pool.stages, row.eligibility)
    audit(session, actor.institution_id, actor, 'application.stage', {'previous': row.stage, 'new': data.stage, 'reason': data.reason}, row.id)
    row.stage = data.stage
    row.record_version += 1
    await commit(session)
    return public(row)


@router.get('/applications/{identity}/history')
async def application_history(identity: UUID, actor=Depends(require('students.read')), session=Depends(db)):
    await get(session, PoolApplication, identity, actor.institution_id)
    rows = (await session.scalars(select(RecruitmentAudit).where(scope(RecruitmentAudit, actor), RecruitmentAudit.application_id == str(identity)).order_by(RecruitmentAudit.created_at))).all()
    return [public(x) for x in rows]


@router.post('/drives/{identity}/internal-applications', status_code=201)
async def internal_apply(identity: UUID, student_id: UUID, actor=Depends(current), session=Depends(db)):
    allowed = await permissions(session, actor)
    if 'companies.write' not in allowed and 'self.write' not in allowed:
        raise HTTPException(403, 'Application access required')
    person = await get(session, Student, student_id, actor.institution_id)
    if 'companies.write' not in allowed and person.user_id != actor.id:
        raise HTTPException(404, 'Student not found')
    pool = await get(session, PoolDrive, identity, actor.institution_id, True)
    drive = await get(session, Drive, pool.drive_id, actor.institution_id)
    if drive.status != 'published' or not drive.application_start.replace(tzinfo=timezone.utc) <= now() < drive.application_end.replace(tzinfo=timezone.utc):
        raise HTTPException(409, 'Applications are closed')
    from ..operations.eligibility import bulk_facts
    from ..models import Course
    facts = (await bulk_facts(session, actor.institution_id, [person.id]))[person.id]
    course = await session.get(Course, person.course_id) if person.course_id else None
    translated = {'degree': course.name if course else '', 'branch': facts.get('department'),
                  'graduation_year': facts.get('graduation_year'), 'skills': facts.get('skills') or [],
                  'certifications': facts.get('certifications') or []}
    for target, key in [('tenth', 'class10_percentage'), ('twelfth', 'class12_percentage'), ('cgpa', 'degree_cgpa'), ('active_backlogs', 'active_backlogs'), ('historical_backlogs', 'historical_backlogs')]:
        translated[target] = float(facts[key]) if facts.get(key) is not None else None
    outcome = evaluate(pool.eligibility, translated)
    row = PoolApplication(institution_id=actor.institution_id, drive_id=pool.id, student_id=person.id, stage='verification_pending', eligibility=outcome)
    session.add(row)
    try:
        await session.flush()
    except IntegrityError:
        await session.rollback()
        raise HTTPException(409, 'Student has already applied')
    audit(session, actor.institution_id, actor, 'application.registered', {'source': 'internal'}, row.id)
    await commit(session)
    return public(row)


@router.get('/analytics')
async def analytics(actor=Depends(require('reports.read')), session=Depends(db)):
    statuses = dict((await session.execute(select(Drive.status, func.count()).join(PoolDrive, PoolDrive.drive_id == Drive.id).where(scope(PoolDrive, actor), scope(Drive, actor)).group_by(Drive.status))).all())
    stages = dict((await session.execute(select(PoolApplication.stage, func.count()).where(scope(PoolApplication, actor)).group_by(PoolApplication.stage))).all())
    sources = dict((await session.execute(select(PoolApplication.external_id.is_not(None), func.count()).where(scope(PoolApplication, actor)).group_by(PoolApplication.external_id.is_not(None)))).all())
    college_counts = (await session.execute(select(College.name, func.count()).select_from(PoolApplication).join(ExternalCandidate, ExternalCandidate.id == PoolApplication.external_id).join(College, College.id == ExternalCandidate.college_id).where(scope(PoolApplication, actor), scope(ExternalCandidate, actor), scope(College, actor)).group_by(College.id, College.name).order_by(func.count().desc()).limit(100))).all()
    company_counts = (await session.execute(select(Company.name, func.count()).select_from(PoolApplication).join(PoolDrive, PoolDrive.id == PoolApplication.drive_id).join(Drive, Drive.id == PoolDrive.drive_id).join(Company, Company.id == Drive.company_id).where(scope(PoolApplication, actor), scope(PoolDrive, actor), scope(Drive, actor), scope(Company, actor)).group_by(Company.id, Company.name).order_by(func.count().desc()).limit(100))).all()
    dates = (await session.execute(select(func.date(PoolApplication.created_at), func.count()).where(scope(PoolApplication, actor)).group_by(func.date(PoolApplication.created_at)).order_by(func.date(PoolApplication.created_at).desc()).limit(90))).all()
    return {'report_scope': 'Pool drives only; excluded from institutional placement statistics', 'drive_statuses': statuses, 'application_stages': stages, 'sources': {'external': sources.get(True, 0), 'internal': sources.get(False, 0)}, 'conversion_rate': round(100 * stages.get('joined', 0) / max(1, sum(stages.values())), 2),
            'college_registrations': [{'name': name, 'count': count} for name, count in college_counts],
            'company_registrations': [{'name': name, 'count': count} for name, count in company_counts],
            'registration_trend': [{'date': str(day), 'count': count} for day, count in dates]}


@router.post('/forms', status_code=201)
async def form_create(data: FormInput, actor=Depends(writer), session=Depends(db)):
    row = Form(institution_id=actor.institution_id, title=data.title, description=data.description,
               draft=[x.model_dump() for x in data.fields], settings=data.settings.model_dump(mode='json'),
               public_token=secrets.token_urlsafe(32), created_by=actor.id)
    session.add(row)
    await commit(session)
    return public(row)


@router.get('/forms')
async def forms(published: bool | None = None, page: int = Query(1, ge=1), size: int = Query(25, ge=1, le=100), actor=Depends(reader), session=Depends(db)):
    query = select(Form).where(scope(Form, actor))
    if published is not None:
        query = query.where(Form.published_version.is_not(None) if published else Form.published_version.is_(None))
    total = await session.scalar(select(func.count()).select_from(query.subquery()))
    rows = (await session.scalars(query.order_by(Form.updated_at.desc(), Form.id).offset((page - 1) * size).limit(size))).all()
    return {'items': [public(x) for x in rows], 'total': total, 'page': page}


@router.get('/forms/{identity}')
async def form_detail(identity: UUID, actor=Depends(reader), session=Depends(db)):
    row = await get(session, Form, identity, actor.institution_id)
    versions = (await session.scalars(select(FormVersion).where(scope(FormVersion, actor), FormVersion.form_id == row.id).order_by(FormVersion.version.desc()))).all()
    return {**public(row), 'versions': [public(v) for v in versions]}


@router.put('/forms/{identity}')
async def form_update(identity: UUID, data: FormInput, actor=Depends(writer), session=Depends(db)):
    row = await get(session, Form, identity, actor.institution_id, True)
    version(row, data.expected_version)
    row.title, row.description = data.title, data.description
    row.draft = [f.model_dump() for f in data.fields]
    row.settings = data.settings.model_dump(mode='json')
    row.record_version += 1
    await commit(session)
    return public(row)


@router.post('/forms/{identity}/duplicate', status_code=201)
async def form_duplicate(identity: UUID, actor=Depends(writer), session=Depends(db)):
    row = await get(session, Form, identity, actor.institution_id)
    data = FormInput(title=(row.title + ' (copy)')[:200], description=row.description, fields=row.draft, settings=row.settings)
    return await form_create(data, actor, session)


@router.post('/forms/{identity}/publish')
async def form_publish(identity: UUID, actor=Depends(publisher), session=Depends(db)):
    row = await get(session, Form, identity, actor.institution_id, True)
    if not row.draft:
        raise HTTPException(422, 'Add at least one field')
    number = (row.published_version or 0) + 1
    snapshot = FormVersion(institution_id=actor.institution_id, form_id=row.id, version=number, fields=row.draft, settings={**row.settings, 'title': row.title, 'description': row.description})
    session.add(snapshot)
    row.published_version = number
    row.record_version += 1
    audit(session, actor.institution_id, actor, 'form.published', {'form_id': row.id, 'version': number})
    await commit(session)
    return {**public(snapshot), 'public_path': '/public/forms/' + row.public_token}


@router.get('/forms/{identity}/responses')
async def responses(identity: UUID, page: int = Query(1, ge=1), size: int = Query(25, ge=1, le=100), actor=Depends(require('students.read')), session=Depends(db)):
    await get(session, Form, identity, actor.institution_id)
    query = select(FormResponse).join(FormVersion, FormVersion.id == FormResponse.version_id).where(scope(FormResponse, actor), scope(FormVersion, actor), FormVersion.form_id == str(identity))
    total = await session.scalar(select(func.count()).select_from(query.subquery()))
    rows = (await session.scalars(query.order_by(FormResponse.created_at.desc(), FormResponse.id).offset((page - 1) * size).limit(size))).all()
    return {'items': [public(x) for x in rows], 'total': total, 'page': page}


@router.get('/forms/{identity}/export')
async def export_responses(identity: UUID, format: Literal['csv', 'xlsx'] = 'csv', actor=Depends(require('reports.read')), session=Depends(db)):
    if 'students.read' not in await permissions(session, actor):
        raise HTTPException(403, 'Candidate data access required')
    await get(session, Form, identity, actor.institution_id)
    rows = (await session.execute(select(FormResponse, FormVersion).join(FormVersion, FormVersion.id == FormResponse.version_id).where(scope(FormResponse, actor), scope(FormVersion, actor), FormVersion.form_id == str(identity)).order_by(FormResponse.id).limit(10001))).all()
    if len(rows) > 10000:
        raise HTTPException(422, 'Export limit exceeded; use a smaller campaign')
    keys = sorted({k for r, _ in rows for k in r.values})
    output = io.StringIO(newline='')
    writer_csv = csv.writer(output)
    heading = ['reference', 'version', 'review_status', *[safe_cell(k) for k in keys]]
    writer_csv.writerow(heading)
    records = []
    for row, snapshot in rows:
        record = [row.id, snapshot.version, row.status, *[safe_cell(row.values.get(k)) for k in keys]]
        records.append(record)
        writer_csv.writerow(record)
    audit(session, actor.institution_id, actor, 'form.exported', {'form_id': str(identity), 'rows': len(rows)})
    await commit(session)
    if format == 'xlsx':
        from openpyxl import Workbook
        book = Workbook(write_only=True)
        sheet = book.create_sheet('Responses')
        sheet.append(heading)
        for record in records:
            sheet.append(record)
        binary = io.BytesIO()
        book.save(binary)
        return await storage_generated(StreamingResponse(iter([binary.getvalue()]), media_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', headers={'Content-Disposition': 'attachment; filename="form-responses.xlsx"'}), actor, 'pool')
    return await storage_generated(StreamingResponse(iter([output.getvalue()]), media_type='text/csv', headers={'Content-Disposition': 'attachment; filename="form-responses.csv"'}), actor, 'pool')


def template_catalog():
    names = ['Pool Campus Registration', 'Student Profile Registration', 'Company Recruitment Registration', 'HR Contact Registration', 'Internship Registration', 'Event Registration', 'Student Feedback', 'Placement Feedback', 'Training Registration', 'College Participation Request']
    return [{'id': str(i + 1), 'title': name, 'fields': [
        {'id': 'full_name', 'type': 'short_text', 'label': 'Full name', 'required': True, 'mapping': 'full_name'},
        {'id': 'email', 'type': 'email', 'label': 'Email address', 'required': True, 'mapping': 'email'},
        {'id': 'details', 'type': 'long_text', 'label': 'Details', 'page': 1},
        {'id': 'consent', 'type': 'consent', 'label': 'I consent to processing this response', 'required': True, 'page': 1},
    ]} for i, name in enumerate(names)]


@router.post('/applications/bulk-stage')
async def bulk_stage(data: BulkStages, actor=Depends(writer), session=Depends(db)):
    rows = []
    # Stable lock order avoids deadlocks between overlapping bulk requests.
    for identity in sorted(data.applications, key=str):
        row = await get(session, PoolApplication, identity, actor.institution_id, True)
        pool = await get(session, PoolDrive, row.drive_id, actor.institution_id)
        version(row, data.applications[identity])
        if row.external_id and not (await get(session, ExternalCandidate, row.external_id, actor.institution_id)).verified_at:
            raise HTTPException(409, 'Every candidate must verify email before advancing')
        transition(row.stage, data.stage, pool.stages, row.eligibility)
        audit(session, actor.institution_id, actor, 'application.stage', {'previous': row.stage, 'new': data.stage, 'reason': data.reason, 'bulk': True}, row.id)
        row.stage, row.record_version = data.stage, row.record_version + 1
        rows.append(row)
    await commit(session)
    return {'items': [public(row) for row in rows]}


@router.post('/external-candidates/review')
async def review_candidates(data: Review, actor=Depends(require('students.write')), session=Depends(db)):
    for identity in sorted(set(data.identities), key=str):
        row = await get(session, ExternalCandidate, identity, actor.institution_id, True)
        audit(session, actor.institution_id, actor, 'candidate.reviewed', {'candidate_id': row.id, 'previous': row.review_status, 'new': data.status, 'reason': data.reason})
        row.review_status = data.status
    await commit(session)
    return {'updated': len(set(data.identities))}


@router.post('/forms/{identity}/review')
async def review_responses(identity: UUID, data: Review, actor=Depends(require('students.write')), session=Depends(db)):
    await get(session, Form, identity, actor.institution_id)
    for response_id in sorted(set(data.identities), key=str):
        row = await get(session, FormResponse, response_id, actor.institution_id, True)
        if row.form_id != str(identity):
            raise HTTPException(404, 'Response not found')
        audit(session, actor.institution_id, actor, 'form.response_reviewed', {'response_id': row.id, 'previous': row.status, 'new': data.status, 'reason': data.reason})
        row.status = data.status
    await commit(session)
    return {'updated': len(set(data.identities))}


@router.get('/form-analytics')
async def form_analytics(actor=Depends(require('reports.read')), session=Depends(db)):
    forms_total = await session.scalar(select(func.count()).select_from(Form).where(scope(Form, actor)))
    published = await session.scalar(select(func.count()).select_from(Form).where(scope(Form, actor), Form.published_version.is_not(None)))
    responses_total, average = (await session.execute(select(func.count(), func.avg(FormResponse.elapsed_seconds)).where(scope(FormResponse, actor)))).one()
    counts = (await session.execute(select(FormResponse.form_id, func.count()).where(scope(FormResponse, actor)).group_by(FormResponse.form_id))).all()
    return {'total_forms': forms_total, 'published_forms': published, 'draft_forms': forms_total - published,
            'responses': responses_total, 'average_completion_seconds': average,
            'responses_by_form': dict(counts), 'completion_rate': None,
            'completion_rate_note': 'Requires measured form starts; no estimated or fabricated completion rate is shown.'}


@router.get('/views')
async def views(module: str, actor=Depends(reader), session=Depends(db)):
    rows = (await session.scalars(select(SavedView).where(scope(SavedView, actor), SavedView.user_id == actor.id, SavedView.module == module).order_by(SavedView.name))).all()
    return [public(x) for x in rows]


@router.post('/views')
async def save_view(data: ViewInput, actor=Depends(reader), session=Depends(db)):
    if data.module == 'external':
        # Validate the stored query rather than treating a saved view as SQL.
        known = set(DirectoryFilters.model_fields) | {'q', 'college_id', 'degree', 'branch', 'graduation_year', 'verified', 'review_status'}
        if set(data.filters) - known:
            raise HTTPException(422, 'Unsupported directory filter')
        try:
            parsed = DirectoryFilters.model_validate({k: v for k, v in data.filters.items() if k in DirectoryFilters.model_fields})
        except ValidationError:
            raise HTTPException(422, 'Invalid directory filter values')
        validate_directory_dates(parsed)
        from ..student360.academic_filters import external_columns, compile_expression
        await compile_expression(session,actor,parsed.academic_filters,external_columns(ExternalCandidate))
    row = await session.scalar(select(SavedView).where(scope(SavedView, actor), SavedView.user_id == actor.id, SavedView.module == data.module, SavedView.name == data.name).with_for_update())
    if not row:
        row = SavedView(institution_id=actor.institution_id, user_id=actor.id, module=data.module, name=data.name)
        session.add(row)
    row.filters = data.filters
    await commit(session)
    return public(row)


def validate_directory_dates(filters):
    if any(value is not None and value.tzinfo is None for value in [filters.registered_after, filters.registered_before]):
        raise HTTPException(422, 'Registration date filters require a timezone offset')
    if filters.registered_after and filters.registered_before and filters.registered_after > filters.registered_before:
        raise HTTPException(422, 'Registration date range is reversed')


@router.get('/campaigns')
async def campaigns(actor=Depends(reader), session=Depends(db)):
    rows = (await session.execute(select(Campaign, Form).join(Form, Form.id == Campaign.form_id).where(scope(Campaign, actor), scope(Form, actor)).order_by(Campaign.created_at.desc()).limit(1000))).all()
    return [{**public(c), 'public_path': '/public/forms/' + f.public_token + '?campaign=' + c.token} for c, f in rows]


@router.post('/campaigns', status_code=201)
async def campaign_create(data: CampaignInput, actor=Depends(writer), session=Depends(db)):
    await get(session, Form, data.form_id, actor.institution_id)
    row = Campaign(institution_id=actor.institution_id, form_id=str(data.form_id), name=data.name, token=secrets.token_urlsafe(32))
    session.add(row)
    await commit(session)
    return public(row)


async def public_db():
    # No student session or institutional access context is minted here. The
    # authentication service receives grants only for this gateway's own tables.
    if settings().auth_database_url:
        from ..database_security import factory
        sessions = factory(settings().auth_database_url)
    else:
        sessions = Session
    async with sessions() as session:
        yield session


async def candidate(request: Request, session=Depends(public_db)):
    header = request.headers.get('x-candidate-token', '')
    if not 32 <= len(header) <= 100:
        raise HTTPException(401, 'Candidate verification required')
    digest = hashlib.sha256(header.encode()).hexdigest()
    token = await session.scalar(select(CandidateSession).where(CandidateSession.digest == digest, CandidateSession.expires > now()))
    if not token:
        raise HTTPException(401, 'Candidate session expired')
    return await get(session, ExternalCandidate, token.candidate_id, token.institution_id)


async def live_pool(token, session, lock=False):
    query = select(PoolDrive).where(PoolDrive.registration_token == token)
    row = await session.scalar(query.with_for_update() if lock else query)
    if not row:
        raise HTTPException(404, 'Registration unavailable')
    drive = await get(session, Drive, row.drive_id, row.institution_id)
    if drive.status != 'published' or not drive.application_start.replace(tzinfo=timezone.utc) <= now() < drive.application_end.replace(tzinfo=timezone.utc):
        raise HTTPException(404, 'Registration unavailable')
    return row, drive


@router.get('/public/drives/{token}')
async def public_drive(token: str, request: Request, session=Depends(public_db)):
    await enforce(session, request, 'pool.public.read', 60)
    row, drive = await live_pool(token, session)
    query = select(College).where(College.institution_id == row.institution_id)
    if not row.open_colleges:
        query = query.join(Participation, Participation.college_id == College.id).where(Participation.drive_id == row.id, Participation.status == 'approved', Participation.institution_id == row.institution_id)
    colleges = (await session.scalars(query.order_by(College.name).limit(2000))).all()
    snapshot = await get(session, FormVersion, row.form_version_id, row.institution_id) if row.form_version_id else None
    return {'title': drive.title, 'description': row.description, 'job_title': row.job_title, 'deadline': drive.application_end,
            'application_target': row.id,
            'form': {'fields': snapshot.fields, 'settings': snapshot.settings} if snapshot else None,
            'eligibility': row.eligibility, 'colleges': [{'id': x.id, 'name': x.name} for x in colleges], 'verification_required': True}


@router.post('/public/drives/{token}/register', status_code=202)
async def register(token: str, data: Register, request: Request, session=Depends(public_db)):
    await enforce(session, request, 'pool.public.register', 5)
    config = settings()
    if config.environment != 'test' and not (config.external_delivery_enabled and config.smtp_host and config.mfa_encryption_key):
        raise HTTPException(503, 'Candidate email verification requires configured SMTP delivery and token encryption')
    pool, drive = await live_pool(token, session, True)
    if data.website or not data.consent:
        raise HTTPException(422, 'Consent is required')
    await get(session, College, data.college_id, pool.institution_id)
    participation = await session.scalar(select(Participation).where(Participation.institution_id == pool.institution_id, Participation.drive_id == pool.id, Participation.college_id == str(data.college_id), Participation.status == 'approved'))
    if not pool.open_colleges and not participation:
        raise HTTPException(422, 'This college is not approved to participate')
    email = str(data.email).casefold()
    internal = await session.scalar(select(Student.id).join(User, User.id == Student.user_id).where(Student.institution_id == pool.institution_id, User.institution_id == pool.institution_id, func.lower(User.email) == email))
    if internal:
        raise HTTPException(422, 'Institutional students must apply using their college student sign-in')
    existing = await session.scalar(select(ExternalCandidate).where(ExternalCandidate.institution_id == pool.institution_id, ExternalCandidate.email == email))
    if not existing:
        existing = ExternalCandidate(institution_id=pool.institution_id, full_name=data.full_name, email=email, mobile=data.mobile, college_id=str(data.college_id), profile=data.profile.model_dump())
        session.add(existing)
        await session.flush()
    # Unauthenticated resubmissions never overwrite an existing candidate.
    # Applying is a separate authenticated operation after email verification.
    secret = secrets.token_urlsafe(32)
    encrypted = None
    if settings().mfa_encryption_key:
        from ..mfa import cipher
        encrypted = cipher().encrypt(secret.encode()).decode()
    elif settings().environment == 'production':
        raise HTTPException(503, 'Candidate email delivery is not configured')
    challenge = Verification(institution_id=pool.institution_id, candidate_id=existing.id,
                             digest=hashlib.sha256(secret.encode()).hexdigest(), expires=now() + timedelta(minutes=30), encrypted_token=encrypted,
                             delivery_status='queued' if encrypted else 'configuration_required')
    session.add(challenge)
    audit(session, pool.institution_id, None, 'candidate.consent', {'candidate_id': existing.id, 'drive_id': pool.id, 'consent': True})
    await commit(session)
    result = {'message': 'Check your email to verify your identity, then submit your application.'}
    # Test-only capability is never returned in development or production.
    if settings().environment == 'test':
        result['test_verification_token'] = secret
    return result


@router.post('/public/verify')
async def verify(data: Token, request: Request, session=Depends(public_db)):
    await enforce(session, request, 'pool.public.verify', 10)
    row = await session.scalar(select(Verification).where(Verification.digest == hashlib.sha256(data.token.encode()).hexdigest(), Verification.used.is_(False), Verification.expires > now()).with_for_update())
    if not row:
        raise HTTPException(401, 'Verification expired or invalid')
    person = await get(session, ExternalCandidate, row.candidate_id, row.institution_id)
    person.verified_at = now()
    row.used, row.encrypted_token = True, None
    token = secrets.token_urlsafe(48)
    session.add(CandidateSession(institution_id=row.institution_id, candidate_id=person.id, digest=hashlib.sha256(token.encode()).hexdigest(), expires=now() + timedelta(hours=24)))
    await commit(session)
    return {'candidate_token': token, 'expires_in': 86400, 'candidate_reference': person.id}


@router.get('/public/me')
async def candidate_me(person=Depends(candidate), session=Depends(public_db)):
    applications = (await session.scalars(select(PoolApplication).where(PoolApplication.institution_id == person.institution_id, PoolApplication.external_id == person.id))).all()
    return {**public(person), 'applications': [public(x) for x in applications]}


@router.post('/public/logout', status_code=204)
async def candidate_logout(request: Request, person=Depends(candidate), session=Depends(public_db)):
    from sqlalchemy import delete
    await session.execute(delete(CandidateSession).where(CandidateSession.candidate_id == person.id, CandidateSession.institution_id == person.institution_id, CandidateSession.digest == hashlib.sha256(request.headers['x-candidate-token'].encode()).hexdigest()))
    await commit(session)


@router.put('/public/me')
async def candidate_update(data: CandidateUpdate, person=Depends(candidate), session=Depends(public_db)):
    # Identity is immutable here. Applications retain their eligibility snapshot.
    person.full_name, person.mobile, person.profile = data.full_name, data.mobile, data.profile.model_dump()
    person.review_status = 'pending'
    audit(session, person.institution_id, None, 'candidate.profile_updated', {'candidate_id': person.id})
    await commit(session)
    return public(person)


@router.post('/public/drives/{token}/apply', status_code=201)
async def external_apply(token: str, data: Submit, request: Request, person=Depends(candidate), session=Depends(public_db)):
    await enforce(session, request, 'pool.public.apply', 10)
    pool, drive = await live_pool(token, session, True)
    if pool.institution_id != person.institution_id:
        raise HTTPException(404, 'Registration unavailable')
    if not data.consent:
        raise HTTPException(422, 'Consent required')
    participation = await session.scalar(select(Participation).where(Participation.institution_id == pool.institution_id, Participation.drive_id == pool.id, Participation.college_id == person.college_id, Participation.status == 'approved'))
    if not pool.open_colleges and not participation:
        raise HTTPException(403, 'College participation is not approved')
    if participation and participation.capacity:
        count = await session.scalar(select(func.count()).select_from(PoolApplication).join(ExternalCandidate, ExternalCandidate.id == PoolApplication.external_id).where(PoolApplication.drive_id == pool.id, PoolApplication.institution_id == pool.institution_id, ExternalCandidate.institution_id == pool.institution_id, ExternalCandidate.college_id == person.college_id))
        if count >= participation.capacity:
            raise HTTPException(409, 'College participation limit reached')
    outcome = evaluate(pool.eligibility, person.profile)
    application = PoolApplication(institution_id=pool.institution_id, drive_id=pool.id, external_id=person.id, stage='verification_pending', eligibility=outcome)
    session.add(application)
    try:
        await session.flush()
    except IntegrityError:
        await session.rollback()
        raise HTTPException(409, 'You have already applied to this drive')
    if pool.form_version_id:
        snapshot = await get(session, FormVersion, pool.form_version_id, pool.institution_id)
        values = validate_values(snapshot.fields, data.values)
        await save_response(session, snapshot, data, values, person.id, application.id)
    elif data.values:
        raise HTTPException(422, 'This drive does not accept additional form values')
    audit(session, pool.institution_id, None, 'application.registered', {'candidate_id': person.id, 'source': 'external'}, application.id)
    await commit(session)
    return {'reference': application.id, 'stage': application.stage, 'eligibility': outcome}


@router.get('/public/forms/{token}')
async def public_form(token: str, request: Request, session=Depends(public_db)):
    await enforce(session, request, 'pool.public.read', 60)
    row = await session.scalar(select(Form).where(Form.public_token == token, Form.published_version.is_not(None)))
    if not row:
        raise HTTPException(404, 'Form unavailable')
    snapshot = await session.scalar(select(FormVersion).where(FormVersion.form_id == row.id, FormVersion.institution_id == row.institution_id, FormVersion.version == row.published_version))
    check_expiration(snapshot)
    return {'version_id': snapshot.id, 'fields': snapshot.fields, 'settings': snapshot.settings}


def check_expiration(snapshot):
    expiration = snapshot.settings.get('expires_at')
    if expiration and datetime.fromisoformat(expiration).astimezone(timezone.utc) <= now():
        raise HTTPException(410, 'Form expired')


async def save_response(session, snapshot, data, values, candidate_id=None, application_id=None):
    check_expiration(snapshot)
    # Lock the definition so limits cover every published version under races.
    await get(session, Form, snapshot.form_id, snapshot.institution_id, True)
    count = await session.scalar(select(func.count()).select_from(FormResponse).join(FormVersion, FormVersion.id == FormResponse.version_id).where(FormVersion.form_id == snapshot.form_id, FormResponse.institution_id == snapshot.institution_id))
    if count >= snapshot.settings['response_limit']:
        raise HTTPException(409, 'Form response limit reached')
    policy = snapshot.settings.get('duplicate_policy', 'exact')
    fingerprint = None
    if policy == 'exact':
        fingerprint = hashlib.sha256(json.dumps(values, sort_keys=True, separators=(',', ':')).encode()).hexdigest()
    elif policy == 'email':
        emails = [str(values[f['id']]).strip().casefold() for f in snapshot.fields if f.get('type') == 'email' and f['id'] in values]
        if not emails:
            raise HTTPException(422, 'Email is required by this form duplicate policy')
        fingerprint = hashlib.sha256(json.dumps(sorted(emails)).encode()).hexdigest()
    campaign = None
    if data.campaign_token:
        campaign = await session.scalar(select(Campaign).where(Campaign.token == data.campaign_token, Campaign.institution_id == snapshot.institution_id, Campaign.form_id == snapshot.form_id, Campaign.active.is_(True)))
        if not campaign:
            raise HTTPException(404, 'Campaign unavailable')
    row = FormResponse(institution_id=snapshot.institution_id, form_id=snapshot.form_id, version_id=snapshot.id, fingerprint=fingerprint, candidate_id=candidate_id, application_id=application_id, campaign_id=campaign.id if campaign else None, values=values, elapsed_seconds=data.elapsed_seconds)
    session.add(row)
    try:
        await session.flush()
    except IntegrityError:
        await session.rollback()
        raise HTTPException(409, 'A matching response has already been submitted')
    return row


@router.post('/public/forms/{token}/responses', status_code=201)
async def submit_form(token: str, data: Submit, request: Request, session=Depends(public_db)):
    await enforce(session, request, 'pool.public.submit', 5)
    if not data.consent:
        raise HTTPException(422, 'Consent required')
    row = await session.scalar(select(Form).where(Form.public_token == token, Form.published_version.is_not(None)).with_for_update())
    if not row:
        raise HTTPException(404, 'Form unavailable')
    snapshot = await session.scalar(select(FormVersion).where(FormVersion.form_id == row.id, FormVersion.institution_id == row.institution_id, FormVersion.version == row.published_version))
    result = await save_response(session, snapshot, data, validate_values(snapshot.fields, data.values))
    await commit(session)
    return {'reference': result.id, 'message': snapshot.settings['confirmation']}
