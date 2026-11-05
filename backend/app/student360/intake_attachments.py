"""Owner-scoped durable intake files, published with the student transaction."""
import hashlib,io
from pathlib import Path
from uuid import UUID
from fastapi import APIRouter,Depends,HTTPException,File,Form,UploadFile,Query,Request
from starlette.datastructures import Headers
from pydantic import BaseModel,Field
from sqlalchemy import select,func
from ..core import db
from ..security import require
from ..models import Document
from .intake import own_draft,officer
from .intake_models import StudentIntakeAttachment as Attachment
from .photos import normalize_photo
from . import documents,service as svc
router=APIRouter(prefix='/api/v1/student-intake',tags=['Resumable intake attachments'])
TARGETS={'semester_marksheet':('semesters','marksheet_document_id'),'certification_evidence':('certifications','evidence_document_id'),'internship_certificate':('internships','completion_document_id')}

async def cleanup(path):
    try:
        if isinstance(path, tuple):
            from ..storage.service import remove
            await remove(*path)
        else:path.unlink(missing_ok=True)
    except (OSError, HTTPException):__import__('logging').getLogger('placement').warning('Intake temporary file cleanup deferred')

def metadata(row):
    return {'id':row.id,'kind':row.kind,'name':row.filename,'type':row.document_type,'target':row.target_key,'size_bytes':row.size_bytes}

async def items(session,draft):
    return list((await session.scalars(select(Attachment).where(Attachment.institution_id==draft.institution_id,Attachment.draft_id==draft.id).order_by(Attachment.created_at,Attachment.id))).all())

async def editable(session,actor,id,version):
    await officer(session,actor)
    draft=await own_draft(session,actor,id)
    if draft.student_id or draft.record_version!=version:raise HTTPException(409,'Draft changed or already submitted; reload before changing attachments')
    return draft

@router.post('/drafts/{id}/attachments',status_code=201)
async def upload(id:UUID,request:Request,expected_version:int=Form(...),kind:str=Form('document'),document_type_code:str=Form('other'),target_key:str=Form(''),file:UploadFile=File(...),actor=Depends(require('students.write')),session=Depends(db)):
    draft=await editable(session,actor,id,expected_version)
    rows=await items(session,draft)
    if kind not in {'document','photo'}:raise HTTPException(422,'Choose a document or photo')
    if len(target_key)>100 or (target_key and document_type_code not in TARGETS):raise HTTPException(422,'This file cannot link to that record')
    if kind=='document' and len([r for r in rows if r.kind=='document'])>=10:raise HTTPException(422,'Keep at most 10 PDF documents in one draft')
    key=None
    try:
        if kind=='photo':
            content=normalize_photo(await file.read(2_000_001),file.content_type)
            from ..storage.service import put
            key=await put(content,actor.institution_id,'attachment.jpg','image/jpeg','photos')
            size=len(content);checksum=hashlib.sha256(content).hexdigest()
        else:
            if document_type_code not in documents.DOCUMENT_TYPES:raise HTTPException(422,'Unknown document type')
            key,size,checksum,_=await documents.store(file, actor.institution_id, module='student_intake', record_type='intake_draft', record_id=draft.id, uploaded_by=actor.id, document_category=document_type_code)
        row=Attachment(institution_id=actor.institution_id,draft_id=draft.id,kind=kind,filename=Path(file.filename or 'attachment').name[:200],document_type=document_type_code if kind=='document' else None,target_key=target_key or None,storage_key=key,checksum=checksum,size_bytes=size)
        session.add(row)
        previous=[r for r in rows if kind=='photo' and r.kind=='photo']
        for old in previous:await session.delete(old)
        draft.record_version+=1
        await session.flush();result={'attachment':metadata(row),'record_version':draft.record_version}
        await session.commit()
        for old in previous:await cleanup((old.storage_key,actor.institution_id))
        return result
    except BaseException:
        await session.rollback()
        if key:await cleanup((key,actor.institution_id))
        raise

