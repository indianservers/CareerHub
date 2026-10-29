from datetime import date
from decimal import Decimal, InvalidOperation
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request, Query
from sqlalchemy import select, func, or_
from ..core import db
from ..models import Student, Document, Audit, now
from ..security import current, require
from .models import *
from .schemas import *
from . import service as svc

router = APIRouter(prefix='/api/v1', tags=['Student 360'])


@router.get('/student-schema')
async def schema(actor=Depends(current), session=Depends(db)):
    sections = {'master': Master, **SCHEMAS}
    return {'sections': {key: {'schema': cls.model_json_schema(), 'editable_fields': sorted(await svc.allowed_fields(session, actor, key)),
                'privacy': {field: ('personal' if field in svc.SENSITIVE else 'institutional') for field in cls.model_fields}} for key, cls in sections.items()},
        'is_officer': await svc.is_officer(session, actor), 'references': {
            key: [svc.raw(row) for row in (await session.scalars(select(model).where(model.institution_id == actor.institution_id))).all()]
            for key, model in {'campuses': Campus, 'specializations': Specialization, 'grading-schemes': GradingScheme, 'skill-catalog': SkillCatalog}.items()},
        'enum_options': {key: sorted(values) for key, values in ENUMS.items()}}


@router.get('/students')
async def list_students(q: str = '', page: int = Query(1, ge=1), size: int = Query(20, ge=1, le=100),
        department_id: str | None = None, batch_id: str | None = None, status: str = 'active', sort: str = 'full_name',
        actor=Depends(require('students.read')), session=Depends(db)):
    query = select(Student).where(Student.institution_id == actor.institution_id)
    if status:
        query = query.where(Student.status == status)
    if q:
        query = query.where(or_(Student.full_name.ilike('%'+q+'%'), Student.roll_number.ilike('%'+q+'%'), Student.registration_number.ilike('%'+q+'%'), Student.student_code.ilike('%'+q+'%')))
    for key, value in [('department_id', department_id), ('batch_id', batch_id)]:
        if value:
            query = query.where(getattr(Student, key) == svc.valid_id(value))
    if sort.lstrip('-') not in {'full_name', 'roll_number', 'student_code', 'created_at'}:
        raise HTTPException(422, 'Invalid sorting column')
    total = await session.scalar(select(func.count()).select_from(query.subquery()))
    order = getattr(Student, sort.lstrip('-'))
    rows = (await session.scalars(query.order_by(order.desc() if sort.startswith('-') else order).offset((page-1)*size).limit(size))).all()
    return {'items': [await svc.serialize(session, actor, 'master', row) for row in rows], 'total': total, 'page': page}


@router.get('/student-academic-review')
async def academic_review(q: str = Query('', max_length=200), verification: str = 'pending', page: int = Query(1, ge=1),
        size: int = Query(20, ge=1, le=100), actor=Depends(require('students.read')), session=Depends(db)):
    query = select(Semester, Student).join(Student, Student.id == Semester.student_id).where(
        Student.institution_id == actor.institution_id, Semester.institution_id == actor.institution_id,
        Student.archived_at.is_(None), Semester.archived_at.is_(None))
    if verification:
        if verification not in {'pending', 'verified', 'rejected'}:
            raise HTTPException(422, 'Invalid verification status')
        query = query.where(Semester.verification == verification)
    if q:
        query = query.where(or_(Student.full_name.ilike('%'+q+'%'), Student.roll_number.ilike('%'+q+'%')))
    total = await session.scalar(select(func.count()).select_from(query.subquery()))
    rows = (await session.execute(query.order_by(Student.full_name, Semester.number).offset((page-1)*size).limit(size))).all()
    return {'items': [{'student': await svc.serialize(session, actor, 'master', student), 'semester': await svc.serialize(session, actor, 'semesters', semester)} for semester, student in rows], 'total': total, 'page': page, 'can_verify': await svc.is_officer(session, actor)}


@router.post('/students', status_code=201)
async def create_student(data: Master, request: Request, actor=Depends(current), session=Depends(db)):
    row = await svc.master_create(session, actor, data.model_dump(exclude_unset=True), request)
    await session.commit()
    return await svc.serialize(session, actor, 'master', row)


@router.get('/students/{id}')
async def get_student(id: UUID, actor=Depends(current), session=Depends(db)):
    return await svc.serialize(session, actor, 'master', await svc.student(session, str(id), actor))


