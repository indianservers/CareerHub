from ..storage.service import generated as storage_generated
from typing import Literal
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
 'Subjects': 'subjects', 'Backlogs': 'attempts', 'Skills': 'skills', 'Certifications': 'certifications', 'Addresses': 'addresses', 'Emergency contacts': 'emergency-contacts',
 'Identity': 'identity-details', 'Academic gaps': 'academic-gaps', 'Languages': 'languages', 'Training': 'training',
 'Achievements': 'achievements', 'Activities': 'extracurricular-activities', 'Projects': 'projects',
 'Project members': 'project-members', 'Internships': 'internships', 'Work experience': 'work-experience',
 'Placement preferences': 'placement-preferences', 'Consent': 'profile-consent'}
LINKS = {'degree_key': ('degrees', 'degree_enrollment_id'), 'semester_key': ('semesters', 'semester_id'), 'subject_key': ('subjects', 'subject_id'), 'project_key': ('projects', 'project_id')}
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
async def template(format:Literal['xlsx','csv']='xlsx',sheet:str='Student master',purpose:str='Complete profiles',actor=Depends(require('students.write')), session=Depends(db)):
    if not await svc.is_officer(session, actor): raise HTTPException(403, 'Student import requires officer permission')
    from ..import_templates import template_response,field_guide,style_sheet
    if sheet not in SHEETS:raise HTTPException(422,'Choose a sheet from the Student 360 template')
    if format=='csv':return template_response('student360-'+sheet.lower().replace(' ','-'),headers(sheet,SHEETS[sheet]),'csv')
    from openpyxl.styles import Font, PatternFill
    book=Workbook();book.remove(book.active)
    guide=book.create_sheet('Field guide')
    guide.append(['Sheet','Column','Requirement','Format','Guidance'])
    selected_sheets = SHEETS if purpose == 'Complete profiles' else {title: section for title, section in SHEETS.items() if title == ('Student master' if purpose == 'Add students' else 'Contacts' if purpose == 'Update contacts' else sheet)}
    for title,section in selected_sheets.items():
        page=book.create_sheet(title);columns=headers(title,section);page.append(columns);style_sheet(page)
        model=Master if section=='master' else SCHEMAS[section]
        spec={row[0]:row[1:] for row in field_guide(model)}
        for column in columns:
            actual=LINKS[column][1] if column in LINKS else column
            detail=spec.get(actual,['Required','text','Use the same student_code on all linked sheets.'] if column=='student_code' else ['Required','text','Unique record key within this sheet and student.'])
            if column=='student_code':detail=['Required','text','Use the same student_code across linked sheets.']
            if section=='qualifications' and column=='qualification_type':detail=['Optional','text','Defaults to '+{'Class 10':'class10','Class 12':'class12','Diploma':'diploma'}[title]+'. Leave blank to use this sheet\'s qualification type.']
            if section=='qualifications' and column=='percentage':detail=['Optional','number','Enter 0–100 (for example 90 for 90%). Alternatively enter marks_obtained and maximum_marks to calculate it.']
            if section=='attempts' and column=='exam_type':detail=['Optional','text','regular, supplementary, revaluation or improvement. Defaults to regular. Backlogs holds all subject exam attempts, including passed regular exams.']
            if section=='attempts' and column=='attempt_number':detail=['Required','integer','Start at 1 for each subject and enter attempts in sequence, oldest first. Continue the sequence when adding exams to existing results.']
            if section=='attempts' and column=='result_status':detail=['Required','text','passed, failed, absent or withheld. Failed attempts require zero grade_points.']
            if section=='attempts' and column in {'internal_marks','external_marks'}:detail=['Required','number','Enter actual marks, from zero up to the matching maximum on the Subjects sheet.']
            if section=='attempts' and column=='grade_points':detail=['Required','number','Enter points within the degree grading scheme scale. Failed attempts must use zero.']
            if column in LINKS:detail=[detail[0],'Linked record key',f'Use the record_key from the {LINKS[column][0]} sheet for the same student.']
            guide.append([title,column,*detail])
    style_sheet(guide);guide.column_dimensions['E'].width=100
    instructions=book.create_sheet('Instructions');instructions.append(['Student 360 import instructions'])
    for text in ['For new students fill Student master first. For existing students fill only the relevant detail sheets using their existing student_code. Keep sheet names and headers unchanged.',
                 'Use the same student_code across linked sheets. Give detail rows unique record_key values.',
                 'degree_key, semester_key, subject_key and project_key link to record_key on their parent sheet.',
                 'Semester results: fill Degree, Semesters, Subjects and Backlogs. Backlogs contains all exam attempts, including regular passed results. Use unique subject record keys across semesters even when subject codes repeat.',
                 'Enter exam attempts for each subject in increasing attempt_number and exam_date order. Existing attempts cannot be overwritten; add a supplementary, revaluation or improvement attempt. SGPA/CGPA are calculated from subject credits and results using the grading scheme.',
                 'Use the Catalog sheet for existing institution record IDs. Optional cells may remain empty.',
                 'Dates: YYYY-MM-DD; booleans: true/false; list/object cells: JSON. Paste values only, never formulas.',
                 'Maximum 5000 rows per sheet and 10000 linked rows in total. Upload, review errors and matching decisions, then confirm.']:
        instructions.append([text])
    style_sheet(instructions);instructions.column_dimensions['A'].width=110
    first_data_sheet=next(iter(selected_sheets))
    book.move_sheet(book[first_data_sheet],-book.sheetnames.index(first_data_sheet))
    book.active=0
    catalog = book.create_sheet('Catalog')
    catalog.append(['Field', 'Name', 'ID'])
    for field in ['campus_id', 'department_id', 'course_id', 'academic_batch_id', 'specialization_id', 'grading_scheme_id', 'skill_catalog_id']:
        model = svc.REFS[field]
        records = (await session.scalars(select(model).where(model.institution_id == actor.institution_id).limit(1000))).all()
        for row in records:
            label=getattr(row,'name',None)
            if isinstance(label,str) and label.lstrip().startswith(('=','+','-','@')):label="'"+label
            catalog.append([field,label,row.id])
    catalog.freeze_panes = 'A2'; catalog.auto_filter.ref = catalog.dimensions
    for cell in catalog[1]: cell.font = Font(color='FFFFFF', bold=True); cell.fill = PatternFill('solid', fgColor='153453')
    for key, width in [('A',30),('B',50),('C',42)]: catalog.column_dimensions[key].width = width
    buffer = io.BytesIO(); book.save(buffer)
    return download(buffer.getvalue(), 'student360-template.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')


