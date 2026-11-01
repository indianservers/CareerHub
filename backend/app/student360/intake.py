"""Private resumable drafts and atomic, normalized Student 360 intake."""
import json
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request, Query
from pydantic import Field
from sqlalchemy import select, func, or_
from sqlalchemy.orm import aliased
from sqlalchemy.exc import IntegrityError
from ..core import db
from ..models import Student, now
from ..security import require
from .intake_models import StudentIntakeDraft
from .schemas import Strict, Master, SCHEMAS, REGISTRY, ENUMS
from .models import AcademicSummary, Degree, Semester, GradingScheme
from . import service as svc

router = APIRouter(prefix='/api/v1/student-intake', tags=['Student intake'])
TABS = [
    ('Personal Details', ['master:personal']), ('Identity Details', ['identity-details']),
    ('Contact & Address', ['contacts', 'addresses']), ('Parents & Guardian', ['guardians', 'emergency-contacts']),
    ('College & Accommodation', ['master:college', 'degrees']), ('10th, 12th & Diploma', ['qualifications', 'academic-gaps']),
    ('Semester Academics', ['semesters', 'subjects']), ('Backlog Register', ['attempts']),
    ('Skills & Languages', ['skills', 'languages', 'training']), ('Certifications & Achievements', ['certifications', 'achievements']),
    ('Projects & Experience', ['projects', 'internships', 'work-experience', 'extracurricular-activities']),
    ('Placement Preferences', ['placement-preferences']), ('Placement Activity', []),
    ('Documents & Verification', []), ('Consent & Administration', ['profile-consent'])]
PERSONAL = ['student_code', 'roll_number', 'university_registration_number', 'admission_number', 'admission_year',
    'first_name', 'middle_name', 'last_name', 'preferred_name', 'date_of_birth', 'gender', 'nationality', 'blood_group', 'mother_tongue']
ORDER = list(REGISTRY)
# Foreign-key dependencies must precede their consumers.
ORDER = ['contacts', 'addresses', 'guardians', 'emergency-contacts', 'qualifications', 'academic-gaps', 'degrees',
    'semesters', 'subjects', 'attempts'] + [s for s in ORDER if s not in {'contacts','addresses','guardians','emergency-contacts','qualifications','academic-gaps','degrees','semesters','subjects','attempts','project-members'}] + ['project-members']

class IntakePayload(Strict):
    master: dict = Field(default_factory=dict)
    sections: dict[str, list[dict]] = Field(default_factory=dict)

class DraftInput(Strict):
    payload: IntakePayload
    expected_version: int = Field(ge=0)

def check_payload(payload):
    if len(json.dumps(payload.model_dump()).encode('utf-8')) > 2_000_000:
        raise HTTPException(413, 'Maximum draft size is 2 MB')
    if set(payload.master) - set(Master.model_fields) or set(payload.sections) - set(REGISTRY):
        raise HTTPException(422, 'Unknown student field or section')
    if sum(len(rows) for rows in payload.sections.values()) > 1000:
        raise HTTPException(422, 'Maximum 1000 linked records per student')
    for section, rows in payload.sections.items():
        if section in {'identity-details','placement-preferences','profile-consent'} and len(rows) > 1:
            raise HTTPException(422, f'Only one {section} record is allowed')
        for row in rows:
            if '_key' in row and (not isinstance(row['_key'], str) or not 1 <= len(row['_key']) <= 100):
                raise HTTPException(422, 'Linked record keys must be strings of 1–100 characters')
            if set(row) - (set(SCHEMAS[section].model_fields) | {'_key'}):
                raise HTTPException(422, f'Unknown field in {section}')

async def officer(session, actor):
    if not await svc.is_officer(session, actor):
        raise HTTPException(403, 'Student intake requires placement officer permission')

@router.get('/schema')
async def intake_schema(actor=Depends(require('students.write')), session=Depends(db)):
    await officer(session, actor)
    return {'tabs': [{'title': title, 'sections': sections} for title, sections in TABS], 'personal_fields': PERSONAL,
        'enum_options': {key: sorted(values) for key, values in ENUMS.items()},
        'sections': {key: schema.model_json_schema() for key, schema in {'master': Master, **SCHEMAS}.items()}}

@router.get('/drafts')
async def drafts(actor=Depends(require('students.write')), session=Depends(db)):
    await officer(session, actor)
    rows = (await session.scalars(select(StudentIntakeDraft).where(StudentIntakeDraft.institution_id == actor.institution_id,
        StudentIntakeDraft.owner_id == actor.id, StudentIntakeDraft.student_id.is_(None)).order_by(StudentIntakeDraft.updated_at.desc()).limit(50))).all()
    return {'items': [{'id': r.id, 'name': r.payload.get('master', {}).get('first_name') or 'Untitled student', 'updated_at': r.updated_at} for r in rows]}

