import csv
import io
import uuid
from pathlib import Path
from fastapi import APIRouter,Depends,HTTPException,Request,UploadFile,File,Form
from fastapi.responses import FileResponse
from PIL import Image
from openpyxl import Workbook,load_workbook
from pydantic import ValidationError
from ..core import db,settings
from ..security import require,current
from ..student360.exchange import download
from .models import Company
from .schemas import CompanyInput
from .router import save_company
from . import service as svc
from sqlalchemy import select

router=APIRouter(prefix='/api/v1/operations',tags=['Company files and exchange'])
FIELDS=['name','legal_name','trading_name','website','industry','sector','headquarters','company_size','status','hiring_preferences']


@router.get('/companies/export')
async def export(format:str='csv',actor=Depends(require('companies.read')),session=Depends(db)):
    rows=(await session.scalars(select(Company).where(Company.institution_id==actor.institution_id).order_by(Company.name))).all()
    def safe(value):
        text=''if value is None else str(value)
        return "'"+text if text.startswith(('=','+','-','@','\t','\r'))else text
    data=[[safe(getattr(row,field))for field in FIELDS]for row in rows]
    if format=='xlsx':
        book=Workbook();sheet=book.active;sheet.title='Companies';sheet.append(FIELDS)
        for row in data:sheet.append(row)
        output=io.BytesIO();book.save(output);return download(output.getvalue(),'companies.xlsx','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
    output=io.StringIO();writer=csv.writer(output);writer.writerow(FIELDS);writer.writerows(data);return download(output.getvalue().encode('utf-8-sig'),'companies.csv','text/csv')


@router.post('/companies/import')
async def import_companies(request:Request,file:UploadFile=File(...),commit:bool=Form(False),actor=Depends(require('companies.write')),session=Depends(db)):
    content=await file.read(2_000_001)
    if len(content)>2_000_000:raise HTTPException(413,'Company import limit is 2 MB')
    try:
        if (file.filename or '').endswith('.xlsx'):
            from ..private_files import check_workbook_archive
            check_workbook_archive(content)
            from zipfile import ZipFile
            with ZipFile(io.BytesIO(content))as archive:
                if sum(info.file_size for info in archive.infolist())>10_000_000:raise ValueError()
            book=load_workbook(io.BytesIO(content),read_only=True);values=book.active.iter_rows(values_only=True);headers=next(values)
            rows=[]
            for number,row in enumerate(values):
                if number>1000:raise ValueError()
                rows.append({key:value for key,value in zip(headers,row)if key and value is not None})
            book.close()
        else:rows=list(csv.DictReader(io.StringIO(content.decode('utf-8-sig'))))
        if not 1<=len(rows)<=1000:raise ValueError()
    except Exception:raise HTTPException(422,'Invalid company workbook or CSV')
    transaction=await session.begin_nested();errors=[];created=[]
    for number,values in enumerate(rows,2):
        try:
            async with session.begin_nested():
                row=await save_company(session,actor,request,CompanyInput.model_validate({key:value for key,value in values.items()if value not in (None,'')}));created.append(row.id)
        except(ValidationError,HTTPException)as error:
            errors.append({'row':number,'error':error.detail if isinstance(error,HTTPException)else'Invalid company fields'})
    if not commit or errors:await transaction.rollback()
    else:await transaction.commit()
    await session.commit()
    return {'valid_rows':len(created),'errors':errors,'committed':bool(commit and not errors),'headers':FIELDS}


@router.post('/companies/{id}/logo')
async def upload_logo(id:str,request:Request,expected_version:int=Form(...),file:UploadFile=File(...),actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.get(session,Company,id,actor);content=await file.read(2_000_001)
    if len(content)>2_000_000 or file.content_type not in {'image/jpeg','image/png'}:raise HTTPException(422,'Upload PNG or JPEG up to 2 MB')
    try:
        with Image.open(io.BytesIO(content))as image:
            if image.format not in {'JPEG','PNG'}or image.width*image.height>10_000_000:raise ValueError()
            image.load();image=image.convert('RGB');image.thumbnail((600,600));output=io.BytesIO();image.save(output,format='JPEG')
    except Exception:raise HTTPException(422,'Invalid logo image')
    await svc.version(session,row,expected_version);folder=Path(settings().storage_path)/'company-logos';folder.mkdir(parents=True,exist_ok=True);key=str(uuid.uuid4())+'.jpg';(folder/key).write_bytes(output.getvalue());row.logo_reference=key
    svc.audit(session,request,actor,'company.logo',row);await session.commit();return {'ok':True,'record_version':row.record_version}


@router.get('/companies/{id}/logo')
async def logo(id:str,actor=Depends(require('companies.read')),session=Depends(db)):
    row=await svc.get(session,Company,id,actor)
    if not row.logo_reference:raise HTTPException(404,'No company logo')
    from ..private_files import private_path
    return FileResponse(private_path(row.logo_reference,'company-logos'),media_type='image/jpeg')
