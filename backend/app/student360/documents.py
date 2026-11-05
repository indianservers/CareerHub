import hashlib
import io
import subprocess
import uuid
from pathlib import Path
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request, UploadFile, File, Form
from pypdf import PdfReader
from pypdf.generic import IndirectObject, DictionaryObject, ArrayObject
from sqlalchemy import select
from ..core import db, settings
from ..models import Document, now
from ..security import current, require
from .models import DocumentType, DocumentVersion, DocumentVerification, DocumentAccessLog, FieldPermission
from . import service as svc
from ..database_security import commit_access_audit

router = APIRouter(prefix='/api/v1', tags=['Student documents'],dependencies=[Depends(svc.profile_mutation_guard)])
DOCUMENT_TYPES = {'class10_marksheet': 'Class 10 marksheet', 'class12_marksheet': 'Class 12 marksheet',
 'diploma_record': 'Diploma record', 'semester_marksheet': 'Semester marksheet', 'consolidated_memo': 'Consolidated marks memo',
 'provisional_degree': 'Provisional degree', 'degree_certificate': 'Degree certificate', 'transfer_certificate': 'Transfer certificate',
 'internship_certificate': 'Internship certificate', 'certification_evidence': 'Professional certification evidence', 'resume': 'Resume', 'other': 'Other approved document'}


def document_size_limit():
    return min(settings().storage_max_file_bytes, max(1, settings().max_request_bytes - 65536))


async def document_type(session, actor, code):
    if code not in DOCUMENT_TYPES:
        raise HTTPException(422, 'Unknown document type')
    row = await session.scalar(select(DocumentType).where(DocumentType.institution_id == actor.institution_id, DocumentType.code == code))
    if not row:
        # Separated student credentials cannot create shared document types.
        # The narrow auth service initializes only supported own-file types.
        if code in {'resume', 'certification_evidence'} and settings().student_database_url and 'student' in await svc.role_names(session, actor):
            from ..database_security import factory
            from sqlalchemy.dialects.postgresql import insert
            async with factory(settings().auth_database_url)() as types:
                await types.execute(insert(DocumentType).values(institution_id=actor.institution_id, code=code, name=DOCUMENT_TYPES[code], restricted=code != 'resume').on_conflict_do_nothing(index_elements=['institution_id', 'code']))
                await types.commit()
            return await session.scalar(select(DocumentType).where(DocumentType.institution_id == actor.institution_id, DocumentType.code == code))
        row = DocumentType(institution_id=actor.institution_id, code=code, name=DOCUMENT_TYPES[code], restricted=code != 'resume')
        session.add(row)
        await session.flush()
    return row


async def may_download(session, actor, row):
    if await svc.is_officer(session, actor):
        return True
    roles = await svc.role_names(session, actor)
    if 'student' in roles:
        owner = await svc.student(session, row.student_id, actor)
        return owner.user_id == actor.id and row.document_type_code in {'resume', 'certification_evidence'}
    return bool(await session.scalar(select(FieldPermission.id).where(FieldPermission.institution_id == actor.institution_id,
        FieldPermission.role.in_(roles), FieldPermission.section == 'documents', FieldPermission.field == row.document_type_code,
        FieldPermission.can_read_file == True)))