def parse(content, filename, csv_sheet, sheet_aliases=None, column_mapping=None, keep_empty=False):
    sheet_map = {**SHEETS, **(sheet_aliases or {})}
    tables = []
    if not filename.lower().endswith(('.csv', '.xlsx')):
        raise HTTPException(422, 'Choose a CSV or XLSX file')
    if filename.lower().endswith('.xlsx'):
        from ..private_files import check_workbook_archive
        check_workbook_archive(content)
        try:
            with ZipFile(io.BytesIO(content)) as archive:
                if sum(info.file_size for info in archive.infolist()) > 30_000_000:
                    raise ValueError()
            book = load_workbook(io.BytesIO(content), read_only=True, data_only=False)
            data_sheets=[page for page in book if page.title not in {'Instructions', 'Field guide', 'Catalog'}]
            single_target=csv_sheet if len(data_sheets)==1 and data_sheets[0].title not in sheet_map and csv_sheet in sheet_map else None
            for sheet in book:
                title=single_target if single_target and sheet==data_sheets[0] else sheet.title
                if title not in sheet_map:
                    if sheet.title not in {'Instructions', 'Field guide', 'Catalog'} and any(any(v is not None for v in row) for row in sheet.iter_rows(values_only=True)):
                        raise ValueError('Unrecognized populated sheet: ' + sheet.title)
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
                        if any(isinstance(value, str) and value.startswith('=') for value in row):
                            raise ValueError('Formula cells are not accepted; paste values only')
                        data = {str(key): (value.isoformat() if hasattr(value, 'isoformat') else value) for key, value in zip(headings, row) if key and (keep_empty or value not in (None, ''))}
                        rows.append((number, data))
                tables.append((title, rows))
            book.close()
        except Exception as error:
            raise HTTPException(422, str(error) if isinstance(error, ValueError) and str(error) else 'Invalid workbook or excessive decompressed size')
    else:
        if csv_sheet not in sheet_map:
            raise HTTPException(422, 'Unknown CSV sheet name')
        try:
            reader = csv.DictReader(io.StringIO(content.decode('utf-8-sig')))
            headings = reader.fieldnames or []
            if not headings or any(not heading or not heading.strip() for heading in headings) or len(set(headings)) != len(headings):
                raise ValueError('Duplicate or blank CSV headers')
            rows = list(reader)
            if any(None in row for row in rows):
                raise ValueError('CSV row contains extra columns')
            tables = [(csv_sheet, [(number, {key: value for key, value in row.items() if keep_empty or value not in (None, '')}) for number, row in enumerate(rows, 2)])]
        except Exception:
            raise HTTPException(422, 'Invalid UTF-8 CSV, duplicate headers or extra columns')
    order = {name: index for index, name in enumerate(sheet_map)}
    prepared = []
    for sheet, rows in sorted(tables, key=lambda item: order[item[0]]):
        for number, data in rows:
            prepared.append({'sheet': sheet, 'row': number, 'section': sheet_map[sheet], 'values': data})
    if not 1 <= len(prepared) <= 10000:
        raise HTTPException(422, 'Import must contain 1–10000 linked rows')
    if column_mapping:
        for title,mapping in column_mapping.items():
            if title not in sheet_map:raise HTTPException(422,'Unknown mapped sheet')
            targets=[target for target in mapping.values() if target!='__skip__']
            if len(targets)!=len(set(targets)):raise HTTPException(422,'Map each target column only once')
            if set(targets)-set(headers(title,sheet_map[title])):raise HTTPException(422,'Unknown mapped target column')
        for row in prepared:
            mapping = column_mapping.get(row['sheet'], {})
            permitted = set(headers(row['sheet'], row['section']))
            values = {}
            for source, value in row['values'].items():
                target = mapping.get(source, source)
                if target == '__skip__': continue
                if target not in permitted: raise HTTPException(422, f'Unknown target column: {target}')
                if target in values: raise HTTPException(422, f'Multiple columns map to {target}')
                values[target] = value
            row['values'] = values
    return prepared


