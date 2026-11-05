import io
from uuid import UUID
from PIL import Image
from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile
from ..core import db
from ..security import current, require
from . import service as svc

router = APIRouter(prefix='/api/v1/students', tags=['Student identity photos'])


def normalize_photo(data, content_type):
    if len(data) > 2_000_000 or content_type not in {'image/png', 'image/jpeg'}:
        raise HTTPException(422, 'Choose a JPEG or PNG photo no larger than 2 MB')
    try:
        with Image.open(io.BytesIO(data)) as image:
            if image.format not in {'JPEG', 'PNG'} or image.width * image.height > 10_000_000:
                raise ValueError()
            image.load()
            image = image.convert('RGB')
            image.thumbnail((800, 800))
            output = io.BytesIO(); image.save(output, format='JPEG', quality=90)
    except Exception:
        raise HTTPException(422, 'Invalid photo image')
    return output.getvalue()


@router.get('/{id}/photo')
async def photo(id: UUID, actor=Depends(current), session=Depends(db)):
    owner = await svc.student(session, str(id), actor)
    if not owner.profile_photo_reference:
        raise HTTPException(404, 'No profile photo')
    from ..storage.service import file_response
    return await file_response(owner.profile_photo_reference, actor.institution_id, media_type='image/jpeg', subdirectory='photos')



@router.post('/{id}/photo')
async def upload_photo(id: UUID, request: Request, expected_version: int = Form(...), file: UploadFile = File(...), actor=Depends(require('admin.write')), session=Depends(db)):
    owner = await svc.student(session, str(id), actor)
    data = await file.read(2_000_001)
    normalized = normalize_photo(data, file.content_type)
    await svc.optimistic(session, owner, expected_version)
    from ..storage.service import put, remove
    key = await put(normalized, actor.institution_id, 'photo.jpg', 'image/jpeg', 'photos')
    previous = owner.profile_photo_reference
    owner.profile_photo_reference = key
    svc.history(session, request, actor, owner.id, 'master', owner, 'photo', before={'photo': previous}, after={'photo': key})
    try:
        await session.commit()
    except Exception:
        await remove(key, actor.institution_id, 'photos')
        raise
    return {'ok': True, 'record_version': owner.record_version}
