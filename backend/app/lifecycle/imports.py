from typing import Literal
"""Validated file imports reuse transactional lifecycle services and review tokens."""
import csv,io,secrets
from datetime import timedelta,timezone
from uuid import UUID
from fastapi import APIRouter,Depends,HTTPException,Request,UploadFile,File,Form
from fastapi.responses import Response
from pydantic import ValidationError
from sqlalchemy import select,func
from ..core import db
from ..security import require
from ..models import Company,now
from ..operations.models import HR
from ..operations.schemas import HRInput
from ..operations import service as ops
from ..grids.models import GridToken
from .schemas import OfferInput
from .bulk import make_preview
router=APIRouter(prefix='/api/v1/exchange',tags=['Reviewed operational imports'])

async def read_rows(file,max_rows=500,keep_empty=False):
    content=await file.read(2_000_001)
    if len(content)>2_000_000:raise HTTPException(413,'Import limit is 2 MB')
    try:
        if(file.filename or '').lower().endswith('.csv'):
            reader=csv.DictReader(io.StringIO(content.decode('utf-8-sig')));headers=reader.fieldnames or [];rows=list(reader)
        elif(file.filename or '').lower().endswith('.xlsx'):
            from ..private_files import check_workbook_archive
            check_workbook_archive(content)
            from zipfile import ZipFile
            from openpyxl import load_workbook
            with ZipFile(io.BytesIO(content))as archive:
                if sum(i.file_size for i in archive.infolist())>10_000_000:raise ValueError()
            book=load_workbook(io.BytesIO(content),read_only=True,data_only=False)
            try:
                iterator=book.active.iter_rows(values_only=True);headers=next(iterator);rows=[]
                for row in iterator:
                    if len(rows)>=max_rows:raise ValueError()
                    if any(v not in (None,'') for v in row):rows.append(dict(zip(headers,row)))
            finally:book.close()
        else:raise ValueError()
        if not headers or any(not isinstance(h,str) or not h.strip() for h in headers) or len(set(headers))!=len(headers) or not 1<=len(rows)<=max_rows:raise ValueError()
        if any(None in row or any(isinstance(v,str) and v.lstrip().startswith('=') for v in row.values()) for row in rows):raise ValueError()
        return rows if keep_empty else [{k:v for k,v in row.items()if v is not None and v!=''}for row in rows]
    except Exception:raise HTTPException(422,f'Use the matching CSV/XLSX template with unique headers, values only and 1–{max_rows} rows')

def operational_contract(kind, source, mapping='{}'):
    from ..import_templates import column_contract
    if kind not in {'contacts', 'offers'}:raise HTTPException(404, 'Unknown operational import')
    return column_contract(source, HRInput if kind == 'contacts' else OfferInput,
        extra=['company_id'] if kind == 'contacts' else [],
        required_extra=['company_id'] if kind == 'contacts' else [], mapping=mapping,
        aliases={'hr_name':'full_name','name':'full_name','email':'official_email','work_email':'official_email','mobile':'business_phone'})


@router.post('/{kind}/columns')
async def columns(kind:str,file:UploadFile=File(...),actor=Depends(require('companies.write'))):
    return operational_contract(kind, await read_rows(file, keep_empty=True))


@router.get('/{kind}/template')
async def template(kind:str,format:Literal['csv','xlsx']='csv',actor=Depends(require('companies.write'))):
    from ..import_templates import template_response,field_guide
    if kind=='offers':model=OfferInput;columns=list(model.model_fields)
    elif kind=='contacts':model=HRInput;columns=['company_id',*model.model_fields]
    else:raise HTTPException(404,'Unknown operational import')
    guide=field_guide(model,columns)
    if kind=='contacts':guide[0]=['company_id','Required','uuid','Existing company ID from this institution. Import non-primary contacts; review primary changes in CRM.']
    return template_response(kind+'-template',columns,format,sheet_name=kind.title(),guide=guide,notes=['Maximum 500 rows and 2 MB.', 'Only selected candidates may receive offer drafts; importing never releases or sends them.' if kind=='offers' else 'Use existing company IDs. Import non-primary contacts and review primary changes in CRM.'])

