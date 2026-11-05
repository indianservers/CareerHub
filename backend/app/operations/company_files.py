from ..storage.service import generated as storage_generated
from typing import Literal
import csv
import io
from fastapi import APIRouter,Depends,HTTPException,Request,UploadFile,File,Form
from PIL import Image
from openpyxl import Workbook,load_workbook
from pydantic import ValidationError
from ..core import db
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
        output=io.BytesIO();book.save(output);return await storage_generated(download(output.getvalue(),'companies.xlsx','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'), actor, 'companies')
    output=io.StringIO();writer=csv.writer(output);writer.writerow(FIELDS);writer.writerows(data);return await storage_generated(download(output.getvalue().encode('utf-8-sig'),'companies.csv','text/csv'), actor, 'companies')


@router.get('/companies/import/template')
async def import_template(format:Literal['csv','xlsx']='csv',actor=Depends(require('companies.write'))):
    from ..import_templates import template_response,field_guide
    return template_response('companies-template',FIELDS,format,sheet_name='Companies',guide=field_guide(CompanyInput,FIELDS),notes=['Maximum 1000 rows and 2 MB. Imports create companies; existing duplicates are reported.'])


@router.post('/companies/import')
async def import_companies(request:Request,file:UploadFile=File(...),commit:bool=Form(False),actor=Depends(require('companies.write')),session=Depends(db)):
    content=await file.read(2_000_001)
    if len(content)>2_000_000:raise HTTPException(413,'Company import limit is 2 MB')
    from ..lifecycle.imports import read_rows
    rows=await read_rows(UploadFile(filename=file.filename,file=io.BytesIO(content)),max_rows=1000)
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
    await svc.version(session,row,expected_version)
    from ..storage.service import put, remove
    key=await put(output.getvalue(),actor.institution_id,'logo.jpg','image/jpeg','company-logos',module='companies',record_type='company',record_id=row.id,uploaded_by=actor.id)
    try:
        row.logo_reference=key
        svc.audit(session,request,actor,'company.logo',row);await session.commit()
    except Exception:
        await remove(key,actor.institution_id,'company-logos');raise
    return {'ok':True,'record_version':row.record_version}



@router.get('/companies/{id}/logo')
async def logo(id:str,actor=Depends(require('companies.read')),session=Depends(db)):
    row=await svc.get(session,Company,id,actor)
    if not row.logo_reference:raise HTTPException(404,'No company logo')
    from ..storage.service import file_response
    return await file_response(row.logo_reference,actor.institution_id,media_type='image/jpeg',subdirectory='company-logos')