@router.patch('/students/{id}')
async def patch_student(id: UUID, data: dict, request: Request, expected_version: int = Query(..., ge=1), actor=Depends(current), session=Depends(db)):
    row = await svc.student(session, str(id), actor)
    await svc.master_patch(session, actor, row, data, expected_version, request)
    await session.commit()
    return await svc.serialize(session, actor, 'master', row)


@router.get('/students/{id}/360')
async def overview(id: UUID, actor=Depends(current), session=Depends(db)):
    student = await svc.student(session, str(id), actor)
    counts = {}
    for key, model in REGISTRY.items():
        counts[key] = await session.scalar(select(func.count()).select_from(model).where(model.student_id == str(id), model.institution_id == actor.institution_id, model.archived_at.is_(None)))
    fields = ['first_name', 'date_of_birth', 'department_id', 'course_id', 'batch_id', 'admission_year', 'expected_graduation_year']
    completed = sum(bool(getattr(student, field)) for field in fields)
    # A stable published definition; the score is data completeness, never placement readiness.
    for section in ['contacts', 'guardians', 'addresses', 'qualifications', 'degrees', 'skills', 'projects']:
        completed += int(counts[section] > 0)
    summaries = await svc.academic_summary(session, actor, str(id))
    reference_labels={}
    for field,model in [('department_id',svc.Department),('course_id',svc.Course),('batch_id',svc.Batch),('campus_id',Campus),('specialization_id',Specialization)]:
        value=getattr(student,field)
        if value:
            related=await svc.get(session,model,value,actor)
            reference_labels[{'batch_id':'academic_batch_id'}.get(field,field)]=related.name
    await session.commit()
    return {'student': await svc.serialize(session, actor, 'master', student), 'section_counts': counts, 'reference_labels':reference_labels,
        'academic_summaries': summaries, 'profile_completeness': round(completed / (len(fields)+7) * 100),
        'completeness_definition': '7 core identity/admission fields and 7 populated profile sections',
        'permissions': {key: sorted(await svc.allowed_fields(session, actor, key)) for key in ['master', *REGISTRY]},
        'is_officer': await svc.is_officer(session, actor)}


@router.get('/students/{id}/academics')
async def academics(id: UUID, actor=Depends(current), session=Depends(db)):
    await svc.student(session, str(id), actor)
    summaries = await svc.academic_summary(session, actor, str(id))
    result = {'summaries': summaries, 'backlogs': await svc.backlog_timeline(session, actor, str(id))}
    for key in ['qualifications', 'degrees', 'semesters', 'subjects', 'attempts']:
        rows = (await session.scalars(select(REGISTRY[key]).where(REGISTRY[key].student_id == str(id), REGISTRY[key].institution_id == actor.institution_id, REGISTRY[key].archived_at.is_(None)))).all()
        result[key] = [await svc.serialize(session, actor, key, row) for row in rows]
    await session.commit()
    return result


@router.get('/students/{id}/backlogs')
async def backlogs(id: UUID, actor=Depends(current), session=Depends(db)):
    await svc.student(session, str(id), actor)
    return {'items': await svc.backlog_timeline(session, actor, str(id))}


@router.get('/students/{id}/placement-history')
async def placement(id: UUID, actor=Depends(current), session=Depends(db)):
    await svc.student(session, str(id), actor)
    return await svc.placement_history(session, actor, str(id))


@router.get('/students/{id}/activity')
async def activity(id: UUID, page: int = Query(1, ge=1), size: int = Query(20, ge=1, le=100), actor=Depends(current), session=Depends(db)):
    await svc.student(session, str(id), actor)
    query = select(ChangeHistory).where(ChangeHistory.student_id == str(id), ChangeHistory.institution_id == actor.institution_id)
    total = await session.scalar(select(func.count()).select_from(query.subquery()))
    rows = (await session.scalars(query.order_by(ChangeHistory.created_at.desc()).offset((page-1)*size).limit(size))).all()
    officer = await svc.is_officer(session, actor)
    return {'items': [{**{k: v for k, v in svc.raw(row).items() if k not in {'before_values', 'after_values'}},
                       'changed_fields': sorted(set(row.before_values) | set(row.after_values)),
                       **({'before_values': row.before_values, 'after_values': row.after_values} if officer else {})} for row in rows], 'total': total}


