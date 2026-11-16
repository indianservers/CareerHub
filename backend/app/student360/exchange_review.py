"""Explicit, version-checked reconciliation for linked Student 360 workbooks."""
from sqlalchemy import select, or_, func, String
from sqlalchemy.exc import IntegrityError
from fastapi import HTTPException
from decimal import Decimal, InvalidOperation
from ..models import Student
from .schemas import REGISTRY, SCHEMAS, Master
from pydantic import TypeAdapter
from uuid import UUID
from . import service as svc

NATURAL = {
    'contacts': ['contact_type', 'label'], 'guardians': ['relationship'], 'addresses': ['address_type'],
    'qualifications': ['qualification_type'], 'degrees': ['university', 'start_year'],
    'semesters': ['degree_enrollment_id', 'number'], 'subjects': ['semester_id', 'subject_code'],
    'attempts': ['subject_id', 'attempt_number'], 'skills': ['name'], 'languages': ['language'],
    'certifications': ['title', 'issuer'], 'projects': ['title'], 'internships': ['employer', 'position', 'start_date'],
    'work-experience': ['employer', 'position', 'start_date'], 'training': ['title', 'provider'],
    'achievements': ['title'], 'extracurricular-activities': ['title'], 'academic-gaps': ['start_date', 'end_date'],
    'emergency-contacts': ['relationship', 'name'], 'project-members': ['project_id', 'member_name'],
    'identity-details': [], 'placement-preferences': [], 'profile-consent': [],
}

def comparable(value):
    if value is None or value == '': return ''
    if isinstance(value, bool): return str(value).lower()
    if isinstance(value, (int, float, Decimal)): return str(Decimal(str(value)).normalize())
    return str(value).strip()

def display(field, value):
    if field == 'aadhaar_number' and value:
        return 'XXXX XXXX ' + str(value)[-4:]
    return svc.jsonable(value)

async def candidates(session, actor, code, values, extras):
    checks = [func.lower(Student.student_code) == code.lower()]
    for public, column in [('roll_number', Student.roll_number), ('university_registration_number', Student.registration_number), ('admission_number', Student.admission_number)]:
        if values.get(public): checks.append(func.lower(column) == str(values[public]).lower())
    contacts = REGISTRY['contacts']
    for value in extras.get('emails', []):
        checks.append(Student.id.in_(select(contacts.student_id).where(contacts.institution_id == actor.institution_id,
            contacts.archived_at.is_(None), contacts.contact_type == 'email', func.lower(contacts.value) == value.lower())))
    identity = REGISTRY['identity-details']
    if extras.get('aadhaar'):
        checks.append(Student.id.in_(select(identity.student_id).where(identity.institution_id == actor.institution_id,
            identity.archived_at.is_(None), identity.aadhaar_number == extras['aadhaar'])))
    return list((await session.scalars(select(Student).where(Student.institution_id == actor.institution_id, or_(*checks)).with_for_update())).all())