@router.post('/import/columns')
async def import_columns(file:UploadFile=File(...),csv_sheet:str=Form('Student master'),actor=Depends(require('students.write')),session=Depends(db)):
    if not await svc.is_officer(session,actor):raise HTTPException(403,'Student import requires officer permission')
    content=await file.read(10_000_001)
    if len(content)>10_000_000:raise HTTPException(413,'Import limit is 10 MB')
    rows=parse(content,file.filename or 'students.csv',csv_sheet,keep_empty=True)
    aliases={'registerno':'roll_number','rollno':'roll_number','rollnumber':'roll_number','studentid':'student_code','firstname':'first_name','lastname':'last_name','registrationnumber':'university_registration_number'}
    def normalized(value):return ''.join(c for c in value.lower() if c.isalnum())
    sheets=[]
    for title in dict.fromkeys(row['sheet'] for row in rows):
        subset=[row for row in rows if row['sheet']==title]
        allowed=headers(title,subset[0]['section'])
        lookup={normalized(key):key for key in allowed}
        source=list(dict.fromkeys(key for row in subset for key in row['values']))
        suggestions={key:lookup.get(normalized(key),aliases.get(normalized(key),'__skip__')) for key in source}
        suggestions={key:value if value in allowed else '__skip__' for key,value in suggestions.items()}
        required=['student_code', *(['record_key'] if subset[0]['section']!='master' else [])]
        sheets.append({'sheet':title,'required':required,'columns':source,'allowed':allowed,'suggestions':suggestions,'sample':{key:('Masked' if title=='Identity' or 'aadhaar' in normalized(key) else value) for key,value in subset[0]['values'].items()}})
    return {'sheets':sheets}


def public_job(job):
    value = {k: v for k, v in svc.raw(job).items() if k != 'rows'}
    value['summary'] = {k: v for k, v in (value.get('summary') or {}).items() if k not in {'versions', 'decisions'}}
    return value


async def apply_rows(session, actor, request, rows, decisions=None, expected=None):
    from .exchange_review import apply_reviewed_rows
    return await apply_reviewed_rows(session, actor, request, rows, decisions, expected)


