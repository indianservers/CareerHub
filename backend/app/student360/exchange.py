import csv
import hashlib
import io
import json
import uuid
from datetime import timedelta
from zipfile import ZipFile
from fastapi import APIRouter, Depends, HTTPException, Request, UploadFile, File, Form
from fastapi.responses import StreamingResponse
from openpyxl import Workbook, load_workbook
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from ..core import db
from ..models import Student, Audit, now
from ..security import current, require
from .models import ImportJob
from .schemas import Master, SCHEMAS, REGISTRY
from . import service as svc

router = APIRouter(prefix='/api/v1/students', tags=['Student data exchange'])
SHEETS = {'Student master': 'master', 'Contacts': 'contacts', 'Guardians': 'guardians', 'Class 10': 'qualifications',
 'Class 12': 'qualifications', 'Diploma': 'qualifications', 'Degree': 'degrees', 'Semesters': 'semesters',
 'Subjects': 'subjects', 'Backlogs': 'attempts', 'Skills': 'skills', 'Certifications': 'certifications'}
LINKS = {'degree_key': ('degrees', 'degree_enrollment_id'), 'semester_key': ('semesters', 'semester_id'), 'subject_key': ('subjects', 'subject_id')}
NAMESPACE = uuid.UUID('61d380e3-b35f-4398-b312-3fc3548df48c')


def stable_id(institution, student_code, section, key):
    return str(uuid.uuid5(NAMESPACE, f'{institution}:{student_code}:{section}:{key}'))


def headers(sheet, section):
    if section == 'master':
        return ['student_code', *[key for key in Master.model_fields if key != 'student_code']]
    fields = list(SCHEMAS[section].model_fields)
    for alias, (target_section, target) in LINKS.items():
        if target in fields:
            fields[fields.index(target)] = alias
    return ['student_code', 'record_key', *fields]


def download(content, filename, mime):
    return StreamingResponse(iter([content]), media_type=mime, headers={'Content-Disposition': f'attachment; filename="{filename}"'})


@router.get('/import/template')
async def template(actor=Depends(require('students.write'))):
    book = Workbook()
    book.remove(book.active)
    for sheet, section in SHEETS.items():
        page = book.create_sheet(sheet)
        page.append(headers(sheet, section))
        page.freeze_panes = 'C2'
        for column in page.columns:
            page.column_dimensions[column[0].column_letter].width = 25
    notes = book.create_sheet('Instructions')
    for row in [
        ['Linking', 'Use the same student_code in every sheet. record_key must be stable and unique within a student section.'],
        ['References', 'degree_key / semester_key / subject_key refer to record_key on the corresponding sheet. Other reference fields use institution UUIDs from the schema catalog.'],
        ['Re-import', 'Identical rows are skipped. Changed existing records are reported as errors and never silently overwritten.'],
        ['Backlogs', 'Enter failed and supplementary exam attempts on Backlogs. Attempts are append-only; results derive backlog history.'],
        ['Qualifications', 'Use distinct record_key values for Class 10, Class 12 and Diploma. qualification_type defaults from sheet name.'],
        ['Decimals', 'Use exact decimal strings; leave unknown marks blank. Dates use YYYY-MM-DD.'],
        ['Partial success', 'Default import is all-or-nothing. Explicit partial mode commits valid rows and reports errors.'],
    ]:
        notes.append(row)
    buffer = io.BytesIO(); book.save(buffer)
    return download(buffer.getvalue(), 'student360-template.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')


def parse(content, filename, csv_sheet):
    tables = []
    if not filename.lower().endswith(('.csv', '.xlsx')):
        raise HTTPException(422, 'Choose a CSV or XLSX file')
    if filename.lower().endswith('.xlsx'):
        try:
            with ZipFile(io.BytesIO(content)) as archive:
                if sum(info.file_size for info in archive.infolist()) > 30_000_000:
                    raise ValueError()
            book = load_workbook(io.BytesIO(content), read_only=True, data_only=False)
            for sheet in book:
                if sheet.title not in SHEETS:
                    continue
                values = sheet.iter_rows(values_only=True)
                headings = next(values, ())
                if len(set(k for k in headings if k)) != len([k for k in headings if k]):
                    raise ValueError('Duplicate column headers')
                rows = []
                for number, row in enumerate(values, 2):
                    if number > 5002:
                        raise ValueError('Maximum 5000 rows per sheet')
                    if any(value is not None for value in row):
                        data = {str(key): (value.isoformat() if hasattr(value, 'isoformat') else value) for key, value in zip(headings, row) if key and value not in (None, '')}
                        rows.append((number, data))
                tables.append((sheet.title, rows))
            book.close()
        except Exception as error:
            raise HTTPException(422, 'Invalid workbook or excessive decompressed size')
    else:
        if csv_sheet not in SHEETS:
            raise HTTPException(422, 'Unknown CSV sheet name')
        try:
            reader = csv.DictReader(io.StringIO(content.decode('utf-8-sig')))
            headings = reader.fieldnames or []
            if not headings or any(not heading or not heading.strip() for heading in headings) or len(set(headings)) != len(headings):
                raise ValueError('Duplicate or blank CSV headers')
            rows = list(reader)
            if any(None in row for row in rows):
                raise ValueError('CSV row contains extra columns')
            tables = [(csv_sheet, [(number, {key: value for key, value in row.items() if value not in (None, '')}) for number, row in enumerate(rows, 2)])]
        except Exception:
            raise HTTPException(422, 'Invalid UTF-8 CSV, duplicate headers or extra columns')
    order = {name: index for index, name in enumerate(SHEETS)}
    prepared = []
    for sheet, rows in sorted(tables, key=lambda item: order[item[0]]):
        for number, data in rows:
            prepared.append({'sheet': sheet, 'row': number, 'section': SHEETS[sheet], 'values': data})
    if not 1 <= len(prepared) <= 10000:
        raise HTTPException(422, 'Import must contain 1–10000 linked rows')
    return prepared


