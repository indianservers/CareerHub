import json
import uuid
from datetime import date
from decimal import Decimal, ROUND_HALF_UP
from fastapi import HTTPException,Request,Depends
from pydantic import ValidationError
from sqlalchemy import select, func, update, or_
from ..models import Student, Institution, UserRole, Role, Department, Course, Batch, Document, Audit, Company, now
from ..security import permissions,current
from ..core import db
from .models import *
from .schemas import REGISTRY, SCHEMAS, Master, ALIASES, SERVER_FIELDS
from .placement_models import *

STUDENT_DEFAULTS = {'skills', 'projects', 'certifications'}
PROTECTED_SECTIONS = {'master', 'qualifications', 'degrees', 'semesters', 'subjects', 'attempts', 'academic-gaps'}
SENSITIVE = {'phone', 'alternate_phone', 'email', 'value', 'supervisor_contact', 'line1', 'line2', 'postal_code', 'latitude', 'longitude', 'date_of_birth', 'admission_category'}
SENSITIVE |= {'aadhaar_number', 'apaar_id', 'abc_id', 'passport_number', 'blood_group'}
MASK_DEFAULT = {'guardians': {'phone', 'alternate_phone', 'email'}, 'emergency-contacts': {'phone', 'alternate_phone'}}
REFS = {'campus_id': Campus, 'department_id': Department, 'course_id': Course, 'academic_batch_id': Batch,
        'marksheet_document_id': Document, 'completion_document_id': Document,
        'batch_id': Batch, 'specialization_id': Specialization, 'grading_scheme_id': GradingScheme,
        'skill_catalog_id': SkillCatalog, 'evidence_document_id': Document, 'degree_enrollment_id': Degree,
        'semester_id': Semester, 'subject_id': Subject, 'project_id': REGISTRY['projects'], 'member_student_id': Student}


def valid_id(value):
    try:
        return str(uuid.UUID(str(value)))
    except (ValueError, TypeError):
        raise HTTPException(404, 'Record not found')


async def get(session, model, id, actor, lock=False):
    query = select(model).where(model.id == valid_id(id), model.institution_id == actor.institution_id)
    if lock:
        query = query.with_for_update()
    row = await session.scalar(query)
    if not row:
        raise HTTPException(404, 'Record not found')
    return row


async def student(session, id, actor, lock=False):
    cache_key=('student_access',str(id),actor.id)
    if not lock and cache_key in session.info:
        return session.info[cache_key]
    row = await get(session, Student, id, actor, lock)
    allowed = await permissions(session, actor)
    if 'students.read' not in allowed and row.user_id != actor.id:
        raise HTTPException(404, 'Record not found')
    session.info[cache_key]=row
    return row


async def role_names(session, actor):
    key=('role_names',actor.id)
    if key not in session.info:
        session.info[key]=set((await session.scalars(select(Role.name).join(UserRole, UserRole.role_id == Role.id).where(UserRole.user_id == actor.id))).all())
    return session.info[key]


async def is_officer(session, actor):
    return 'admin.write' in await permissions(session, actor)


def validate(section, values, partial=False, existing=None):
    schema = Master if section == 'master' else SCHEMAS.get(section)
    if not schema:
        raise HTTPException(404, 'Unknown student section')
    payload = {**(existing or {}), **values} if partial else values
    try:
        parsed = schema.model_validate(payload)
    except ValidationError as error:
        raise HTTPException(422, [{'field': '.'.join(map(str, e['loc'])), 'message': e['msg']} for e in error.errors()])
    # UUID/Decimal/date stay typed for SQLAlchemy; never round-trip through floating point.
    result = parsed.model_dump(exclude_unset=not partial and section != 'master')
    result = {key: str(value) if isinstance(value, uuid.UUID) else value for key, value in result.items()}
    return {key: result[key] for key in values} if partial else result


def raw(row):
    return {column.name: getattr(row, column.name) for column in row.__table__.columns}