async def apply_reviewed_rows(session, actor, request, rows, decisions=None, expected=None):
    from .exchange import stable_id, LINKS
    decisions = decisions or {}
    summary = {'created': 0, 'updated': 0, 'skipped': 0, 'conflicts': [], 'versions': {}, 'preview_rows': []}
    errors, seen, owners, linked, skipped = [], set(), {}, {}, set()
    academic_owners={}
    extras = {}
    for source in rows:
        code = str(source['values'].get('student_code', '')).strip()
        item = extras.setdefault(code, {'emails': []})
        values = source['values']
        if source['section'] == 'contacts' and values.get('contact_type') == 'email' and values.get('value'):
            item['emails'].append(str(values['value']))
        if source['section'] == 'identity-details' and values.get('aadhaar_number'):
            item['aadhaar'] = str(values['aadhaar_number'])
    workbook_identifiers, duplicate_rows = {}, set()
    for source in rows:
        if source['section'] != 'master': continue
        values = source['values']; code = str(values.get('student_code', '')).strip()
        identifiers = [(key, str(values[key]).strip().casefold()) for key in ['roll_number', 'university_registration_number', 'admission_number'] if values.get(key)]
        identifiers += [('email', email.strip().casefold()) for email in extras.get(code, {}).get('emails', [])]
        if extras.get(code, {}).get('aadhaar'): identifiers.append(('aadhaar', extras[code]['aadhaar']))
        for identifier in identifiers:
            if identifier in workbook_identifiers and workbook_identifiers[identifier] != code:
                duplicate_rows.add((source['sheet'], source['row']))
            workbook_identifiers[identifier] = code
    async def version(section, row):
        key = section + ':' + row.id
        value = row.record_version or 1
        if expected is not None and expected.get(key) != value:
            raise HTTPException(409, 'A matching record changed after preview. Upload or review the file again.')
        summary['versions'][key] = value
    for source in rows:
        code = str(source['values'].get('student_code', '')).strip()
        section, row_key = source['section'], f"{source['sheet']}:{source['row']}"
        try:
            async with session.begin_nested():
                if (source['sheet'], source['row']) in duplicate_rows:
                    skipped.add(code)
                    raise HTTPException(422, 'Identifiers repeat under different student codes in this workbook. Combine the duplicate student rows before importing')
                values = dict(source['values']); values.pop('student_code', None)
                for field in ['aadhaar_number', 'apaar_id', 'abc_id', 'roll_number', 'university_registration_number', 'admission_number', 'phone', 'alternate_phone', 'postal_code']:
                    if isinstance(values.get(field), (int, float)):
                        if isinstance(values[field], float) and not values[field].is_integer(): raise HTTPException(422, f'{field} must be stored as text')
                        values[field] = str(int(values[field]))
                key = str(values.pop('record_key', '')).strip()
                from ..import_templates import structured_values
                values=structured_values(values,Master if section=='master' else SCHEMAS[section])
                if not code: raise HTTPException(422, 'student_code is required')
                if section == 'qualifications':
                    values.setdefault('qualification_type', {'Class 10': 'class10', 'Class 12': 'class12', 'Diploma': 'diploma'}.get(source['sheet'], 'other'))
                scoped_key = f"{values['qualification_type']}:{key}" if section == 'qualifications' else key
                identity = (section, code.casefold(), scoped_key)
                if identity in seen: raise HTTPException(422, 'Duplicate student/record key in this workbook; combine those rows first')
                seen.add(identity)
                decision = decisions.get(row_key, {})
                action = decision.get('action')
                if action and action not in {'skip', 'fill_empty', 'overwrite'}: raise HTTPException(422, 'Choose skip, fill empty fields or replace supplied values')
                if code in skipped or action == 'skip':
                    if section == 'master': skipped.add(code)
                    summary['skipped'] += 1; continue
                for field in ['campus_id', 'department_id', 'course_id', 'academic_batch_id', 'specialization_id', 'grading_scheme_id', 'skill_catalog_id']:
                    if values.get(field):
                        try:
                            __import__('uuid').UUID(str(values[field]))
                        except ValueError:
                            model = svc.REFS[field]
                            if not hasattr(model, 'name'): raise HTTPException(422, f'Use the catalog ID for {field}')
                            found = list((await session.scalars(select(model.id).where(model.institution_id == actor.institution_id,
                                func.lower(model.name) == str(values[field]).lower()))).all())
                            if len(found) != 1: raise HTTPException(422, f'{field}: name must match exactly one college catalog entry; use its ID if ambiguous')
                            values[field] = found[0]
                owner = owners.get(code)
                existing = None
                if section == 'master':
                    matches = await candidates(session, actor, code, values, extras.get(code, {}))
                    if matches:
                        target = decision.get('target_id')
                        if target and target not in {r.id for r in matches}: raise HTTPException(422, 'Merge target must be a matching student in this college')
                        existing = next((r for r in matches if r.id == target), matches[0] if len(matches) == 1 else None)
                        if existing is None:
                            summary['conflicts'].append({'key': row_key, 'sheet': source['sheet'], 'row': source['row'], 'student_code': code,
                                'message': 'Identifiers match different students. Select a target or skip this student.',
                                'candidates': [{'id': r.id, 'student_code': r.student_code, 'name': r.full_name} for r in matches], 'fields': []})
                            skipped.add(code); continue
                        if existing.status == 'archived': raise HTTPException(409, 'Matching student is archived; restore the profile before importing')
                        owner = existing; owners[code] = owner
                        # A matching roll/email is an alias, not authorization to rename the student ID.
                        values['student_code'] = existing.student_code
                    else: values['student_code'] = code
                else:
                    if owner is None:
                        owner = await session.scalar(select(Student).where(Student.institution_id == actor.institution_id, Student.student_code == code).with_for_update())
                    if not owner or not key: raise HTTPException(422, 'Enter an existing student_code or add a master row, and provide a stable record_key')
                    if owner.status == 'archived': raise HTTPException(409, 'Student is archived')
                    for alias, (target_section, target_field) in LINKS.items():
                        if alias in values:
                            reference = str(values.pop(alias))
                            values[target_field] = linked.get((code, target_section, reference), stable_id(actor.institution_id, owner.student_code, target_section, reference))
                    model = REGISTRY[section]
                    record_id = stable_id(actor.institution_id, owner.student_code, section, scoped_key)
                    existing = await session.scalar(select(model).where(model.id == record_id, model.institution_id == actor.institution_id, model.student_id == owner.id, model.archived_at.is_(None)).with_for_update())
                    natural = NATURAL.get(section)
                    if section == 'contacts' and not values.get('label'): natural = ['contact_type', 'value']
                    if existing is None and natural is not None and all(values.get(k) is not None for k in natural):
                        conditions = []
                        for k in natural:
                            col = getattr(model, k)
                            value = TypeAdapter(SCHEMAS[section].model_fields[k].annotation).validate_python(values[k])
                            if isinstance(value, UUID): value = str(value)
                            conditions.append(func.lower(col) == str(value).lower() if isinstance(col.type, String) and isinstance(value, str) else col == value)
                        matches = list((await session.scalars(select(model).where(model.institution_id == actor.institution_id, model.student_id == owner.id,
                            model.archived_at.is_(None), *conditions).with_for_update())).all())
                        if len(matches) > 1: raise HTTPException(409, 'Multiple related records match. Resolve them in Student 360 before importing')
                        existing = matches[0] if matches else None
                if existing:
                    await version(section, existing)
                    if section != 'master': linked[(code, section, key)] = existing.id
                    current = svc.schema_values(section, existing)
                    if section == 'qualifications' and 'percentage' not in values and {'marks_obtained','maximum_marks'} & values.keys():
                        obtained = values.get('marks_obtained', current.get('marks_obtained'))
                        maximum = values.get('maximum_marks', current.get('maximum_marks'))
                        if obtained is not None and maximum is not None and Decimal(str(maximum)) > 0:
                            values['percentage'] = (Decimal(str(obtained)) / Decimal(str(maximum)) * 100).quantize(Decimal('0.001'))
                    parsed = svc.validate(section, values, True, current)
                    changes = {k: v for k, v in parsed.items() if comparable(current.get(k)) != comparable(v)}
                    if changes and not action:
                        summary['conflicts'].append({'key': row_key, 'sheet': source['sheet'], 'row': source['row'], 'student_code': code,
                            'target_id': existing.id, 'message': 'Matching record has different supplied values.', 'immutable': section == 'attempts',
                            'fields': [{'field': k, 'existing': display(k, current.get(k)), 'incoming': display(k, v)} for k, v in changes.items()]})
                        continue
                    if action == 'fill_empty': changes = {k: v for k, v in changes.items() if current.get(k) is None or current.get(k) == ''}
                    if changes:
                        if section == 'attempts': raise HTTPException(409, 'Exam attempts are append-only. Skip this row or add a new supplementary/revaluation attempt')
                        if section == 'master': await svc.master_patch(session, actor, existing, changes, existing.record_version or 1, request)
                        else: await svc.section_patch(session, actor, owner, section, existing, changes, existing.record_version or 1, request)
                        await session.flush(); summary['updated'] += 1
                    else: summary['skipped'] += 1
                else:
                    if section == 'master': owners[code] = await svc.master_create(session, actor, values, request)
                    else:
                        new = await svc.section_create(session, actor, owner, section, values, request, record_id)
                        linked[(code, section, key)] = new.id
                    summary['created'] += 1
                if section in {'degrees','semesters','subjects','attempts'}:
                    academic_owners[owner.id]=owner
                if len(summary['preview_rows']) < 30:
                    summary['preview_rows'].append({'sheet': source['sheet'], 'row': source['row'], 'student_code': code,
                        'values': {k: display(k, v) for k, v in values.items()}})
        except (HTTPException, IntegrityError, ValueError, TypeError, InvalidOperation) as error:
            errors.append({'sheet': source['sheet'], 'row': source['row'], 'error': error.detail if isinstance(error, HTTPException) else 'Duplicate identifier, invalid reference or field value'})
    for owner in academic_owners.values():
        await svc.academic_summary(session,actor,owner.id,persist=True)
    return summary, errors