async def apply_rows(session, actor, request, rows):
    errors, summary = [], {'created': 0, 'skipped': 0}
    seen = set()
    for source in rows:
        try:
            async with session.begin_nested():
                values = dict(source['values'])
                code = str(values.pop('student_code', '')).strip()
                if not code:
                    raise HTTPException(422, 'student_code is required')
                section = source['section']
                key = str(values.pop('record_key', ''))
                if (section, code, key) in seen:
                    raise HTTPException(422, 'Duplicate stable row key in this workbook')
                seen.add((section, code, key))
                owner = await session.scalar(select(Student).where(Student.institution_id == actor.institution_id, Student.student_code == code))
                if section == 'master':
                    values['student_code'] = code
                    parsed = svc.validate('master', values)
                    if owner:
                        current_values = svc.schema_values('master', owner)
                        if any(str(current_values.get(k) or '') != str(v or '') for k, v in parsed.items()):
                            raise HTTPException(409, 'Student exists with different fields; use versioned editing')
                        summary['skipped'] += 1
                    else:
                        await svc.master_create(session, actor, values, request)
                        summary['created'] += 1
                else:
                    if not owner or not key:
                        raise HTTPException(422, 'A student master row and a stable record_key are required')
                    for alias, (target_section, target_field) in LINKS.items():
                        if alias in values:
                            values[target_field] = stable_id(actor.institution_id, code, target_section, str(values.pop(alias)))
                    if section == 'qualifications':
                        values.setdefault('qualification_type', {'Class 10': 'class10', 'Class 12': 'class12', 'Diploma': 'diploma'}[source['sheet']])
                    parsed = svc.validate(section, values)
                    record_id = stable_id(actor.institution_id, code, section, key)
                    existing = await session.get(REGISTRY[section], record_id)
                    if existing:
                        if any(str(getattr(existing, k) or '') != str(v or '') for k, v in parsed.items()):
                            raise HTTPException(409, 'Record exists with different fields; use versioned editing')
                        summary['skipped'] += 1
                    else:
                        await svc.section_create(session, actor, owner, section, values, request, record_id)
                        summary['created'] += 1
        except (HTTPException, IntegrityError, ValueError, TypeError) as error:
            message = error.detail if isinstance(error, HTTPException) else 'Duplicate identifier, invalid reference or field value'
            errors.append({'sheet': source['sheet'], 'row': source['row'], 'error': message})
    return summary, errors


@router.post('/import/preview')
async def preview(request: Request, file: UploadFile = File(...), partial_success: bool = Form(False), csv_sheet: str = Form('Student master'), actor=Depends(require('students.write')), session=Depends(db)):
    if not await svc.is_officer(session, actor):
        raise HTTPException(403, 'Linked academic imports require officer permission')
    content = await file.read(10_000_001)
    if len(content) > 10_000_000:
        raise HTTPException(413, 'Import limit is 10 MB')
    digest = hashlib.sha256(content + csv_sheet.encode()).hexdigest()
    old = await session.scalar(select(ImportJob).where(ImportJob.institution_id == actor.institution_id, ImportJob.actor_id == actor.id, ImportJob.digest == digest, ImportJob.partial_success == partial_success))
    if old:
        return {k: v for k, v in svc.raw(old).items() if k != 'rows'}
    rows = parse(content, file.filename or 'students.csv', csv_sheet)
    savepoint = await session.begin_nested()
    try:
        summary, errors = await apply_rows(session, actor, request, rows)
    finally:
        await savepoint.rollback()
    job = ImportJob(institution_id=actor.institution_id, actor_id=actor.id, digest=digest, partial_success=partial_success,
        rows=svc.jsonable(rows), errors=svc.jsonable(errors), summary=summary)
    session.add(job)
    await session.commit()
    return {**{k: v for k, v in svc.raw(job).items() if k != 'rows'}, 'preview': rows[:10]}