def schema_values(section, row):
    values = raw(row)
    if section == 'master':
        values = {**values, **{public: values[internal] for public, internal in ALIASES.items()}}
        values['first_name'] = values.get('first_name') or values['full_name']
        values = {key: values.get(key) for key in Master.model_fields}
        for key, field in Master.model_fields.items():
            if values.get(key) is None and field.default is not None and not field.is_required():
                values[key] = field.default
    else:
        values = {key: values.get(key) for key in SCHEMAS[section].model_fields}
    return values


async def check_links(session, values, actor, student_id=None):
    for key, model in REFS.items():
        if values.get(key):
            linked = await get(session, model, values[key], actor)
            if student_id and hasattr(linked, 'student_id') and linked.student_id != student_id and key != 'member_student_id':
                raise HTTPException(422, 'Related record belongs to a different student')
            if getattr(linked, 'archived_at', None):
                raise HTTPException(422, 'Related record is archived')


async def policies(session, actor):
    key=('student_policies',actor.id)
    if key in session.info:
        return session.info[key]
    roles = await role_names(session, actor)
    session.info[key]=list((await session.scalars(select(FieldPermission).where(FieldPermission.institution_id == actor.institution_id, FieldPermission.role.in_(roles)))).all())
    return session.info[key]


async def allowed_fields(session, actor, section):
    available = set(Master.model_fields if section == 'master' else SCHEMAS[section].model_fields)
    if await is_officer(session, actor):
        return available
    roles = await role_names(session, actor)
    if 'student' in roles:
        return set()
    allowed = set(available) if 'student' in roles and section in STUDENT_DEFAULTS else set()
    for rule in await policies(session, actor):
        if rule.section == section and rule.field in available:
            (allowed.add if rule.can_edit else allowed.discard)(rule.field)
    # These invariants cannot be weakened by institutional policy.
    if 'student' in roles and section in PROTECTED_SECTIONS:
        return set()
    return allowed - SERVER_FIELDS


async def profile_mutation_guard(request:Request,actor=Depends(current),session=Depends(db)):
    if request.method not in {'GET','HEAD','OPTIONS'} and 'students.read'not in await permissions(session,actor):
        # Resume submission is the only student document-write exception.
        # upload() independently verifies ownership and document type.
        import re
        if request.method == 'POST' and re.fullmatch(r'/api/v1/students/[^/]+/documents(?:/[^/]+/(?:versions|delete))?', request.url.path) and 'student' in await role_names(session, actor):
            return
        raise HTTPException(403,'Student profiles are read-only. Contact the placement office for corrections.')


async def check_edit(session, actor, section, values):
    if 'students.read'not in await permissions(session,actor):
        raise HTTPException(403,'Student profiles are read-only')
    if set(values) - await allowed_fields(session, actor, section):
        raise HTTPException(403, 'One or more fields are not editable with your permissions')


async def serialize(session, actor, section, row):
    values = raw(row)
    if section == 'identity-details':
        if values.get('aadhaar_number'):
            values['aadhaar_number'] = '•••• •••• ' + values['aadhaar_number'][-4:]
        if not await is_officer(session, actor):
            for field in ['aadhaar_number', 'apaar_id', 'abc_id', 'passport_number']:
                if values.get(field):
                    values[field] = '••••'
    for key in ['data', 'identity', 'storage_key', 'password_hash']:
        values.pop(key, None)
    if section == 'master':
        for public, internal in ALIASES.items():
            values[public] = values.pop(internal)
        values['first_name'] = values.get('first_name') or values['full_name']
    if not await is_officer(session, actor):
        # Internal actor references are not part of the student presentation.
        for key in ['created_by', 'updated_by', 'verified_by', 'scan_status']:
            values.pop(key, None)
        role_set = await role_names(session, actor)
        rules = await policies(session, actor)
        for rule in rules:
            if rule.section == section and (rule.privacy == 'confidential' or ('student' in role_set and rule.mask_for_student)):
                if values.get(rule.field) is not None:
                    values[rule.field] = '••••'
        if 'student' in role_set:
            if section == 'contacts' and values.get('privacy') == 'confidential' and values.get('value'):
                values['value'] = '••••'
            institution = await session.get(Institution, actor.institution_id)
            if institution.config.get('mask_student_contacts', True):
                for key in MASK_DEFAULT.get(section, set()):
                    if values.get(key):
                        values[key] = '••••' + str(values[key])[-2:]
    values['record_version'] = values.get('record_version') or 1
    return values