async def assert_versions(session, actor, versions):
    for key, expected_version in versions.items():
        section, record_id = key.split(':', 1)
        model = Student if section == 'master' else REGISTRY[section]
        row = await session.scalar(select(model).where(model.id == record_id, model.institution_id == actor.institution_id).with_for_update())
        if not row or (row.record_version or 1) != expected_version or getattr(row, 'archived_at', None):
            raise HTTPException(409, 'A matching record changed after preview. Upload the workbook again.')


@router.post('/import/preview')
async def preview(request: Request, file: UploadFile = File(...), partial_success: bool = Form(False), csv_sheet: str = Form('Student master'), mapping:str=Form('{}'), actor=Depends(require('students.write')), session=Depends(db)):
    if not await svc.is_officer(session, actor):
        raise HTTPException(403, 'Linked academic imports require officer permission')
    content = await file.read(10_000_001)
    if len(content) > 10_000_000:
        raise HTTPException(413, 'Import limit is 10 MB')
    try:
        column_mapping=json.loads(mapping)
        if not isinstance(column_mapping,dict) or any(not isinstance(v,dict) or any(not isinstance(k,str) or not isinstance(target,str) for k,target in v.items()) for v in column_mapping.values()):raise ValueError()
    except (ValueError,TypeError):raise HTTPException(422,'Invalid column mapping')
    digest = hashlib.sha256(content + csv_sheet.encode() + json.dumps(column_mapping,sort_keys=True).encode()).hexdigest()
    old = await session.scalar(select(ImportJob).where(ImportJob.institution_id == actor.institution_id, ImportJob.actor_id == actor.id, ImportJob.digest == digest, ImportJob.partial_success == partial_success).with_for_update())
    if old and old.status == 'committed':
        return public_job(old)
    rows = parse(content, file.filename or 'students.csv', csv_sheet,column_mapping=column_mapping)
    savepoint = await session.begin_nested()
    try:
        summary, errors = await apply_rows(session, actor, request, rows)
    finally:
        await savepoint.rollback()
    job = old or ImportJob(institution_id=actor.institution_id, actor_id=actor.id, digest=digest, partial_success=partial_success)
    summary['filename']=file.filename or 'students.csv'
    job.rows, job.errors, job.summary = svc.jsonable(rows), svc.jsonable(errors), svc.jsonable(summary)
    job.status, job.created_at = 'preview', now()
    session.add(job)
    await session.commit()
    return public_job(job)


@router.post('/import/review')
async def review(data: dict, request: Request, actor=Depends(require('students.write')), session=Depends(db)):
    if not await svc.is_officer(session, actor):
        raise HTTPException(403, 'Student import merges require officer permission')
    job = await svc.get(session, ImportJob, data.get('job_id'), actor, True)
    if job.actor_id != actor.id: raise HTTPException(404, 'Import job not found')
    if job.status != 'preview': raise HTTPException(409, 'Create a new preview before reviewing this import')
    if job.created_at.replace(tzinfo=__import__('datetime').timezone.utc) < now() - timedelta(days=1):
        raise HTTPException(409, 'Import preview expired. Upload the workbook again.')
    decisions = data.get('decisions', {})
    keys = {f"{row['sheet']}:{row['row']}" for row in job.rows}
    if not isinstance(decisions, dict) or set(decisions) - keys or any(not isinstance(v, dict) or set(v) - {'action', 'target_id'} for v in decisions.values()):
        raise HTTPException(422, 'Invalid duplicate review decisions')
    previous = job.summary
    await assert_versions(session, actor, previous.get('versions', {}))
    savepoint = await session.begin_nested()
    try:
        summary, errors = await apply_rows(session, actor, request, job.rows, decisions)
    finally:
        await savepoint.rollback()
    summary['decisions'] = decisions
    summary['filename'] = previous.get('filename','students.xlsx')
    job.summary, job.errors = svc.jsonable(summary), svc.jsonable(errors)
    await session.commit()
    return public_job(job)


