"""Consistent primary contact details for directory and recruitment lists."""
from sqlalchemy import select, func
from ..models import Student, SECTION_MODELS


def contact_column(student_id, institution, kind, include_confidential=False):
    contacts = SECTION_MODELS['contacts']
    return select(contacts.value).where(
        contacts.student_id == student_id, contacts.institution_id == institution,
        contacts.archived_at.is_(None), contacts.contact_type == kind,
        contacts.value.is_not(None), func.trim(contacts.value) != '',
        *([] if include_confidential else [func.coalesce(contacts.privacy, 'institutional') != 'confidential']),
    ).order_by(contacts.is_primary.desc().nulls_last(), contacts.updated_at.desc(), contacts.id).limit(1).correlate_except(contacts).scalar_subquery()


async def summaries(session, actor, student_ids):
    from . import service as svc
    ids = {str(value) for value in student_ids if value}
    result = {value: {'email': None, 'phone': None} for value in ids}
    if not ids:
        return result
    officer = await svc.is_officer(session, actor)
    roles = set() if officer else await svc.role_names(session, actor)
    rules = [] if officer else await svc.policies(session, actor)
    blocked = {r.field for r in rules if r.section == 'contacts' and
               (r.privacy == 'confidential' or 'student' in roles and r.mask_for_student)}
    if blocked & {'value', 'contact_type', 'privacy', 'is_primary'}:
        return result
    contacts = SECTION_MODELS['contacts']
    rows = (await session.scalars(select(contacts).join(Student, Student.id == contacts.student_id).where(
        contacts.institution_id == actor.institution_id, Student.institution_id == actor.institution_id,
        contacts.student_id.in_(ids), contacts.archived_at.is_(None),
        contacts.contact_type.in_(['email', 'phone']), contacts.value.is_not(None),
        func.trim(contacts.value) != '',
    ).order_by(contacts.is_primary.desc().nulls_last(), contacts.updated_at.desc(), contacts.id))).all()
    private={r.field for r in rules if r.privacy == 'confidential' or 'student' in roles and r.mask_for_student}
    for row in rows:
        if row.contact_type == 'email' and private & {'email','college_email','personal_email'}:
            continue
        if row.contact_type == 'phone' and private & {'phone','contact_number','mobile'}:
            continue
        if not officer and row.privacy == 'confidential':
            continue
        entry = result[row.student_id]
        if entry[row.contact_type] is None:
            entry[row.contact_type] = row.value
    return result


async def enrich(session, actor, items, key='student_id'):
    contacts = await summaries(session, actor, [row.get(key) for row in items])
    return [{**row, **contacts.get(str(row.get(key)), {})} for row in items]