def jsonable(value):
    return json.loads(json.dumps(value, default=str))


def history(session, request, actor, student_id, section, row, action, before=None, after=None):
    before, after = jsonable(before or {}), jsonable(after or {})
    if section == 'identity-details':
        before = {key: '[redacted]' for key in before}
        after = {key: '[redacted]' for key in after}
    session.add(ChangeHistory(institution_id=actor.institution_id, student_id=student_id, actor_id=actor.id,
        section=section, entity_id=row.id, action=action, before_values=before, after_values=after,
        correlation_id=request.state.correlation_id))
    session.add(Audit(institution_id=actor.institution_id, actor_id=actor.id, action='student360.' + action,
        entity=row.__tablename__, entity_id=row.id, correlation_id=request.state.correlation_id,
        summary={'section': section, 'fields': sorted(set(before) | set(after))}))
    event_type=None
    if action in {'create','update'} and section in PROTECTED_SECTIONS and getattr(row,'verification',getattr(row,'profile_verification_status',None))=='pending':
        event_type='academic.verification_pending'
    elif action=='verify':
        event_type='certificate.verification_updated'if section=='certifications'else'student.verification_updated'
    if event_type:
        from ..lifecycle.models import NotificationEvent
        session.add(NotificationEvent(institution_id=actor.institution_id,event_type=event_type,entity_id=row.id,payload={'student_id':student_id}))


async def optimistic(session, row, version):
    # UPDATE compare-and-swap prevents lost writes even when two requests validate concurrently.
    model = type(row)
    expected = row.record_version or 1
    if version != expected:
        raise HTTPException(409, 'This record has changed. Reload it before editing.')
    statement = update(model).where(model.id == row.id, func.coalesce(model.record_version, 1) == version).values(record_version=version + 1)
    result = await session.execute(statement.execution_options(synchronize_session=False))
    if result.rowcount != 1:
        raise HTTPException(409, 'Concurrent update detected. Reload the record.')
    row.record_version = version + 1


async def verify_reviewed_record(session, actor, row, section, expected_version, request):
    """Shared verification mutation; callers own scope checks and transaction."""
    await optimistic(session,row,expected_version)
    setattr(row,'profile_verification_status' if section=='master' else 'verification','verified')
    row.verified_by,row.verified_at=actor.id,now()
    history(session,request,actor,row.id if section=='master' else row.student_id,section,row,'verify',after={'verification':'verified'})


async def check_student_identifiers(session, actor, values, exclude=None):
    for field, label in [('roll_number', 'Roll number'), ('university_registration_number', 'Registration number'),
                         ('student_code', 'Student ID'), ('admission_number', 'Admission number')]:
        value = values.get(field)
        if not value:
            continue
        value = str(value).strip()
        values[field] = value
        column = getattr(Student, ALIASES.get(field, field))
        query = select(Student.id).where(Student.institution_id == actor.institution_id,
            func.lower(func.trim(column)) == value.lower())
        if exclude:
            query = query.where(Student.id != exclude)
        if await session.scalar(query.limit(1)):
            raise HTTPException(409, f'{label} already exists. Use a unique {label.lower()}.')


async def master_create(session, actor, values, request):
    if not await is_officer(session, actor):
        raise HTTPException(403, 'Only placement officers can create student master records')
    values = validate('master', values)
    await check_student_identifiers(session, actor, values)
    await check_links(session, values, actor)
    await validate_academic_links(session, 'master', values, actor, None)
    internal = {ALIASES.get(key, key): value for key, value in values.items()}
    internal['full_name'] = ' '.join(filter(None, [internal.get('first_name'), internal.get('middle_name'), internal.get('last_name')]))
    internal['student_code'] = internal.get('student_code') or f'STU-{date.today().year}-{uuid.uuid4().hex[:8].upper()}'
    row = Student(institution_id=actor.institution_id, created_by=actor.id, updated_by=actor.id,
        profile_verification_status='pending', record_version=1, **internal)
    session.add(row)
    await session.flush()
    history(session, request, actor, row.id, 'master', row, 'create', after=values)
    return row