@router.post('/import/commit')
async def commit(data: dict, request: Request, actor=Depends(require('students.write')), session=Depends(db)):
    if not await svc.is_officer(session, actor):
        raise HTTPException(403, 'Linked academic imports require officer permission')
    job = await svc.get(session, ImportJob, data.get('job_id'), actor, True)
    if job.actor_id != actor.id:
        raise HTTPException(404, 'Import job not found')
    if job.status == 'committed':
        return {k: v for k, v in svc.raw(job).items() if k != 'rows'}
    if job.created_at.replace(tzinfo=__import__('datetime').timezone.utc) < now() - timedelta(days=1):
        raise HTTPException(409, 'Import preview expired. Create a new preview.')
    savepoint = await session.begin_nested()
    summary, errors = await apply_rows(session, actor, request, job.rows)
    if errors and not job.partial_success:
        await savepoint.rollback()
        job.status = 'validation_failed'
        summary['committed_rows'] = 0
    else:
        await savepoint.commit()
        job.status = 'committed'
        summary['committed_rows'] = summary['created']
    job.errors, job.summary = svc.jsonable(errors), summary
    session.add(Audit(institution_id=actor.institution_id, actor_id=actor.id, action='student360.import', entity='student_import_jobs', entity_id=job.id,
        correlation_id=request.state.correlation_id, summary={'status': job.status, **summary, 'errors': len(errors)}))
    await session.commit()
    return {k: v for k, v in svc.raw(job).items() if k != 'rows'}


@router.get('/import/history')
async def import_history(actor=Depends(require('students.write')), session=Depends(db)):
    rows = (await session.scalars(select(ImportJob).where(ImportJob.institution_id == actor.institution_id, ImportJob.actor_id == actor.id).order_by(ImportJob.created_at.desc()).limit(100))).all()
    return {'items': [{k: v for k, v in svc.raw(row).items() if k != 'rows'} for row in rows]}


@router.post('/export')
async def export(data: dict, request: Request, actor=Depends(require('reports.read')), session=Depends(db)):
    chosen = data.get('fields', {'master': ['student_code', 'first_name', 'last_name', 'roll_number', 'university_registration_number', 'expected_graduation_year']})
    if not isinstance(chosen, dict) or not chosen:
        raise HTTPException(422, 'Choose export fields by section')
    for section, fields in chosen.items():
        schema = Master if section == 'master' else SCHEMAS.get(section)
        if not schema or not isinstance(fields, list) or not fields or set(fields) - set(schema.model_fields):
            raise HTTPException(422, 'Unknown export fields')
        if not await svc.is_officer(session, actor) and (section != 'master' or set(fields) & svc.SENSITIVE):
            raise HTTPException(403, 'Export contains fields outside your permissions')
    query = select(Student).where(Student.institution_id == actor.institution_id, Student.status != 'archived')
    if data.get('format', 'xlsx') not in {'xlsx', 'csv'}:
        raise HTTPException(422, 'Export format must be csv or xlsx')
    if data.get('student_codes'):
        codes = data['student_codes']
        if not isinstance(codes, list) or len(codes) > 1000 or any(not isinstance(code, str) for code in codes):
            raise HTTPException(422, 'Supply at most 1000 student codes')
        query = query.where(Student.student_code.in_(codes))
    if data.get('student_ids'):
        query = query.where(Student.id.in_([svc.valid_id(id) for id in data['student_ids']]))
    students = (await session.scalars(query.limit(1001))).all()
    if len(students) > 1000:
        raise HTTPException(422, 'Select at most 1000 students for Student 360 export')
    book = Workbook(); book.remove(book.active)
    csv_output = None
    def safe(value):
        text = '' if value is None else str(value)
        return "'" + text if text.startswith(('=', '+', '-', '@', '\t', '\r')) else text
    for section, fields in chosen.items():
        sheet = book.create_sheet(section[:31])
        sheet.append(['student_code', *[field for field in fields if field != 'student_code']])
        for owner in students:
            rows = [owner] if section == 'master' else (await session.scalars(select(REGISTRY[section]).where(REGISTRY[section].student_id == owner.id, REGISTRY[section].institution_id == actor.institution_id, REGISTRY[section].archived_at.is_(None)))).all()
            for row in rows:
                values = await svc.serialize(session, actor, section, row)
                sheet.append([safe(owner.student_code), *[safe(values.get(field)) for field in fields if field != 'student_code']])
        sheet.freeze_panes = 'B2'; sheet.auto_filter.ref = sheet.dimensions
        if data.get('format') == 'csv':
            if len(chosen) != 1:
                raise HTTPException(422, 'CSV exports support one section at a time')
            output = io.StringIO(); writer = csv.writer(output)
            writer.writerows(sheet.values); csv_output = output.getvalue().encode('utf-8-sig')
    session.add(Audit(institution_id=actor.institution_id, actor_id=actor.id, action='student360.export', entity='students', entity_id=str(uuid.uuid4()),
        correlation_id=request.state.correlation_id, summary={'student_count': len(students), 'fields': chosen, 'generated_at': now().isoformat()}))
    await session.commit()
    if csv_output is not None:
        return download(csv_output, 'student360.csv', 'text/csv')
    buffer = io.BytesIO(); book.save(buffer)
    return download(buffer.getvalue(), 'student360.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
