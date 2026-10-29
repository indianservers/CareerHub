"""Translate retained Phase 1 request shapes into the canonical typed service."""
from fastapi import HTTPException
from . import service as svc

ALIASES = {
 'contacts': {'mobile': 'value', 'college_email': 'value', 'personal_email': 'value', 'alternate_mobile': 'value'},
 'guardians': {'mobile': 'phone', 'full_name': 'name'}, 'addresses': {'type': 'address_type', 'address': 'line1'},
 'qualifications': {'level': 'qualification_type', 'institution': 'institution_name', 'board': 'board_or_university', 'marks': 'marks_obtained', 'result': 'result_status'},
 'projects': {'repository': 'repository_url', 'demo': 'demo_url'}, 'internships': {'company': 'employer', 'role': 'position'},
}


def section_values(section, original):
    if set(original) & {'verification', 'verified', 'student_id', 'institution_id', 'storage_key', 'verified_by', 'verified_at'}:
        raise HTTPException(422, 'Protected fields cannot be submitted')
    values = {ALIASES.get(section, {}).get(key, key): value for key, value in original.items() if value not in (None, '')}
    if section == 'skills':
        values.setdefault('proficiency', 'beginner')
        values.pop('experience', None)
    if section == 'contacts':
        values.setdefault('contact_type', 'phone' if any(key in original for key in ['mobile', 'alternate_mobile']) else 'email')
    if section == 'qualifications':
        values['qualification_type'] = {'10th': 'class10', '12th': 'class12'}.get(values.get('qualification_type'), values.get('qualification_type'))
    return values


def legacy_version(request):
    value = request.headers.get('if-match')
    if value is None:
        raise HTTPException(428, 'Include If-Match with the record version or use /api/v1')
    try:
        return int(value.strip('"'))
    except ValueError:
        raise HTTPException(422, 'Invalid If-Match version')