async def store(file, institution=None, **storage_context):
    limit = document_size_limit()
    content = await file.read(limit + 1)
    if not content or len(content) > limit:
        raise HTTPException(413, f'Maximum document size is {limit} bytes')
    suffix = Path(file.filename or '').suffix.lower()
    category = storage_context.get('document_category')
    mime = 'application/pdf'
    if suffix == '.pdf':
        if file.content_type not in {'application/pdf', 'application/octet-stream'} or not content.startswith(b'%PDF-'):
            raise HTTPException(422, 'Only PDF files with a valid signature are accepted')
        try:
            reader = PdfReader(io.BytesIO(content), strict=True)
            if reader.is_encrypted or not 1 <= len(reader.pages) <= 300:
                raise ValueError()
            # Active content can be nested in annotations, name trees, form actions
            # or embedded objects; checking only the catalog misses those cases.
            queue=[reader.trailer];seen=set();inspected=0
            forbidden={'/OpenAction','/AA','/JS','/JavaScript','/EmbeddedFiles','/EmbeddedFile','/RichMedia','/XFA'}
            while queue:
                obj=queue.pop();inspected+=1
                if inspected>50000:raise ValueError()
                if isinstance(obj,IndirectObject):
                    key=(obj.idnum,obj.generation)
                    if key in seen:continue
                    seen.add(key);obj=obj.get_object()
                if isinstance(obj,DictionaryObject):
                    if forbidden.intersection(obj.keys()) or str(obj.get('/S','')) in {'/JavaScript','/Launch','/SubmitForm','/ImportData','/GoToR'}:raise ValueError()
                    if '/URI'in obj:
                        from urllib.parse import urlsplit
                        if urlsplit(str(obj['/URI'])).scheme.lower()not in {'http','https','mailto'}:raise ValueError()
                    queue.extend(obj.values())
                elif isinstance(obj,(ArrayObject,list,tuple)):queue.extend(obj)
        except Exception:
            raise HTTPException(422, 'The PDF is invalid, encrypted, oversized or contains active actions')
    elif suffix == '.docx' and category == 'resume':
        from zipfile import ZipFile
        from defusedxml.ElementTree import fromstring
        mime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
        if file.content_type not in {mime, 'application/octet-stream'}:
            raise HTTPException(422, 'Invalid DOCX MIME type')
        try:
            with ZipFile(io.BytesIO(content)) as archive:
                entries = archive.infolist()
                if len(entries) > 2000 or sum(item.file_size for item in entries) > 30_000_000:
                    raise ValueError()
                if not {'[Content_Types].xml', 'word/document.xml'} <= set(archive.namelist()):
                    raise ValueError()
                if b'macroenabled' in archive.read('[Content_Types].xml').lower():
                    raise ValueError()
                for item in entries:
                    if item.flag_bits & 1 or '..' in item.filename.split('/') or any(part in item.filename.lower() for part in ('vbaproject', 'embeddings/', 'activex/')):
                        raise ValueError()
                    if item.filename.endswith(('.xml', '.rels')):
                        root = fromstring(archive.read(item))
                        if item.filename.endswith('.rels') and any(node.get('TargetMode') == 'External' and not node.get('Type', '').endswith('/hyperlink') for node in root):
                            raise ValueError()
                        if item.filename.endswith('.rels'):
                            from urllib.parse import urlsplit
                            if any(node.get('TargetMode') == 'External' and urlsplit(node.get('Target', '')).scheme.lower() not in {'https', 'http', 'mailto'} for node in root):
                                raise ValueError()
        except Exception:
            raise HTTPException(422, 'Invalid or unsafe DOCX resume') from None
    elif suffix in {'.png', '.jpg', '.jpeg'} and category and category not in {'resume', 'offer_letter'}:
        from PIL import Image
        try:
            with Image.open(io.BytesIO(content)) as image:
                if image.format not in {'PNG', 'JPEG'} or image.width * image.height > 25_000_000:
                    raise ValueError()
                mime = 'image/png' if image.format == 'PNG' else 'image/jpeg'
                image.verify()
        except Exception:
            raise HTTPException(422, 'Invalid certificate image') from None
    else:
        raise HTTPException(422, 'Choose PDF or DOCX for resumes, PDF for offers, or PDF/PNG/JPEG for certificates')
    folder = Path(settings().storage_path)
    folder.mkdir(parents=True, exist_ok=True)
    key = str(uuid.uuid4()) + suffix
    path = folder / key
    path.write_bytes(content)
    scan_status = 'not_configured'
    if settings().malware_scanner:
        try:
            result = subprocess.run([settings().malware_scanner, '--no-summary', str(path.resolve())], capture_output=True, timeout=30)
            if result.returncode != 0:
                raise ValueError()
            scan_status = 'clean'
        except Exception:
            path.unlink(missing_ok=True)
            raise HTTPException(422, 'Malware scanning failed or rejected the document')
    if institution is not None:
        from ..storage.service import put
        try:
            key = await put(content, institution, file.filename or key, mime, **storage_context)
        finally:
            path.unlink(missing_ok=True)
    file.validated_mime = mime
    return key, len(content), hashlib.sha256(content).hexdigest(), scan_status