async def master_patch(session, actor, row, values, version, request):
    await check_edit(session, actor, 'master', values)
    parsed = validate('master', values, True, schema_values('master', row))
    await check_student_identifiers(session, actor, parsed, row.id)
    await check_links(session, parsed, actor, row.id)
    await validate_academic_links(session, 'master', {**schema_values('master', row), **parsed}, actor, row.id)
    await optimistic(session, row, version)
    before = {key: schema_values('master', row).get(key) for key in parsed}
    for key, value in parsed.items():
        setattr(row, ALIASES.get(key, key), value)
    row.full_name = ' '.join(filter(None, [row.first_name or row.full_name, row.middle_name, row.last_name]))
    row.profile_verification_status = 'pending'
    row.verified_at = row.verified_by = None
    row.updated_by = actor.id
    if row.status == 'archived':
        row.archived_at = now()
    history(session, request, actor, row.id, 'master', row, 'update', before, parsed)
    return row


async def validate_academic_links(session, section, values, actor, student_id):
    for field, required_type in [('marksheet_document_id', 'semester_marksheet'), ('completion_document_id', 'internship_certificate')]:
        if values.get(field):
            evidence = await get(session, Document, values[field], actor)
            if evidence.document_type_code != required_type:
                raise HTTPException(422, f'{field} requires a {required_type} document')
    if section in {'degrees', 'master'} and values.get('specialization_id'):
        specialization = await get(session, Specialization, values['specialization_id'], actor)
        if values.get('course_id') and specialization.course_id != values['course_id']:
            raise HTTPException(422, 'Specialization belongs to another course')
    if section == 'certifications' and values.get('evidence_document_id'):
        evidence = await get(session, Document, values['evidence_document_id'], actor)
        if evidence.document_type_code != 'certification_evidence':
            raise HTTPException(422, 'Select professional certification evidence')
    if section == 'qualifications' and values.get('grading_scheme_id') and values.get('cgpa') is not None:
        scheme = await get(session, GradingScheme, values['grading_scheme_id'], actor)
        if values.get('cgpa_scale') != scheme.scale or values['cgpa'] > scheme.scale:
            raise HTTPException(422, 'Qualification CGPA must match the configured grading scale')
    if section == 'degrees':
        if values.get('expected_end_year', 0) < values.get('start_year', 0):
            raise HTTPException(422, 'Degree end year precedes admission')
        if (values.get('entry_semester') or 1) > (values.get('semester_count') or 8):
            raise HTTPException(422, 'Entry semester exceeds degree duration')
    if section == 'semesters':
        degree = await get(session, Degree, values['degree_enrollment_id'], actor)
        if not degree.entry_semester <= values['number'] <= degree.semester_count:
            raise HTTPException(422, 'Semester is outside this degree enrollment')
        scheme = await get(session, GradingScheme, degree.grading_scheme_id, actor)
        if values.get('grading_scheme_id') and values['grading_scheme_id'] != degree.grading_scheme_id:
            raise HTTPException(422, 'Semester grading scheme must match its degree')
        for key in ['sgpa', 'cgpa']:
            if values.get(key) is not None and values[key] > scheme.scale:
                raise HTTPException(422, 'Grade point exceeds the configured grading scale')
    if section == 'attempts':
        subject = await get(session, Subject, values['subject_id'], actor)
        semester = await get(session, Semester, subject.semester_id, actor)
        degree = await get(session, Degree, semester.degree_enrollment_id, actor)
        scheme = await get(session, GradingScheme, degree.grading_scheme_id, actor)
        if values['internal_marks'] > subject.maximum_internal_marks or values['external_marks'] > subject.maximum_external_marks or values['grade_points'] > scheme.scale:
            raise HTTPException(422, 'Subject marks or grade points exceed the configured maximum')
        if values['result_status'] == 'failed' and values['grade_points'] != 0:
            raise HTTPException(422, 'Failed attempts must have zero grade points')
        previous = await session.scalar(select(Attempt).where(Attempt.subject_id == subject.id).order_by(Attempt.attempt_number.desc()).limit(1))
        if values['attempt_number'] != (previous.attempt_number + 1 if previous else 1):
            raise HTTPException(422, 'Attempt numbers must form a complete sequence starting at one')
        if previous and (values['attempt_number'] <= previous.attempt_number or values['exam_date'] < previous.exam_date):
            raise HTTPException(422, 'New attempts must follow the existing attempt sequence and dates')