async def own_draft(session, actor, id):
    row = await svc.get(session, StudentIntakeDraft, str(id), actor, lock=True)
    if row.owner_id != actor.id:
        raise HTTPException(404, 'Draft unavailable')
    return row

@router.get('/drafts/{id}')
async def load_draft(id: UUID, actor=Depends(require('students.write')), session=Depends(db)):
    await officer(session, actor)
    row = await own_draft(session, actor, id)
    from .intake_attachments import items,metadata
    return {'id': row.id, 'payload': row.payload, 'record_version': row.record_version, 'student_id': row.student_id,'attachments':[metadata(r) for r in await items(session,row)]}

@router.put('/drafts/{id}')
async def save_draft(id: UUID, data: DraftInput, actor=Depends(require('students.write')), session=Depends(db)):
    await officer(session, actor)
    check_payload(data.payload)
    row = await session.scalar(select(StudentIntakeDraft).where(StudentIntakeDraft.id == str(id)).with_for_update())
    if row:
        if row.institution_id != actor.institution_id or row.owner_id != actor.id:
            raise HTTPException(404, 'Draft unavailable')
        if row.student_id or row.record_version != data.expected_version:
            raise HTTPException(409, 'Draft changed or already submitted; reload it')
        row.record_version += 1
        row.payload = data.payload.model_dump()
        row.updated_at = now()
    else:
        if data.expected_version != 0:
            raise HTTPException(409, 'Draft unavailable; reload the draft list')
        row = StudentIntakeDraft(id=str(id), institution_id=actor.institution_id, owner_id=actor.id,
            payload=data.payload.model_dump(), record_version=1)
        session.add(row)
    await session.commit()
    return {'id': row.id, 'record_version': row.record_version, 'saved_at': row.updated_at}

@router.post('/drafts/{id}/submit', status_code=201)
async def submit(id: UUID, request: Request, expected_version: int = Query(..., ge=1),
        actor=Depends(require('students.write')), session=Depends(db)):
    await officer(session, actor)
    draft = await own_draft(session, actor, id)
    if draft.student_id:
        return {'student_id': draft.student_id, 'already_submitted': True}
    if expected_version != draft.record_version:
        raise HTTPException(409, 'Draft changed; reload before submitting')
    payload = IntakePayload.model_validate(draft.payload)
    check_payload(payload)
    created_paths=[]
    try:
        student = await svc.master_create(session, actor, payload.master, request)
        local_ids = {}
        for section in ORDER:
            for record in payload.sections.get(section, []):
                values = {k: v for k, v in record.items() if k != '_key'}
                for key in svc.REFS:
                    if isinstance(values.get(key), str) and values[key].startswith('@'):
                        target = values[key][1:]
                        if target not in local_ids:
                            raise HTTPException(422, f'{section}: related record {target} must be added first')
                        values[key] = local_ids[target]
                row = await svc.section_create(session, actor, student, section, values, request)
                if record.get('_key'):
                    if record['_key'] in local_ids:
                        raise HTTPException(422, 'Duplicate linked record key')
                    local_ids[record['_key']] = row.id
        from .intake_attachments import publish,cleanup
        staged_paths=await publish(session,actor,draft,student,local_ids,request,created_paths)
        draft.student_id = student.id
        await svc.academic_summary(session, actor, student.id, persist=True)
        # Do not retain a second copy of identity/family data after publishing.
        draft.payload = {'master': {}, 'sections': {}}
        draft.record_version += 1
        await session.commit()
        for path in staged_paths:await cleanup(path)
        return {'student_id': student.id, 'record_version': student.record_version, 'record_ids': local_ids}
    except BaseException as error:
        await session.rollback()
        from .intake_attachments import cleanup
        for path in created_paths:await cleanup(path)
        if isinstance(error,IntegrityError):raise HTTPException(409, 'Duplicate student identifier or linked academic record') from error
        raise