@router.get('/students/{id}/correction-requests')
async def corrections(id: UUID, actor=Depends(current), session=Depends(db)):
    await svc.student(session, str(id), actor)
    rows = (await session.scalars(select(EditRequest).where(EditRequest.student_id == str(id), EditRequest.institution_id == actor.institution_id).order_by(EditRequest.created_at.desc()))).all()
    return {'items': [svc.raw(row) for row in rows]}


@router.post('/students/{id}/correction-requests', status_code=201)
async def request_correction(id: UUID, data: CorrectionInput, request: Request, actor=Depends(current), session=Depends(db)):
    if data.section not in {'master', *REGISTRY}:
        raise HTTPException(422, 'Unknown correction section')
    owner = await svc.student(session, str(id), actor)
    fields = Master.model_fields if data.section == 'master' else SCHEMAS.get(data.section, Master).model_fields
    if data.field not in fields or data.field.endswith('_id') or data.field in {'student_code'}:
        raise HTTPException(422, 'This field cannot be corrected through a student request')
    target = owner if data.section == 'master' else await svc.get(session, REGISTRY[data.section], data.record_id, actor)
    if hasattr(target, 'student_id') and target.student_id != owner.id:
        raise HTTPException(404, 'Record not found')
    if set(data.proposed_value) != {'value'}:
        raise HTTPException(422, 'Supply proposed_value as an object with one value field')
    svc.validate(data.section, {data.field: data.proposed_value['value']}, True, svc.schema_values(data.section, target))
    row = EditRequest(institution_id=actor.institution_id, student_id=owner.id, section=data.section, field=data.field,
        record_id=target.id, proposed_value={**data.proposed_value, 'base_version': target.record_version or 1}, reason=data.reason, requested_by=actor.id)
    session.add(row)
    await session.flush()
    svc.history(session, request, actor, owner.id, 'correction-requests', row, 'request', after={'section': data.section, 'field': data.field})
    await session.commit()
    return svc.raw(row)


@router.post('/correction-requests/{id}/review')
async def review_correction(id: UUID, data: ReviewInput, request: Request, actor=Depends(require('admin.write')), session=Depends(db)):
    row = await svc.get(session, EditRequest, str(id), actor, True)
    if row.status != 'pending':
        raise HTTPException(409, 'Request was already reviewed')
    if data.decision == 'approved':
        owner = await svc.student(session, row.student_id, actor)
        proposed = {row.field: row.proposed_value['value']}
        version = row.proposed_value['base_version']
        if row.section == 'master':
            await svc.master_patch(session, actor, owner, proposed, version, request)
        else:
            target = await svc.get(session, REGISTRY[row.section], row.record_id, actor)
            await svc.section_patch(session, actor, owner, row.section, target, proposed, version, request)
    row.status, row.reviewed_by, row.reviewed_at, row.review_notes = data.decision, actor.id, now(), data.notes
    svc.history(session, request, actor, row.student_id, 'correction-requests', row, 'review', after={'status': data.decision})
    await session.commit()
    return svc.raw(row)


@router.get('/student-field-permissions')
async def list_policies(actor=Depends(require('admin.write')), session=Depends(db)):
    rows = (await session.scalars(select(FieldPermission).where(FieldPermission.institution_id == actor.institution_id))).all()
    return {'items': [svc.raw(row) for row in rows]}


@router.put('/student-field-permissions')
async def save_policy(data: PolicyInput, request: Request, actor=Depends(require('admin.write')), session=Depends(db)):
    if data.section == 'documents':
        from .documents import DOCUMENT_TYPES
        if data.field not in DOCUMENT_TYPES:
            raise HTTPException(422, 'Unknown document type')
        if data.role == 'student' and data.can_read_file and data.field != 'resume':
            raise HTTPException(422, 'Students cannot receive restricted certificate access')
    else:
        fields = Master.model_fields if data.section == 'master' else SCHEMAS.get(data.section, Master).model_fields
        if data.section not in {'master', *REGISTRY} or data.field not in fields:
            raise HTTPException(422, 'Unknown student field')
        if data.role == 'student' and data.can_edit and (data.section in svc.PROTECTED_SECTIONS or data.field.endswith('_id')):
            raise HTTPException(422, 'Student grants cannot unlock protected identity or academic fields')
    row = await session.scalar(select(FieldPermission).where(FieldPermission.institution_id == actor.institution_id,
        FieldPermission.role == data.role, FieldPermission.section == data.section, FieldPermission.field == data.field))
    if not row:
        row = FieldPermission(institution_id=actor.institution_id, **data.model_dump())
        session.add(row)
    else:
        for key, value in data.model_dump().items():
            setattr(row, key, value)
    await session.flush()
    session.add(Audit(institution_id=actor.institution_id, actor_id=actor.id, action='student.field_policy', entity='student_field_permissions', entity_id=row.id,
        correlation_id=request.state.correlation_id, summary=data.model_dump()))
    await session.commit()
    return svc.raw(row)