async def upload(session, actor, owner, file, code, request, previous=None, expected_version=None, commit=True):
    own_resume = code in {'resume', 'certification_evidence'} and owner.user_id == actor.id and 'student' in await svc.role_names(session, actor)
    if 'students.read'not in await svc.permissions(session,actor) and not own_resume:
        raise HTTPException(403,'Student profiles are read-only')
    if 'student' in await svc.role_names(session, actor) and code not in {'certification_evidence', 'resume'}:
        raise HTTPException(403, 'Students may submit certification evidence or a resume')
    if 'assistant' in await svc.role_names(session, actor):
        rule = await session.scalar(select(FieldPermission).where(FieldPermission.institution_id == actor.institution_id,
            FieldPermission.role == 'assistant', FieldPermission.section == 'documents', FieldPermission.field == code, FieldPermission.can_edit == True))
        if not rule:
            raise HTTPException(403, 'Document upload requires an explicit assistant grant')
    # Serialize writes for one student, including initial submissions and replacements.
    from ..models import Student
    await session.scalar(select(Student).where(Student.id == owner.id, Student.institution_id == actor.institution_id).with_for_update())
    kind = await document_type(session, actor, code)
    if previous:
        await svc.optimistic(session, previous, expected_version)
    else:
        content = await file.read(settings().storage_max_file_bytes + 1)
        await file.seek(0)
        duplicate = await session.scalar(select(Document).where(Document.student_id == owner.id, Document.institution_id == actor.institution_id, Document.document_type_code == code, Document.checksum == hashlib.sha256(content).hexdigest(), Document.archived_at.is_(None)))
        if duplicate:
            return await svc.serialize(session, actor, 'documents', duplicate)
    operation_token = previous.id + ':' + str(expected_version) if previous else 'initial'
    key, size, checksum, scan = await store(file, actor.institution_id, module='documents', record_type='student', record_id=owner.id, uploaded_by=actor.id, document_category=code, student_id=owner.id, batch_id=owner.batch_id, operation_token=operation_token)
    try:
        if previous:
            row = previous
        else:
            row = Document(institution_id=actor.institution_id, student_id=owner.id, record_version=1)
            session.add(row)
        row.filename = Path(file.filename or 'document.pdf').name[:200]
        row.storage_key, row.mime_type, row.size_bytes, row.checksum, row.scan_status = key, file.validated_mime, size, checksum, scan
        row.document_type_id, row.document_type_code, row.restricted, row.uploaded_by = kind.id, code, kind.restricted, actor.id
        row.verification = 'pending'
        await session.flush()
        number = (await session.scalar(select(__import__('sqlalchemy').func.max(DocumentVersion.version_number)).where(DocumentVersion.document_id == row.id)) or 0) + 1
        session.add(DocumentVersion(institution_id=actor.institution_id, document_id=row.id, version_number=number, storage_key=key, checksum=checksum, size_bytes=size, uploaded_by=actor.id, filename=row.filename, mime_type=row.mime_type))
        if previous and code == 'certification_evidence':
            certification_model = svc.REGISTRY['certifications']
            claims = (await session.scalars(select(certification_model).where(certification_model.evidence_document_id == row.id, certification_model.student_id == owner.id, certification_model.institution_id == actor.institution_id).with_for_update())).all()
            for claim in claims:
                old_status = claim.verification
                claim.verification, claim.verified_by, claim.verified_at = 'pending', None, None
                claim.record_version = (claim.record_version or 1) + 1
                svc.history(session, request, actor, owner.id, 'certifications', claim, 'evidence_replaced', before={'verification': old_status}, after={'verification': 'pending', 'document_version': number})
        svc.history(session, request, actor, owner.id, 'documents', row, 'upload', after={'filename': row.filename, 'document_type': code, 'version': number, 'scan_status': scan})
        if commit:await session.commit()
        return await svc.serialize(session, actor, 'documents', row)
    except Exception:
        from ..storage.service import remove
        await remove(key, actor.institution_id)
        raise


@router.get('/document-types')
async def document_types(actor=Depends(current)):
    return {'max_file_bytes': document_size_limit(), 'items': [{'code': key, 'name': value, 'restricted': key != 'resume'} for key, value in DOCUMENT_TYPES.items()]}


@router.get('/students/{id}/documents')
async def metadata(id: UUID, actor=Depends(current), session=Depends(db)):
    await svc.student(session, str(id), actor)
    rows = (await session.scalars(select(Document).where(Document.student_id == str(id), Document.institution_id == actor.institution_id, Document.archived_at.is_(None)))).all()
    resumes = [row for row in rows if row.document_type_code == 'resume']
    from sqlalchemy import func
    uploaded = dict((await session.execute(select(DocumentVersion.document_id, func.max(DocumentVersion.created_at)).where(DocumentVersion.institution_id == actor.institution_id, DocumentVersion.document_id.in_([row.id for row in resumes])).group_by(DocumentVersion.document_id))).all()) if resumes else {}
    current_resume = max(resumes, key=lambda row: (uploaded.get(row.id, row.created_at), row.id)).id if resumes else None
    return {'items': [{**await svc.serialize(session, actor, 'documents', row), 'is_current_resume': row.id == current_resume, 'can_download': await may_download(session, actor, row)} for row in rows]}


@router.post('/students/{id}/documents', status_code=201)
async def submit(id: UUID, request: Request, document_type_code: str = Form('certification_evidence'), file: UploadFile = File(...), actor=Depends(current), session=Depends(db)):
    return await upload(session, actor, await svc.student(session, str(id), actor), file, document_type_code, request)


