from pathlib import Path
from datetime import timezone
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request, Query, UploadFile, File, Form
from sqlalchemy import select, func, or_
from ..core import db
from ..security import current, require, permissions
from ..models import Student, Company, now
from ..operations import service as ops
from ..student360.placement_models import Application, Offer, OfferDecision, JoiningStatus, JobRole, Drive
from ..student360.documents import store
from .models import OfferEvent, OfferLetter
from .schemas import OfferInput, StateInput
from . import service as svc
from ..database_security import commit_access_audit

router=APIRouter(prefix='/api/v1/lifecycle',tags=['Offers and joining'])

def safe_offer(row,staff):
    return {key:value for key,value in ops.raw(row).items()if staff or key not in {'authorized_notes','created_by','approved_by','released_by'}}

@router.get('/offers')
async def offers(drive_id:UUID|None=None,company_id:UUID|None=None,student_id:UUID|None=None,status:str='',q:str=Query('',max_length=200),page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(current),session=Depends(db)):
    staff='companies.read'in await permissions(session,actor)
    query=select(Offer,Student.full_name,Student.roll_number,JobRole.title,Company.name,Drive.id).join(Student,Student.id==Offer.student_id).join(Application,Application.id==Offer.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).where(Offer.institution_id==actor.institution_id)
    if not staff:query=query.where(Offer.student_id==(await svc.owner(session,actor)).id,Offer.released_by.is_not(None),Offer.status.not_in(['draft','approved']))
    elif student_id:query=query.where(Offer.student_id==str(student_id))
    if drive_id:query=query.where(Drive.id==str(drive_id))
    if company_id:query=query.where(Company.id==str(company_id))
    if status:query=query.where(Offer.status==status)
    if q:query=query.where(or_(Student.full_name.ilike('%'+q+'%'),Student.roll_number.ilike('%'+q+'%')))
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    rows=(await session.execute(query.order_by(Offer.offered_at.desc(),Offer.id).offset((page-1)*size).limit(size))).all()
    items=[]
    for row,name,roll,job,company,drive in rows:
        expired=row.status in {'released','viewed'} and row.acceptance_deadline and row.acceptance_deadline.replace(tzinfo=timezone.utc)<=now()
        reasons=[]
        if not staff and row.status in {'released','viewed'} and not expired:
            application=await ops.get(session,Application,row.application_id,actor)
            role=await ops.get(session,JobRole,application.job_role_id,actor)
            reasons=await svc.policy_reasons(session,actor,row.student_id,role,'accept',row.id)
        items.append({**safe_offer(row,staff),'student_name':name,'roll_number':roll,'job_title':job,'company_name':company,'drive_id':drive,'effective_status':'expired' if expired else row.status,'acceptance_blockers':reasons})
    return {'items':items,'total':total,'page':page,'staff':staff,'officer':'admin.write' in await permissions(session,actor)}