class LinkInput(BaseModel):
    expected_version:int=Field(ge=1)
    target_key:str|None=Field(default=None,max_length=100)

@router.patch('/drafts/{id}/attachments/{attachment_id}')
async def link(id:UUID,attachment_id:UUID,data:LinkInput,actor=Depends(require('students.write')),session=Depends(db)):
    draft=await editable(session,actor,id,data.expected_version)
    row=next((r for r in await items(session,draft) if r.id==str(attachment_id)),None)
    if not row:raise HTTPException(404,'Attachment unavailable')
    if data.target_key and row.document_type not in TARGETS:raise HTTPException(422,'This document does not support a record link')
    row.target_key=data.target_key or None;draft.record_version+=1;await session.commit()
    return {'record_version':draft.record_version}

@router.delete('/drafts/{id}/attachments/{attachment_id}')
async def remove(id:UUID,attachment_id:UUID,expected_version:int=Query(...,ge=1),actor=Depends(require('students.write')),session=Depends(db)):
    draft=await editable(session,actor,id,expected_version)
    row=next((r for r in await items(session,draft) if r.id==str(attachment_id)),None)
    if not row:raise HTTPException(404,'Attachment unavailable')
    path=(row.storage_key,actor.institution_id);await session.delete(row);draft.record_version+=1;await session.commit();await cleanup(path)
    return {'record_version':draft.record_version}

@router.get('/drafts/{id}/attachments/{attachment_id}')
async def download(id:UUID,attachment_id:UUID,actor=Depends(require('students.write')),session=Depends(db)):
    await officer(session,actor);draft=await own_draft(session,actor,id)
    if draft.student_id:raise HTTPException(404,'Draft attachment unavailable')
    row=next((r for r in await items(session,draft) if r.id==str(attachment_id)),None)
    if not row:raise HTTPException(404,'Attachment unavailable')
    from ..storage.service import file_response
    return await file_response(row.storage_key,actor.institution_id,row.filename,
        'image/jpeg' if row.kind=='photo' else 'application/pdf',subdirectory='photos' if row.kind=='photo' else '')

async def publish(session,actor,draft,student,local_ids,request,created_paths):
    staged=await items(session,draft)
    for row in staged:
        from ..storage.service import read
        content=await read(row.storage_key,actor.institution_id,'photos' if row.kind=='photo' else '')
        if hashlib.sha256(content).hexdigest()!=row.checksum:raise HTTPException(422,'A draft attachment changed; replace it before submitting')
        if row.kind=='photo':
            content=normalize_photo(content,'image/jpeg')
            from ..storage.service import put
            key=await put(content,actor.institution_id,'photo.jpg','image/jpeg','photos');created_paths.append((key,actor.institution_id,'photos'))
            student.profile_photo_reference=key
            svc.history(session,request,actor,student.id,'master',student,'photo',after={'photo':key})
        else:
            mime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' if row.filename.lower().endswith('.docx') else 'image/png' if row.filename.lower().endswith('.png') else 'image/jpeg' if row.filename.lower().endswith(('.jpg','.jpeg')) else 'application/pdf'
            file=UploadFile(io.BytesIO(content),filename=row.filename,headers=Headers({'content-type':mime}))
            result=await documents.upload(session,actor,student,file,row.document_type,request,commit=False)
            document=await session.get(Document,result['id']);created_paths.append((document.storage_key, actor.institution_id))
            if row.target_key:
                section,field=TARGETS[row.document_type]
                target_id=local_ids.get(row.target_key)
                record=await session.get(svc.REGISTRY[section],target_id) if target_id else None
                if not record or record.student_id!=student.id:raise HTTPException(422,'Attachment record link is missing or belongs to another section')
                await svc.section_patch(session,actor,student,section,record,{field:document.id},record.record_version,request)
        await session.delete(row)
    return [(r.storage_key,actor.institution_id) for r in staged]