# Server-side search: no personal identity numbers or family information in results.
FILTERS = {
    **{key: ('master', key, 'eq') for key in ['department_id','course_id','campus_id','specialization_id','gender','nationality',
        'admission_year','expected_graduation_year','current_year','current_semester','accommodation_type','admission_mode','enrollment_status']},
    'batch_id': ('master','batch_id','eq'), 'status': ('master','status','eq'),
    'verification': ('master','profile_verification_status','eq'), 'branch': ('master','branch','contains'),
    'city': ('addresses','city','contains'), 'district': ('addresses','district','contains'), 'state': ('addresses','state','contains'), 'country': ('addresses','country','eq'),
    'skill': ('skills','name','contains'), 'proficiency': ('skills','proficiency','eq'),
    'language': ('languages','language','contains'), 'certification': ('certifications','title','contains'),
    'issuer': ('certifications','issuer','contains'), 'project_technology': ('projects','technologies','contains'),
    'internship_employer': ('internships','employer','contains'),
    'preferred_role': ('placement-preferences','preferred_roles','contains'),
    'preferred_location': ('placement-preferences','preferred_locations','contains'),
    'placement_opt_in': ('placement-preferences','placement_opt_in','eq'),
    'relocation_willing': ('placement-preferences','relocation_willing','eq'),
    'work_arrangement': ('placement-preferences','work_arrangement','eq'),
    'qualification_type': ('qualifications','qualification_type','eq'),
    'min_percentage': ('qualifications','percentage','min'),
    'min_cgpa': ('summary','cgpa','min'), 'max_backlogs': ('summary','active_backlogs','max'),
    **{f'{bound}_{kind}_percentage': (f'qualifications:{kind}', 'percentage', operation)
       for kind in ['class10','class12','diploma'] for bound,operation in [('min','min'),('max','max')]},
    'min_current_cgpa': ('summary','cgpa','min'), 'max_current_cgpa': ('summary','cgpa','max'),
    'min_current_percentage': ('summary','percentage','min'), 'max_current_percentage': ('summary','percentage','max'),
}

@router.get('/search-filters')
async def search_filters(actor=Depends(require('students.read'))):
    return {'filters': list(FILTERS)}