@router.post('/student-reference/{kind}', status_code=201)
async def reference(kind: str, data: dict, request: Request, actor=Depends(require('admin.write')), session=Depends(db)):
    models = {'campuses': Campus, 'specializations': Specialization, 'grading-schemes': GradingScheme, 'skill-catalog': SkillCatalog}
    model = models.get(kind)
    if not model:
        raise HTTPException(404, 'Unknown reference collection')
    permitted = {c.name for c in model.__table__.columns} - SERVER_FIELDS
    if set(data) - permitted or not data.get('name'):
        raise HTTPException(422, 'Invalid reference fields')
    if kind == 'grading-schemes':
        try:
            scale = Decimal(str(data.get('scale', 10)))
            for key in ['scale', 'percentage_multiplier', 'percentage_offset']:
                if data.get(key) is not None:
                    data[key] = Decimal(str(data[key]))
                    if not data[key].is_finite():
                        raise ValueError()
        except (InvalidOperation, ValueError, TypeError):
            raise HTTPException(422, 'Grading values must be finite decimals')
        if not scale.is_finite() or not 0 < scale <= 100 or data.get('attempt_policy', 'latest') not in {'latest', 'best'}:
            raise HTTPException(422, 'Invalid grading policy')
        if (data.get('percentage_multiplier') is None) != (data.get('percentage_offset') is None):
            raise HTTPException(422, 'Configure both conversion multiplier and offset or neither')
    await svc.check_links(session, data, actor)
    row = model(institution_id=actor.institution_id, **data)
    session.add(row)
    await session.flush()
    session.add(Audit(institution_id=actor.institution_id, actor_id=actor.id, action='student.reference.create', entity=model.__tablename__, entity_id=row.id, correlation_id=request.state.correlation_id, summary={'name': row.name}))
    await session.commit()
    return svc.raw(row)


@router.get('/students/{id}/{section}')
async def list_section(id: UUID, section: str, page: int = Query(1, ge=1), size: int = Query(20, ge=1, le=100),
        q: str = Query('', max_length=200), sort: str = 'created_at', verification: str = '',
        parent_id: UUID | None = None,
        actor=Depends(current), session=Depends(db)):
    await svc.student(session, str(id), actor)
    model = REGISTRY.get(section)
    if not model:
        raise HTTPException(404, 'Unknown student section')
    query = select(model).where(model.student_id == str(id), model.institution_id == actor.institution_id, model.archived_at.is_(None))
    sortable = set(SCHEMAS[section].model_fields) | {'created_at', 'updated_at'}
    if sort.lstrip('-') not in sortable:
        raise HTTPException(422, 'Invalid sorting column')
    if verification:
        if verification not in {'pending', 'verified', 'rejected'} or not hasattr(model, 'verification'):
            raise HTTPException(422, 'Invalid verification filter')
        query = query.where(model.verification == verification)
    if parent_id:
        parent_field = next((field for field in ['degree_enrollment_id', 'semester_id', 'subject_id', 'project_id'] if hasattr(model, field)), None)
        if not parent_field:
            raise HTTPException(422, 'This section has no parent filter')
        query = query.where(getattr(model, parent_field) == str(parent_id))
    rows = (await session.scalars(query)).all()
    # Search and ordering use the actor's visible values, so masked fields cannot be inferred.
    visible = [await svc.serialize(session, actor, section, row) for row in rows]
    for source, item in zip(rows, visible):
        item['reference_labels'] = {}
        for field, related_model in svc.REFS.items():
            value = getattr(source, field, None)
            if value and field in item and item[field] == value:
                cache_key = ('reference_label', related_model.__tablename__, value)
                if cache_key not in session.info:
                    related = await svc.get(session, related_model, value, actor)
                    session.info[cache_key] = next((str(getattr(related, attr)) for attr in ['name', 'full_name', 'university', 'subject_name', 'title', 'filename'] if getattr(related, attr, None)), 'Semester '+str(getattr(related, 'number', '')))
                item['reference_labels'][field] = session.info[cache_key]
    if section == 'subjects':
        attempts = (await session.scalars(select(Attempt).where(Attempt.student_id == str(id), Attempt.institution_id == actor.institution_id).order_by(Attempt.attempt_number))).all()
        grouped = {}
        for attempt in attempts:
            grouped.setdefault(attempt.subject_id, []).append(attempt)
        for item in visible:
            history = grouped.get(item['id'], [])
            item['attempt_count'] = len(history)
            item['latest_attempt'] = await svc.serialize(session, actor, 'attempts', history[-1]) if history else None
    if q:
        visible = [row for row in visible if any(q.casefold() in str(row.get(key) or '').casefold() for key in SCHEMAS[section].model_fields)]
    key = sort.lstrip('-')
    visible.sort(key=lambda row: (row.get(key) is None, row.get(key) if isinstance(row.get(key), (int, float, Decimal)) else str(row.get(key) or '')), reverse=sort.startswith('-'))
    return {'items': visible[(page-1)*size:page*size], 'total': len(visible), 'page': page}