@router.post('/import/commit')
async def commit(data: dict, request: Request, actor=Depends(require('students.write')), session=Depends(db)):
    if not await svc.is_officer(session, actor):
        raise HTTPException(403, 'Linked academic imports require officer permission')
    job = await svc.get(session, ImportJob, data.get('job_id'), actor, True)
    if job.actor_id != actor.id:
        raise HTTPException(404, 'Import job not found')
    if job.status == 'committed':
        return public_job(job)
    if job.created_at.replace(tzinfo=__import__('datetime').timezone.utc) < now() - timedelta(days=1):
        raise HTTPException(409, 'Import preview expired. Create a new preview.')
    await assert_versions(session, actor, job.summary.get('versions', {}))
    savepoint = await session.begin_nested()
    summary, errors = await apply_rows(session, actor, request, job.rows, job.summary.get('decisions'), job.summary.get('versions', {}))
    if summary['conflicts']:
        await savepoint.rollback()
        raise HTTPException(409, 'Review every duplicate conflict before committing; no rows were saved')
    if errors and not job.partial_success:
        await savepoint.rollback()
        job.status = 'validation_failed'
        summary['committed_rows'] = 0
    else:
        await savepoint.commit()
        job.status = 'committed'
        summary['committed_rows'] = summary['created'] + summary['updated']
    summary['filename']=job.summary.get('filename','students.xlsx')
    job.errors, job.summary = svc.jsonable(errors), summary
    session.add(Audit(institution_id=actor.institution_id, actor_id=actor.id, action='student360.import', entity='student_import_jobs', entity_id=job.id,
        correlation_id=request.state.correlation_id, summary={'status': job.status, **{key: summary[key] for key in ['created', 'updated', 'skipped', 'committed_rows']}, 'errors': len(errors)}))
    await session.commit()
    return public_job(job)


@router.get('/import/history')
async def import_history(actor=Depends(require('students.write')), session=Depends(db)):
    rows = (await session.scalars(select(ImportJob).where(ImportJob.institution_id == actor.institution_id, ImportJob.actor_id == actor.id).order_by(ImportJob.created_at.desc()).limit(100))).all()
    return {'items': [public_job(row) for row in rows]}


@router.get('/import/{id}/failed-rows')
async def failed_import_rows(id:str,actor=Depends(require('students.write')),session=Depends(db)):
    if not await svc.is_officer(session,actor):raise HTTPException(403,'Student import requires officer permission')
    job=await svc.get(session,ImportJob,id,actor)
    if job.actor_id!=actor.id:raise HTTPException(404,'Import job not found')
    failed={(row['sheet'],row['row']) for row in job.errors}
    if not failed:raise HTTPException(409,'No failed rows to retry')
    book=Workbook();book.remove(book.active)
    for title in dict.fromkeys(row['sheet'] for row in job.rows if (row['sheet'],row['row']) in failed):
        page=book.create_sheet(title);columns=headers(title,SHEETS[title]);page.append(columns)
        for row in job.rows:
            if row['sheet']==title and (title,row['row']) in failed:
                values=[]
                for column in columns:
                    value=row['values'].get(column)
                    if value and column=='aadhaar_number':value='XXXX XXXX '+str(value)[-4:]
                    if isinstance(value,(dict,list)):value=json.dumps(value)
                    if isinstance(value,str) and value.lstrip().startswith(('=','+','-','@')):value="'"+value
                    values.append(value)
                page.append(values)
    output=io.BytesIO();book.save(output)
    return await storage_generated(download(output.getvalue(),'student-failed-rows.xlsx','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'), actor, 'exports')