@router.post('/offers',status_code=201)
async def create_offer(data:OfferInput,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    row=await svc.prepare_offer(session,actor,data,request);await session.commit();return ops.raw(row)

@router.get('/offers/{id}')
async def detail(id:UUID,actor=Depends(current),session=Depends(db)):
    row=await svc.access(session,actor,Offer,str(id));staff='companies.read'in await permissions(session,actor)
    if not staff and (not row.released_by or row.status in {'draft','approved',None}):raise HTTPException(404,'Offer not released')
    events=(await session.scalars(select(OfferEvent).where(OfferEvent.offer_id==row.id,OfferEvent.institution_id==actor.institution_id).order_by(OfferEvent.created_at))).all()
    letters=(await session.scalars(select(OfferLetter).where(OfferLetter.offer_id==row.id).order_by(OfferLetter.version.desc()))).all()
    return {'offer':safe_offer(row,staff),'history':[{key:value for key,value in ops.raw(item).items()if staff or key not in {'actor_id','detail'}}for item in events],'letters':[{key:value for key,value in ops.raw(item).items()if key not in {'storage_key','uploaded_by'}}for item in letters],'can_download_letter':'admin.write'in await permissions(session,actor)or not staff,'joining_history':[{key:value for key,value in ops.raw(item).items()if key not in {'created_by'}}for item in(await session.scalars(select(JoiningStatus).where(JoiningStatus.offer_id==row.id).order_by(JoiningStatus.created_at))).all()]}

@router.patch('/offers/{id}')
async def edit_offer(id:UUID,data:OfferInput,request:Request,expected_version:int=Query(...,ge=1),actor=Depends(require('admin.write')),session=Depends(db)):
    row=await ops.get(session,Offer,str(id),actor,True)
    if row.status!='draft'or str(data.application_id)!=row.application_id:raise HTTPException(409,'Only draft terms may be edited without changing the application')
    if await session.scalar(select(OfferLetter.id).where(OfferLetter.offer_id==row.id)):raise HTTPException(409,'Draft already has an official letter; prepare a new offer to revise its terms')
    await ops.version(session,row,expected_version)
    for key,value in ops.values(data.model_dump()).items():setattr(row,key,value)
    ops.audit(session,request,actor,'offer.edit',row);await session.commit();return ops.raw(row)

@router.post('/offers/{id}/status')
async def status(id:UUID,data:StateInput,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    row=await svc.offer_state(session,actor,await ops.get(session,Offer,str(id),actor,True),data.status,data.expected_version,data.reason,request)
    await session.commit();return ops.raw(row)

@router.post('/offers/{id}/letter',status_code=201)
async def letter(id:UUID,request:Request,expected_version:int=Form(...),file:UploadFile=File(...),actor=Depends(require('admin.write')),session=Depends(db)):
    row=await ops.get(session,Offer,str(id),actor,True)
    if row.status!='draft':raise HTTPException(409,'Upload official letters while the offer is draft')
    await ops.version(session,row,expected_version)
    application = await ops.get(session, Application, row.application_id, actor)
    role = await ops.get(session, JobRole, application.job_role_id, actor)
    drive = await ops.get(session, Drive, role.drive_id, actor)
    if application.student_id != row.student_id:
        raise HTTPException(409, 'Offer and application students do not match')
    key,size,checksum,scan=await store(file, actor.institution_id, module='offers', record_type='offer', record_id=row.id, uploaded_by=actor.id, document_category='offer_letter', student_id=row.student_id, company_id=drive.company_id, placement_drive_id=drive.id, offer_id=row.id, operation_token=str(expected_version))
    try:
        number=(await session.scalar(select(func.max(OfferLetter.version)).where(OfferLetter.offer_id==row.id))or 0)+1
        document=OfferLetter(institution_id=actor.institution_id,offer_id=row.id,version=number,filename=Path(file.filename or 'offer.pdf').name[:200],storage_key=key,checksum=checksum,size_bytes=size,uploaded_by=actor.id)
        session.add(document);await session.flush();ops.audit(session,request,actor,'offer.letter',document,{'scan_status':scan});await session.commit()
    except Exception:
        from ..storage.service import remove
        await remove(key, actor.institution_id);raise
    return {'id':document.id,'version':number,'record_version':row.record_version,'filename':document.filename}

@router.get('/offers/{id}/letter')
async def download_letter(id:UUID,request:Request,version:int|None=None,preview:bool=False,actor=Depends(current),session=Depends(db)):
    row=await svc.access(session,actor,Offer,str(id))
    allowed=await permissions(session,actor)
    if 'companies.read'in allowed and 'admin.write'not in allowed:raise HTTPException(403,'Official letters require officer access')
    if 'companies.read'not in allowed and (not row.released_by or row.status in {'draft','approved',None}):raise HTTPException(404,'Offer not released')
    query=select(OfferLetter).where(OfferLetter.offer_id==row.id,OfferLetter.institution_id==actor.institution_id)
    if version:query=query.where(OfferLetter.version==version)
    document=await session.scalar(query.order_by(OfferLetter.version.desc()).limit(1))
    if not document:raise HTTPException(404,'Offer letter unavailable')
    ops.audit(session,request,actor,'offer.letter_preview' if preview else 'offer.letter_download',document);await commit_access_audit(session)
    from ..storage.service import file_response
    return await file_response(document.storage_key, actor.institution_id, document.filename, media_type='application/pdf', preview=preview)

@router.post('/offers/{id}/view')
async def viewed(id:UUID,request:Request,actor=Depends(current),session=Depends(db)):
    student=await svc.owner(session,actor);row=await ops.get(session,Offer,str(id),actor,True)
    if row.student_id!=student.id or not row.released_by or row.status in {'draft','approved',None}:raise HTTPException(404,'Offer not released')
    if row.status=='released':
        row.status='viewed';row.record_version=(row.record_version or 1)+1
        session.add(OfferEvent(institution_id=actor.institution_id,offer_id=row.id,actor_id=actor.id,previous_status='released',status='viewed',detail={}))
        ops.audit(session,request,actor,'offer.view',row)
    await session.commit();return safe_offer(row,False)

@router.post('/offers/{id}/decision')
async def decision(id:UUID,data:StateInput,request:Request,actor=Depends(current),session=Depends(db)):
    student=await svc.owner(session,actor);row=await ops.get(session,Offer,str(id),actor,True)
    if row.student_id!=student.id:raise HTTPException(404,'Offer not found')
    if data.status not in {'accepted','declined'}:raise HTTPException(422,'Accept or decline the released offer')
    if row.status==data.status:return safe_offer(row,False)
    if row.status not in {'released','viewed'}or not row.acceptance_deadline or row.acceptance_deadline.replace(tzinfo=timezone.utc)<=now():raise HTTPException(409,'Offer is expired, withdrawn or already decided')
    if data.status=='accepted':
        application=await ops.get(session,Application,row.application_id,actor);role=await ops.get(session,JobRole,application.job_role_id,actor)
        await svc.enforce_policy(session,actor,student.id,role,'accept',row.id)
    await ops.version(session,row,data.expected_version);previous=row.status;row.status=data.status
    session.add(OfferDecision(institution_id=actor.institution_id,student_id=student.id,offer_id=row.id,decision=data.status,decided_at=now()))
    session.add(OfferEvent(institution_id=actor.institution_id,offer_id=row.id,actor_id=actor.id,previous_status=previous,status=data.status,detail={}))
    ops.audit(session,request,actor,'offer.decision',row,{'decision':data.status});svc.notify(session,actor,'offer.'+data.status,row,{'student_id':student.id})
    await session.commit();return safe_offer(row,False)

@router.post('/offers/{id}/joining')
async def joining(id:UUID,data:dict,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    row=await ops.get(session,Offer,str(id),actor,True)
    target=data.get('status')
    if target not in {'joined','deferred','not_joined'}:raise HTTPException(422,'Choose joined, deferred or not joined')
    if row.status!='accepted':raise HTTPException(409,'Joining requires an accepted offer')
    from datetime import date
    try:joined_date=date.fromisoformat(data.get('joining_date',''))
    except ValueError:raise HTTPException(422,'Provide joining date as YYYY-MM-DD')
    if joined_date<row.offered_at:raise HTTPException(422,'Joining cannot precede offer date')
    await ops.version(session,row,data.get('expected_version'))
    session.add(JoiningStatus(institution_id=actor.institution_id,student_id=row.student_id,offer_id=row.id,status=target,joining_date=joined_date))
    previous=row.status
    if target=='joined':row.status='joined';row.joining_date=joined_date
    session.add(OfferEvent(institution_id=actor.institution_id,offer_id=row.id,actor_id=actor.id,previous_status=previous,status=target,detail={'joining_date':joined_date.isoformat()}))
    ops.audit(session,request,actor,'offer.joining',row,{'joining_status':target});svc.notify(session,actor,'offer.joining',row,{'student_id':row.student_id,'status':target})
    await session.commit();return ops.raw(row)