@router.post('/offers/preview')
async def offers(request:Request,drive_id:UUID=Form(...),file:UploadFile=File(...),mapping:str=Form('{}'),actor=Depends(require('companies.write')),session=Depends(db)):
    from ..import_templates import mapped_rows
    source=await read_rows(file,keep_empty=True);source=mapped_rows(source,operational_contract('offers',source,mapping));rows=[];errors=[]
    for n,row in enumerate(source,2):
        try:rows.append(OfferInput.model_validate(row).model_dump(mode='json'))
        except ValidationError as error:errors.append({'row':n,'fields':[str(e['loc'][0])for e in error.errors()],'message':'Invalid fields or compensation/date consistency'})
    if errors:return {'errors':errors,'valid':False,'rows':len(source)}
    from .bulk import drive_application
    from .service import prepare_offer
    outer=await session.begin_nested()
    try:
        for n,values in enumerate(rows,2):
            part=await session.begin_nested()
            try:
                model=OfferInput.model_validate(values)
                await drive_application(session,actor,model.application_id,str(drive_id))
                await prepare_offer(session,actor,model,request)
                await part.commit()
            except HTTPException as error:
                await part.rollback();errors.append({'row':n,'message':str(error.detail)})
    finally:await outer.rollback()
    if errors:return {'valid':False,'errors':errors,'rows':len(source)}
    try:return {'valid':True,'operation':await make_preview(session,actor,'offers',str(drive_id),{'rows':rows},secrets.token_hex(16),request)}
    except HTTPException as error:raise HTTPException(error.status_code,{'message':'Offer preview rejected; no rows saved','detail':error.detail})

async def apply_contact(session,actor,values,request):
    values=dict(values)
    try:company_id=str(UUID(values.pop('company_id')));data=HRInput.model_validate(values)
    except (ValueError,ValidationError,KeyError):raise HTTPException(422,'Invalid company ID or HR contact fields')
    company=await ops.get(session,Company,company_id,actor,True)
    if company.status=='archived':raise HTTPException(409,'Company is archived')
    if data.is_primary:raise HTTPException(422,'Import contacts as non-primary; explicitly review primary contact changes in CRM')
    if data.official_email and('@'not in data.official_email or '\n'in data.official_email):raise HTTPException(422,'Invalid business email')
    duplicate=select(HR.id).where(HR.company_id==company_id,HR.institution_id==actor.institution_id,HR.archived_at.is_(None))
    duplicate=duplicate.where(func.lower(HR.official_email)==data.official_email.lower())if data.official_email else duplicate.where(func.lower(HR.full_name)==data.full_name.lower())
    if await session.scalar(duplicate):raise HTTPException(409,'A matching HR contact already exists; import does not overwrite')
    row=HR(institution_id=actor.institution_id,company_id=company_id,record_version=1,**data.model_dump());session.add(row);await session.flush();ops.audit(session,request,actor,'contact.import',row);return row

@router.post('/contacts/preview')
async def contacts(request:Request,file:UploadFile=File(...),mapping:str=Form('{}'),actor=Depends(require('companies.write')),session=Depends(db)):
    from ..import_templates import mapped_rows
    source=await read_rows(file,keep_empty=True);rows=mapped_rows(source,operational_contract('contacts',source,mapping));errors=[];preview=[]
    savepoint=await session.begin_nested()
    try:
        for n,values in enumerate(rows,2):
            try:
                row=await apply_contact(session,actor,values,request);preview.append({'row':n,'name':row.full_name,'company_id':row.company_id})
            except HTTPException as error:errors.append({'row':n,'message':str(error.detail)})
    finally:await savepoint.rollback()
    if errors:return {'valid':False,'errors':errors,'preview':preview}
    token=GridToken(institution_id=actor.institution_id,user_id=actor.id,module='contacts_import',kind='import',payload={'rows':rows},fingerprint=secrets.token_hex(32),expires_at=now()+timedelta(minutes=5));session.add(token);await session.commit();return {'valid':True,'token':token.id,'preview':preview,'expires_at':token.expires_at}

@router.post('/contacts/{id}/confirm')
async def confirm_contacts(id:UUID,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    token=await ops.get(session,GridToken,str(id),actor,True)
    if token.user_id!=actor.id or token.module!='contacts_import':raise HTTPException(404,'Import not found')
    if token.used:return {'status':'completed','rows':len(token.payload['rows'])}
    if token.expires_at.replace(tzinfo=timezone.utc)<=now():raise HTTPException(409,'Import review expired')
    for row in token.payload['rows']:await apply_contact(session,actor,row,request)
    token.used=True;await session.commit();return {'status':'completed','rows':len(token.payload['rows'])}