async def canonical_skill(session,actor,values,existing_id=None):
    values=dict(values)
    from .master_hub import catalogs
    hub=await catalogs(session,actor)
    selected=None
    for record in hub['records']['skills']:
        if not record.get('active',True) and record['id']!=existing_id:continue
        if str(values.get('skill_catalog_id'))==record['id'] or (not values.get('skill_catalog_id') and str(values.get('name','')).casefold() in {record['name'].casefold(),*[a.casefold() for a in record.get('aliases',[])]}):
            selected=record;break
    if values.get('skill_catalog_id') and not selected:raise HTTPException(422,'This skill is disabled or unavailable; choose an active skill')
    if selected:values.update(skill_catalog_id=selected['id'],name=selected['name'],category=selected['category'])
    return values


async def duplicate_skill(session,actor,student_id,values,exclude=None):
    from .master_hub import catalogs,skill_match
    record=next((r for r in (await catalogs(session,actor))['records']['skills'] if r['id']==values.get('skill_catalog_id')),None)
    if not record:return False
    model=REGISTRY['skills']
    conditions=[model.student_id==student_id,model.institution_id==actor.institution_id,model.archived_at.is_(None),skill_match(model,record)]
    if exclude:conditions.append(model.id!=exclude)
    return bool(await session.scalar(select(model.id).where(*conditions).limit(1)))


async def canonical_entry_details(session,actor,section,values):
    if section not in {'certifications','training'} or 'title' not in values:return values
    from .master_hub import catalogs
    rows=(await catalogs(session,actor))['records'][section]
    for row in rows:
        if row.get('active',True) and str(values.get('title','')).casefold() in {row['name'].casefold(),*[alias.casefold() for alias in row.get('aliases',[])]}:
            key='issuer' if section=='certifications' else 'provider'
            return {**values,'title':row['name'],key:row[key]}
    return values


async def section_create(session, actor, student_row, section, values, request, record_id=None):
    values=await canonical_entry_details(session,actor,section,values)
    if section=='skills':
        values=await canonical_skill(session,actor,values)
        if values.get('skill_catalog_id'):
            model=REGISTRY['skills']
            if await duplicate_skill(session,actor,student_row.id,values):raise HTTPException(409,'Student already has this skill')
    await check_edit(session, actor, section, values)
    values = validate(section, values)
    await check_links(session, values, actor, student_row.id)
    await validate_academic_links(session, section, values, actor, student_row.id)
    defaults = {'degrees': {'semester_count': 8, 'entry_semester': 1, 'status': 'enrolled'},
                'semesters': {'total_credits': 0, 'earned_credits': 0}, 'attempts': {'exam_type': 'regular'}}.get(section, {})
    row = REGISTRY[section](institution_id=actor.institution_id, student_id=student_row.id, record_version=1, **{**defaults, **values})
    if record_id:
        row.id = record_id
    session.add(row)
    await session.flush()
    history(session, request, actor, student_row.id, section, row, 'create', after=values)
    if section == 'attempts':
        if row.result_status in {'failed', 'absent', 'passed'}:
            prior_failure = await session.scalar(select(Attempt.id).where(Attempt.subject_id == row.subject_id, Attempt.id != row.id, Attempt.result_status.in_(['failed', 'absent'])).limit(1))
            if row.result_status != 'passed' or prior_failure:
                session.add(BacklogEvent(institution_id=actor.institution_id, student_id=student_row.id, subject_id=row.subject_id,
                    attempt_id=row.id, event_type='cleared' if row.result_status == 'passed' else 'failed', event_date=row.exam_date))
    return row


