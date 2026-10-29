"""One-time source refactor retaining endpoint paths with canonical service adapters."""
import ast
from pathlib import Path
from textwrap import dedent
path = Path('backend/app/main.py')
source = path.read_text()
replacements = {
'add_student': '''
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
''',
'edit_student': '''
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
''',
'add_section': '''
from .student360.compatibility import section_values as compat_values
owner = await student_access(session, id, user, True)
if section not in SECTION_MODELS:
    raise HTTPException(404, 'Unknown section')
values = compat_values(section, data.data)
record = await student_service.section_create(session, user, owner, section, values, request)
await session.commit()
return await student_service.serialize(session, user, section, record)
''',
'update_section': '''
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
''',
'upload_document': '''
from .student360.documents import upload
owner = await student_access(session, id, user, True)
return await upload(session, user, owner, file, 'certification_evidence', request)
''',
'download_document': '''
from .student360.documents import download
return await download(id=uuid.UUID(id), request=request, version=None, actor=user, session=session)
''',
}
lines = source.splitlines(keepends=True)
for node in sorted([node for node in ast.walk(ast.parse(source)) if isinstance(node, ast.AsyncFunctionDef) and node.name in replacements], key=lambda node: node.lineno, reverse=True):
    start = node.body[0].lineno-1
    body = ''.join('    '+line+'\n' if line else '\n' for line in dedent(replacements[node.name]).strip().splitlines())
    lines[start:node.end_lineno] = [body]
path.write_text(''.join(lines))