@router.post('/students/{id}/{section}', status_code=201)
async def add_section(id: UUID, section: str, data: dict, request: Request, actor=Depends(current), session=Depends(db)):
    owner = await svc.student(session, str(id), actor)
    if section not in REGISTRY:
        raise HTTPException(404, 'Unknown student section')
    row = await svc.section_create(session, actor, owner, section, data, request)
    await session.commit()
    return await svc.serialize(session, actor, section, row)


@router.patch('/students/{id}/{section}/{record_id}')
async def edit_section(id: UUID, section: str, record_id: UUID, data: dict, request: Request,
        expected_version: int = Query(..., ge=1), actor=Depends(current), session=Depends(db)):
    owner = await svc.student(session, str(id), actor)
    if section not in REGISTRY:
        raise HTTPException(404, 'Unknown student section')
    row = await svc.get(session, REGISTRY[section], str(record_id), actor)
    if row.student_id != owner.id:
        raise HTTPException(404, 'Record not found')
    await svc.section_patch(session, actor, owner, section, row, data, expected_version, request)
    await session.commit()
    return await svc.serialize(session, actor, section, row)


@router.post('/students/{id}/{section}/{record_id}/verify')
async def verify_record(id: UUID, section: str, record_id: UUID, request: Request, expected_version: int = Query(..., ge=1),
        actor=Depends(require('admin.write')), session=Depends(db)):
    owner = await svc.student(session, str(id), actor)
    model = Student if section == 'master' else REGISTRY.get(section)
    if not model or (model != Student and not hasattr(model, 'verification')):
        raise HTTPException(422, 'This section has no verification workflow')
    row = await svc.get(session, model, str(record_id), actor)
    if (row.id if model == Student else row.student_id) != owner.id:
        raise HTTPException(404, 'Record not found')
    await svc.optimistic(session, row, expected_version)
    setattr(row, 'profile_verification_status' if model == Student else 'verification', 'verified')
    row.verified_by, row.verified_at = actor.id, now()
    svc.history(session, request, actor, owner.id, section, row, 'verify', after={'verification': 'verified'})
    await session.commit()
    return await svc.serialize(session, actor, section, row)


@router.delete('/students/{id}/{section}/{record_id}')
async def archive_section(id: UUID, section: str, record_id: UUID, request: Request, expected_version: int = Query(..., ge=1),
        actor=Depends(current), session=Depends(db)):
    owner = await svc.student(session, str(id), actor)
    if section not in REGISTRY or section in {'attempts', 'subjects', 'semesters', 'degrees', 'qualifications', 'academic-gaps'}:
        raise HTTPException(403, 'Academic history cannot be erased')
    row = await svc.get(session, REGISTRY[section], str(record_id), actor)
    if row.student_id != owner.id:
        raise HTTPException(404, 'Record not found')
    if not await svc.allowed_fields(session, actor, section):
        raise HTTPException(403, 'Record is not editable')
    await svc.optimistic(session, row, expected_version)
    row.archived_at = now()
    svc.history(session, request, actor, owner.id, section, row, 'archive')
    await session.commit()
    return {'ok': True}