async def section_patch(session, actor, student_row, section, row, values, version, request):
    values=await canonical_entry_details(session,actor,section,values)
    if section=='skills' and ('skill_catalog_id' in values or 'name' in values):
        values=await canonical_skill(session,actor,values,row.skill_catalog_id)
        model=REGISTRY['skills']
        if values.get('skill_catalog_id') and await duplicate_skill(session,actor,student_row.id,values,row.id):raise HTTPException(409,'Student already has the target skill; resolve duplicate skill entries first')
    if section == 'attempts':
        raise HTTPException(409, 'Exam attempts are append-only; record a revaluation or supplementary attempt')
    await check_edit(session, actor, section, values)
    parsed = validate(section, values, True, schema_values(section, row))
    await check_links(session, parsed, actor, student_row.id)
    complete = {**schema_values(section, row), **parsed}
    await validate_academic_links(session, section, complete, actor, student_row.id)
    await optimistic(session, row, version)
    before = {key: getattr(row, key) for key in parsed}
    for key, value in parsed.items():
        setattr(row, key, value)
    if hasattr(row, 'verification'):
        row.verification, row.verified_by, row.verified_at = 'pending', None, None
    history(session, request, actor, student_row.id, section, row, 'update', before, parsed)
    return row


async def academic_summary(session, actor, student_id, persist=False):
    degrees = (await session.scalars(select(Degree).where(Degree.student_id == student_id, Degree.institution_id == actor.institution_id, Degree.archived_at.is_(None)).order_by(Degree.created_at.desc()))).all()
    results = []
    for degree in degrees:
        scheme = await get(session, GradingScheme, degree.grading_scheme_id, actor)
        semesters = (await session.scalars(select(Semester).where(Semester.degree_enrollment_id == degree.id, Semester.archived_at.is_(None)))).all()
        subjects = list((await session.scalars(select(Subject).where(Subject.semester_id.in_([s.id for s in semesters]), Subject.archived_at.is_(None)))).all()) if semesters else []
        credits, earned, weighted = Decimal(0), Decimal(0), Decimal(0)
        active = historical = 0
        all_attempts = (await session.scalars(select(Attempt).where(Attempt.subject_id.in_([s.id for s in subjects])).order_by(Attempt.attempt_number))).all() if subjects else []
        chosen_ids = {}
        passed_subjects = 0
        by_subject = {}
        for attempt in all_attempts:
            by_subject.setdefault(attempt.subject_id, []).append(attempt)
        semester_totals = {semester.id: {'semester_id': semester.id, 'number': semester.number, 'credits': Decimal(0), 'earned_credits': Decimal(0), 'weighted': Decimal(0), 'subjects_recorded': 0, 'subjects_with_results': 0, 'subjects_completed': 0, 'resolved_results': 0, 'active_backlogs': 0} for semester in semesters}
        for subject in subjects:
            totals = semester_totals[subject.semester_id]
            totals['subjects_recorded'] += 1
            attempts = by_subject.get(subject.id, [])
            if not attempts:
                continue
            chosen = max(attempts, key=lambda x: (x.grade_points, x.attempt_number)) if scheme.attempt_policy == 'best' else attempts[-1]
            chosen_ids[subject.id] = chosen.id
            passed_subjects += int(chosen.result_status == 'passed')
            totals['subjects_completed'] += int(chosen.result_status == 'passed')
            totals['resolved_results'] += int(chosen.result_status in {'passed','failed','absent'})
            credits += subject.credits
            if chosen.result_status == 'passed':
                earned += subject.credits
            weighted += subject.credits * chosen.grade_points
            totals['credits'] += subject.credits
            totals['earned_credits'] += subject.credits if chosen.result_status == 'passed' else Decimal(0)
            totals['weighted'] += subject.credits * chosen.grade_points
            totals['subjects_with_results'] += 1
            historical += int(any(a.result_status in {'failed', 'absent'} for a in attempts))
            resolved = [a for a in attempts if a.result_status in {'passed', 'failed', 'absent'}]
            subject_active = int(bool(resolved) and resolved[-1].result_status != 'passed')
            active += subject_active
            totals['active_backlogs'] += subject_active
        cgpa = (weighted / credits).quantize(Decimal('.001'), rounding=ROUND_HALF_UP) if credits else None
        percentage = None
        if cgpa is not None and scheme.percentage_multiplier is not None and scheme.percentage_offset is not None:
            percentage = (cgpa * scheme.percentage_multiplier + scheme.percentage_offset).quantize(Decimal('.001'))
            if not 0 <= percentage <= 100:
                raise HTTPException(422, 'Configured conversion produces an invalid percentage')
        if persist:
            summary = await session.scalar(select(AcademicSummary).where(AcademicSummary.degree_enrollment_id == degree.id))
            if not summary:
                summary = AcademicSummary(institution_id=actor.institution_id, student_id=student_id, degree_enrollment_id=degree.id, computed_at=now())
                session.add(summary)
            summary.cgpa, summary.attempted_credits, summary.earned_credits = cgpa, credits, earned
            summary.active_backlogs, summary.historical_backlogs, summary.computed_at = active, historical, now()
        semester_rows=[]
        cumulative_credits=cumulative_weighted=Decimal(0)
        for totals in sorted(semester_totals.values(),key=lambda row:row['number']):
            cumulative_credits+=totals['credits'];cumulative_weighted+=totals['weighted']
            semester_rows.append({**{key:str(value) if isinstance(value,Decimal) else value for key,value in totals.items() if key!='weighted'},
                'sgpa':str((totals['weighted']/totals['credits']).quantize(Decimal('.001'),rounding=ROUND_HALF_UP)) if totals['credits'] else None,
                'cgpa':str((cumulative_weighted/cumulative_credits).quantize(Decimal('.001'),rounding=ROUND_HALF_UP)) if cumulative_credits else None,
                'completed':totals['subjects_recorded']>0 and totals['resolved_results']==totals['subjects_recorded']})
        results.append({'attempt_policy':scheme.attempt_policy,'selected_attempt_ids':chosen_ids,
            'subjects_completed':passed_subjects,'recorded_curriculum_credits':str(sum((subject.credits for subject in subjects),Decimal(0))),
            'completed_semesters':sum(row['completed'] for row in semester_rows),
            'degree_id': degree.id, 'university': degree.university, 'grading_scheme': scheme.name,
            'cgpa': str(cgpa) if cgpa is not None else None, 'scale': str(scheme.scale), 'percentage': str(percentage) if percentage is not None else None,
            'attempted_credits': str(credits), 'earned_credits': str(earned), 'active_backlogs': active, 'historical_backlogs': historical,
            'recorded_semesters': len(semesters), 'expected_semesters': degree.semester_count - degree.entry_semester + 1,
            'current_arrears': active,
            'semester_summaries': semester_rows,
            'calculation': f'Credit weighted; {scheme.attempt_policy} attempt; includes only subjects with recorded attempts'})
    if persist:await session.flush()
    return results