@router.get('/search')
async def search(request: Request, q: str = Query('', max_length=200), page: int = Query(1, ge=1),
        size: int = Query(20, ge=1, le=100), sort: str = 'full_name', actor=Depends(require('students.read')), session=Depends(db)):
    unknown = set(request.query_params) - set(FILTERS) - {'q','page','size','sort','academic_filters'}
    if unknown:
        raise HTTPException(422, 'Unknown search filter')
    query = select(Student).where(Student.institution_id == actor.institution_id)
    if request.query_params.get('status') != 'archived':
        query = query.where(Student.archived_at.is_(None))
    if q:
        query = query.where(or_(*[getattr(Student,k).ilike('%'+q+'%') for k in ['full_name','roll_number','registration_number','student_code']]))
    grouped = {}
    latest_degree = aliased(Degree)
    current_degree_id = select(latest_degree.id).where(latest_degree.student_id == Student.id,
        latest_degree.institution_id == actor.institution_id, latest_degree.archived_at.is_(None)).order_by(
        latest_degree.created_at.desc(), latest_degree.id.desc()).limit(1).correlate(Student).scalar_subquery()
    latest_cgpa = select(Semester.cgpa).where(Semester.degree_enrollment_id == AcademicSummary.degree_enrollment_id,
        Semester.institution_id == actor.institution_id, Semester.archived_at.is_(None)).order_by(Semester.number.desc()).limit(1).correlate(AcademicSummary).scalar_subquery()
    current_cgpa = func.coalesce(AcademicSummary.cgpa, latest_cgpa)
    qualification_scheme = aliased(GradingScheme)
    qualification_model = REGISTRY['qualifications']
    qualification_percentage = func.coalesce(qualification_model.percentage,
        qualification_model.cgpa * qualification_scheme.percentage_multiplier + qualification_scheme.percentage_offset)
    for key, (section, column, operation) in FILTERS.items():
        value = request.query_params.get(key)
        if value is None or value == '':
            continue
        model = Student if section == 'master' else AcademicSummary if section == 'summary' else REGISTRY[section.split(':')[0]]
        field = current_cgpa if section == 'summary' and column == 'cgpa' else current_cgpa * GradingScheme.percentage_multiplier + GradingScheme.percentage_offset if section == 'summary' and column == 'percentage' else qualification_percentage if section.startswith('qualifications') and column == 'percentage' else getattr(model, column)
        try:
            if column.endswith('_id'):
                value = str(UUID(value))
            elif field.type.python_type == bool:
                if value not in {'true','false'}: raise ValueError()
                value = value == 'true'
            elif field.type.python_type in {int}:
                value = int(value)
                if value < 0: raise ValueError()
            elif operation in {'min','max'}:
                from decimal import Decimal
                value = Decimal(value)
                if not value.is_finite() or value < 0: raise ValueError()
        except (ValueError, ArithmeticError):
            raise HTTPException(422, f'Invalid {key}')
        condition = field.ilike('%'+value+'%') if operation == 'contains' else field >= value if operation == 'min' else field <= value if operation == 'max' else func.lower(field) == value.lower() if field.type.python_type == str else field == value
        if section == 'master': query = query.where(condition)
        else: grouped.setdefault(section, (model, []))[1].append(condition)
    for section, (model, conditions) in grouped.items():
        related = select(model.id).where(model.student_id == Student.id, model.institution_id == actor.institution_id,
            model.archived_at.is_(None), *conditions)
        if section.startswith('qualifications:'):
            kind = section.split(':')[1]
            kinds = ['class12','intermediate'] if kind == 'class12' else [kind]
            latest_qualification = aliased(qualification_model)
            latest_id = select(latest_qualification.id).where(latest_qualification.student_id == Student.id,
                latest_qualification.institution_id == actor.institution_id, latest_qualification.archived_at.is_(None),
                latest_qualification.qualification_type.in_(kinds)).order_by(latest_qualification.passing_year.desc().nullslast(),
                latest_qualification.created_at.desc(), latest_qualification.id.desc()).limit(1).correlate(Student).scalar_subquery()
            related = related.where(model.qualification_type.in_(kinds), model.id == latest_id)
        if section.startswith('qualifications'):
            related = related.outerjoin(qualification_scheme, qualification_scheme.id == model.grading_scheme_id)
        if section == 'summary':
            related = related.join(Degree, Degree.id == model.degree_enrollment_id).join(GradingScheme, GradingScheme.id == Degree.grading_scheme_id).where(
                Degree.id == current_degree_id, Degree.institution_id == actor.institution_id, GradingScheme.institution_id == actor.institution_id)
        query = query.where(related.exists())
    if sort.lstrip('-') not in {'full_name','roll_number','student_code','created_at'}:
        raise HTTPException(422, 'Invalid sort')
    from .academic_filters import internal_columns, compile_expression
    academic=await compile_expression(session,actor,request.query_params.get('academic_filters'),internal_columns(Student.id,actor.institution_id))
    if academic is not None:query=query.where(academic)
    total = await session.scalar(select(func.count()).select_from(query.subquery()))
    order = getattr(Student, sort.lstrip('-'))
    rows = (await session.scalars(query.order_by(order.desc() if sort.startswith('-') else order, Student.id).offset((page-1)*size).limit(size))).all()
    keys = ['id','full_name','student_code','roll_number','department_id','course_id','batch_id','gender','current_semester','expected_graduation_year','status']
    academic_values = {r.id: {} for r in rows}
    if rows:
        ids = list(academic_values)
        qualifications = (await session.execute(select(qualification_model.student_id, qualification_model.qualification_type,
            qualification_percentage.label('percentage')).outerjoin(qualification_scheme, qualification_scheme.id == qualification_model.grading_scheme_id).where(
            qualification_model.student_id.in_(ids), qualification_model.institution_id == actor.institution_id,
            qualification_model.archived_at.is_(None)).order_by(qualification_model.passing_year.desc().nullslast(),qualification_model.created_at.desc(),qualification_model.id.desc()))).all()
        for owner, kind, value in qualifications:
            name = {'class10':'class10_percentage','class12':'class12_percentage','intermediate':'class12_percentage','diploma':'diploma_percentage'}.get(kind)
            if name and name not in academic_values[owner]:
                academic_values[owner][name] = str(value) if value is not None else None
        current = (await session.execute(select(Student.id, current_cgpa.label('cgpa'),
            (current_cgpa * GradingScheme.percentage_multiplier + GradingScheme.percentage_offset).label('percentage'), GradingScheme.scale).join(
            AcademicSummary, AcademicSummary.student_id == Student.id).join(Degree, Degree.id == AcademicSummary.degree_enrollment_id).join(
            GradingScheme, GradingScheme.id == Degree.grading_scheme_id).where(Student.id.in_(ids), Student.institution_id == actor.institution_id,
            AcademicSummary.institution_id == actor.institution_id, Degree.id == current_degree_id))).all()
        for owner, cgpa, percentage, scale in current:
            academic_values[owner].update(current_cgpa=str(cgpa) if cgpa is not None else None,
                current_percentage=str(percentage) if percentage is not None else None, current_scale=str(scale))
    return {'items': [{**{k: getattr(r,k) for k in keys}, 'academics': academic_values[r.id]} for r in rows], 'total': total, 'page': page}