@router.post('/export')
async def export(data: dict, request: Request, actor=Depends(require('reports.read')), session=Depends(db)):
    chosen = ({'master': list(Master.model_fields), **{section: list(schema.model_fields) for section, schema in SCHEMAS.items()}} if data.get('full_profile') else data.get('fields', {'master': ['student_code', 'first_name', 'last_name', 'roll_number', 'university_registration_number', 'expected_graduation_year']}))
    if not isinstance(chosen, dict) or not chosen:
        raise HTTPException(422, 'Choose export fields by section')
    for section, fields in chosen.items():
        schema = Master if section == 'master' else SCHEMAS.get(section)
        if not schema or not isinstance(fields, list) or not fields or set(fields) - set(schema.model_fields):
            raise HTTPException(422, 'Unknown export fields')
        if not await svc.is_officer(session, actor) and (section != 'master' or set(fields) & svc.SENSITIVE):
            raise HTTPException(403, 'Export contains fields outside your permissions')
    if data.get('full_profile') and not await svc.is_officer(session, actor):
        raise HTTPException(403, 'Full profile exports require officer permission')
    query = select(Student).where(Student.institution_id == actor.institution_id, Student.status != 'archived')
    if data.get('format', 'xlsx') not in {'xlsx', 'csv'}:
        raise HTTPException(422, 'Export format must be csv or xlsx')
    if data.get('student_codes'):
        codes = data['student_codes']
        if not isinstance(codes, list) or len(codes) > 1000 or any(not isinstance(code, str) for code in codes):
            raise HTTPException(422, 'Supply at most 1000 student codes')
        query = query.where(Student.student_code.in_(codes))
    if 'student_ids' in data:
        ids = data['student_ids']
        if not isinstance(ids, list) or not 1 <= len(ids) <= 1000:
            raise HTTPException(422, 'Select 1–1000 student IDs')
        query = query.where(Student.id.in_([svc.valid_id(id) for id in ids]))
    students = (await session.scalars(query.limit(1001))).all()
    if len(students) > 1000:
        raise HTTPException(422, 'Select at most 1000 students for Student 360 export')
    book = Workbook(); book.remove(book.active)
    csv_output = None
    def safe(value):
        from datetime import date, datetime
        from decimal import Decimal
        if data.get('format', 'xlsx') == 'xlsx' and isinstance(value, (int, float, bool, Decimal, date, datetime)):
            return value.replace(tzinfo=None) if isinstance(value, datetime) else value
        text = '' if value is None else str(value)
        return "'" + text if text.lstrip().startswith(('=', '+', '-', '@')) or text.startswith(('\t','\r')) else text
    for section, fields in chosen.items():
        sheet = book.create_sheet(section[:31])
        sheet.append(['student_code', *[field for field in fields if field != 'student_code']])
        section_rows = {}
        if section != 'master' and students:
            model = REGISTRY[section]
            for record in (await session.scalars(select(model).where(model.student_id.in_([s.id for s in students]), model.institution_id == actor.institution_id, model.archived_at.is_(None)))).all():
                section_rows.setdefault(record.student_id, []).append(record)
        for owner in students:
            rows = [owner] if section == 'master' else section_rows.get(owner.id, [])
            for row in rows:
                values = await svc.serialize(session, actor, section, row)
                if values.get('aadhaar_number'):
                    values['aadhaar_number'] = 'XXXX XXXX ' + str(getattr(row, 'aadhaar_number', ''))[-4:]
                sheet.append([safe(owner.student_code), *[safe(values.get(field)) for field in fields if field != 'student_code']])
        sheet.freeze_panes = 'B2'; sheet.auto_filter.ref = sheet.dimensions
        from openpyxl.styles import Font, PatternFill
        for cell in sheet[1]:
            cell.font = Font(color='FFFFFF', bold=True)
            cell.fill = PatternFill('solid', fgColor='153453')
            sheet.column_dimensions[cell.column_letter].width = max(20, min(40, len(str(cell.value)) + 3))
        for row in sheet.iter_rows(min_row=2):
            for cell in row:
                if hasattr(cell.value, 'isoformat'): cell.number_format = 'yyyy-mm-dd'
        if data.get('format') == 'csv':
            if len(chosen) != 1:
                raise HTTPException(422, 'CSV exports support one section at a time')
            output = io.StringIO(); writer = csv.writer(output)
            writer.writerows(sheet.values); csv_output = output.getvalue().encode('utf-8-sig')
    session.add(Audit(institution_id=actor.institution_id, actor_id=actor.id, action='student360.export', entity='students', entity_id=str(uuid.uuid4()),
        correlation_id=request.state.correlation_id, summary={'student_count': len(students), 'fields': chosen, 'generated_at': now().isoformat()}))
    await session.commit()
    if csv_output is not None:
        return await storage_generated(download(csv_output, 'student360.csv', 'text/csv'), actor, 'exports')
    buffer = io.BytesIO(); book.save(buffer)
    return await storage_generated(download(buffer.getvalue(), 'student360.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'), actor, 'exports')