async def backlog_timeline(session, actor, id):
    rows = (await session.scalars(select(Subject).where(Subject.student_id == id, Subject.institution_id == actor.institution_id))).all()
    result = []
    for subject in rows:
        attempts = (await session.scalars(select(Attempt).where(Attempt.subject_id == subject.id).order_by(Attempt.attempt_number))).all()
        failed = [a for a in attempts if a.result_status in {'failed', 'absent'}]
        if failed:
            resolved = [a for a in attempts if a.result_status in {'passed', 'failed', 'absent'}]
            result.append({'subject_id': subject.id, 'subject_code': subject.subject_code, 'subject_name': subject.subject_name,
                'active': resolved[-1].result_status != 'passed', 'number_of_attempts': len(attempts),
                'reappearance_dates': [a.exam_date for a in attempts if a.attempt_number > 1],
                'failure_date': failed[0].exam_date, 'clearance_date': next((a.exam_date for a in attempts if a.result_status == 'passed' and a.attempt_number > failed[-1].attempt_number), None),
                'attempts': [await serialize(session, actor, 'attempts', a) for a in attempts]})
    return result


async def placement_history(session, actor, id):
    applications = (await session.scalars(select(Application).where(Application.student_id == id, Application.institution_id == actor.institution_id))).all()
    interviews = (await session.scalars(select(Interview).where(Interview.student_id == id, Interview.institution_id == actor.institution_id))).all()
    offers = (await session.scalars(select(Offer).where(Offer.student_id == id, Offer.institution_id == actor.institution_id))).all()
    staff = 'companies.read' in await permissions(session, actor)
    if not staff:
        offers = [offer for offer in offers if offer.released_by and offer.status not in {'draft', 'approved', None}]
    decisions = (await session.scalars(select(OfferDecision).where(OfferDecision.student_id == id, OfferDecision.institution_id == actor.institution_id))).all()
    joins = (await session.scalars(select(JoiningStatus).where(JoiningStatus.student_id == id, JoiningStatus.institution_id == actor.institution_id))).all()
    company_ids, drive_ids, attended_companies = set(), set(), set()
    application_context = {}
    attended_interviews = 0
    for application in applications:
        role = await get(session, JobRole, application.job_role_id, actor)
        drive = await get(session, Drive, role.drive_id, actor)
        company_ids.add(drive.company_id)
        company = await get(session, Company, drive.company_id, actor)
        application_context[application.id] = {'company_id': company.id, 'company_name': company.name, 'drive_id': drive.id, 'drive_title': drive.title, 'job_title': role.title}
        for interview in [i for i in interviews if i.application_id == application.id]:
            attendance = await session.scalar(select(Attendance).where(Attendance.interview_id == interview.id, Attendance.status.in_(['attended','present','late'])))
            if attendance:
                attended_interviews += 1
                attended_companies.add(drive.company_id)
                drive_ids.add(drive.id)
    latest_decisions = {}
    for decision in sorted(decisions, key=lambda x: x.decided_at):
        latest_decisions[decision.offer_id] = decision.decision
    latest_joins = {}
    for joining in sorted(joins, key=lambda row: row.updated_at):
        latest_joins[joining.offer_id] = joining
    offer_by_id = {offer.id: offer for offer in offers}
    joined_companies = {application_context[offer_by_id[offer_id].application_id]['company_id'] for offer_id, joining in latest_joins.items() if joining.status == 'joined' and offer_id in offer_by_id and offer_by_id[offer_id].application_id in application_context}
    events = (await session.scalars(select(ApplicationStatusEvent).where(ApplicationStatusEvent.application_id.in_([a.id for a in applications]), ApplicationStatusEvent.institution_id == actor.institution_id).order_by(ApplicationStatusEvent.created_at))).all() if applications else []
    assessments = (await session.scalars(select(Assessment).where(Assessment.student_id == id, Assessment.institution_id == actor.institution_id))).all()
    attendance_rows = (await session.scalars(select(Attendance).where(Attendance.interview_id.in_([i.id for i in interviews]), Attendance.institution_id == actor.institution_id))).all() if interviews else []
    return {'metrics': {'companies_applied_to': len(company_ids), 'unique_companies_attended': len(attended_companies),
        'drives_participated_in': len(drive_ids), 'interviews_scheduled': len(interviews), 'interviews_attended': attended_interviews,
        'rounds_cleared': sum(i.result == 'cleared' for i in interviews), 'rejections': sum(a.status == 'rejected' for a in applications),
        'offers_received': len(offers), 'offers_accepted': sum(v == 'accepted' for v in latest_decisions.values()),
        'joined_companies': len(joined_companies)},
        'applications': [{**raw(a), **application_context[a.id]} for a in applications],
        'application_status_events': [{k: v for k, v in raw(event).items() if k != 'actor_id'} for event in events],
        'interviews': [{**{k: v for k, v in raw(i).items() if k != 'feedback'}, **application_context.get(i.application_id, {}), 'attendance': next((row.status for row in attendance_rows if row.interview_id == i.id), 'not_recorded')} for i in interviews],
        'assessments': [raw(row) for row in assessments],
        'offers': [{**{key:value for key,value in raw(o).items() if staff or key not in {'authorized_notes','created_by','approved_by','released_by'}}, **application_context.get(o.application_id, {}), 'decision': latest_decisions.get(o.id, 'pending'), 'joining_status': latest_joins[o.id].status if o.id in latest_joins else 'not_recorded'} for o in offers]}