@router.post('/students/{id}/documents/{document_id}/versions', status_code=201)
async def new_version(id: UUID, document_id: UUID, request: Request, expected_version: int = Form(...), file: UploadFile = File(...), actor=Depends(current), session=Depends(db)):
    owner = await svc.student(session, str(id), actor)
    row = await svc.get(session, Document, str(document_id), actor, True)
    if row.student_id != owner.id:
        raise HTTPException(404, 'Record not found')
    return await upload(session, actor, owner, file, row.document_type_code, request, row, expected_version)


@router.get('/documents/{id}/versions')
async def version_metadata(id: UUID, actor=Depends(current), session=Depends(db)):
    row = await svc.get(session, Document, str(id), actor)
    await svc.student(session, row.student_id, actor)
    versions = (await session.scalars(select(DocumentVersion).where(DocumentVersion.document_id == row.id).order_by(DocumentVersion.version_number.desc()))).all()
    checks = (await session.scalars(select(DocumentVerification).where(DocumentVerification.document_id == row.id))).all()
    officer = await svc.is_officer(session, actor)
    return {'versions': [{k: v for k, v in svc.raw(version).items() if k not in {'storage_key', 'uploaded_by'}} for version in versions],
            'verifications': [{k: v for k, v in svc.raw(check).items() if k != 'actor_id' and (officer or k != 'remarks')} for check in checks]}


@router.get('/documents/{id}/download')
async def download(id: UUID, request: Request, version: int | None = None, preview: bool = False, actor=Depends(current), session=Depends(db)):
    row = await svc.get(session, Document, str(id), actor)
    allowed = await may_download(session, actor, row)
    session.add(DocumentAccessLog(institution_id=actor.institution_id, document_id=row.id, actor_id=actor.id, action='preview' if preview else 'download', allowed=allowed, correlation_id=request.state.correlation_id))
    await commit_access_audit(session)
    if not allowed:
        raise HTTPException(403, 'Restricted certificate files are available only to authorized staff')
    key = row.storage_key
    filename, mime = row.filename, row.mime_type
    if version is not None:
        previous = await session.scalar(select(DocumentVersion).where(DocumentVersion.document_id == row.id, DocumentVersion.version_number == version))
        if not previous:
            raise HTTPException(404, 'Document version not found')
        key = previous.storage_key
        filename, mime = previous.filename or filename, previous.mime_type or 'application/pdf'
    from ..storage.service import file_response
    return await file_response(key, actor.institution_id, filename, media_type=mime, preview=preview)


@router.post('/students/{id}/documents/{document_id}/delete')
async def delete_document(id: UUID, document_id: UUID, request: Request, data: dict, actor=Depends(current), session=Depends(db)):
    owner = await svc.student(session, str(id), actor)
    row = await svc.get(session, Document, str(document_id), actor, True)
    if row.student_id != owner.id:
        raise HTTPException(404, 'Document unavailable')
    if not await svc.is_officer(session, actor) and not (owner.user_id == actor.id and row.document_type_code in {'resume', 'certification_evidence'}):
        raise HTTPException(403, 'Document deletion requires owner or officer access')
    if data.get('confirmed') is not True:
        raise HTTPException(422, 'Confirm document deletion')
    await svc.optimistic(session, row, data.get('expected_version'))
    row.archived_at = now()
    svc.history(session, request, actor, owner.id, 'documents', row, 'delete', after={'retained_versions': True})
    await session.commit()
    return {'ok': True}



@router.post('/documents/{id}/verify')
async def verify(id: UUID, request: Request, data: dict, actor=Depends(require('admin.write')), session=Depends(db)):
    row = await svc.get(session, Document, str(id), actor, True)
    if data.get('status') not in {'verified', 'rejected'} or not isinstance(data.get('expected_version'), int):
        raise HTTPException(422, 'Verification status and expected version are required')
    await svc.optimistic(session, row, data['expected_version'])
    row.verification = data['status']
    number = await session.scalar(select(__import__('sqlalchemy').func.max(DocumentVersion.version_number)).where(DocumentVersion.document_id == row.id)) or 1
    session.add(DocumentVerification(institution_id=actor.institution_id, document_id=row.id, version_number=number, status=data['status'], actor_id=actor.id, remarks=str(data.get('remarks', ''))[:2000]))
    svc.history(session, request, actor, row.student_id, 'documents', row, 'verify', after={'verification': row.verification, 'version': number})
    await session.commit()
    return await svc.serialize(session, actor, 'documents', row)
