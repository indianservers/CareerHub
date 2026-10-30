import io
import uuid
from pathlib import Path
from uuid import UUID
from PIL import Image, UnidentifiedImageError
from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse
from ..core import db, settings
from ..security import current, require
from . import service as svc
from ..private_files import private_path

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
    path = private_path(owner.profile_photo_reference,'photos')
    if not path.is_file():
        raise HTTPException(404, 'Photo unavailable')
    return FileResponse(path, media_type='image/jpeg')


@router.post('/{id}/photo')
async def upload_photo(id: UUID, request: Request, expected_version: int = Form(...), file: UploadFile = File(...), actor=Depends(require('admin.write')), session=Depends(db)):
    owner = await svc.student(session, str(id), actor)
    data = await file.read(2_000_001)
    normalized = normalize_photo(data, file.content_type)
    await svc.optimistic(session, owner, expected_version)
    folder = Path(settings().storage_path) / 'photos'; folder.mkdir(parents=True, exist_ok=True)
    key = str(uuid.uuid4())+'.jpg'
    (folder/key).write_bytes(normalized)
    previous = owner.profile_photo_reference
    owner.profile_photo_reference = key
    svc.history(session, request, actor, owner.id, 'master', owner, 'photo', before={'photo': previous}, after={'photo': key})
    try:
        await session.commit()
    except Exception:
        (folder/key).unlink(missing_ok=True)
        raise
    return {'ok': True, 'record_version': owner.record_version}
