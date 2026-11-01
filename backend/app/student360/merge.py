"""Reviewed, institution-scoped student consolidation without deleting history."""
import hashlib
import json
from datetime import timedelta
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import Field
from sqlalchemy import select, update, func
from sqlalchemy.exc import IntegrityError
from ..core import Base, db
from ..models import Student, Audit, now
from ..security import require
from ..grids.models import GridToken
from .schemas import Strict, REGISTRY, Master, ALIASES
from . import service as svc

router=APIRouter(prefix='/api/v1/students',tags=['Reviewed student merge'],dependencies=[Depends(require('students.read'))])

class MergeInput(Strict):
    target_id: UUID
    reason: str=Field(min_length=5,max_length=1000)

def linked_tables():
    for table in Base.metadata.sorted_tables:
        if table.name=='students' or 'institution_id' not in table.c: continue
        for column in table.c:
            if any(fk.target_fullname=='students.id' for fk in column.foreign_keys):
                yield table,column

async def state(session,actor,source,target):
    counts={}; stamp=[]
    for table,column in linked_tables():
        cols=[table.c.id] if 'id' in table.c else [column]
        cols += [table.c[k] for k in ['record_version','updated_at'] if k in table.c]
        rows=(await session.execute(select(*cols).where(table.c.institution_id==actor.institution_id,column.in_([source.id,target.id])))).all()
        if rows: stamp.append((table.name,sorted([list(map(str,row)) for row in rows])))
        count=await session.scalar(select(func.count()).select_from(table).where(table.c.institution_id==actor.institution_id,column==source.id))
        if count: counts[table.name]=count
    fingerprint=hashlib.sha256(json.dumps([source.record_version,target.record_version,stamp],sort_keys=True).encode()).hexdigest()
    return counts,fingerprint

async def pair(session,actor,source_id,target_id):
    if str(source_id)==str(target_id): raise HTTPException(422,'Choose two different students')
    rows=(await session.scalars(select(Student).where(Student.institution_id==actor.institution_id,Student.id.in_([str(source_id),str(target_id)])).order_by(Student.id).with_for_update())).all()
    by_id={row.id:row for row in rows}
    if len(rows)!=2: raise HTTPException(404,'Student unavailable')
    source,target=by_id[str(source_id)],by_id[str(target_id)]
    if source.status=='archived' or target.status=='archived': raise HTTPException(409,'Choose two active profiles')
    if source.user_id and target.user_id and source.user_id!=target.user_id: raise HTTPException(409,'Separate login accounts require an administrator account review before merging')
    return source,target

async def move_links(session,actor,source,target):
    for table,column in linked_tables():
        await session.execute(update(table).where(table.c.institution_id==actor.institution_id,column==source.id).values({column.key:target.id}))

@router.get('/{id}/duplicates')
async def duplicates(id:UUID,actor=Depends(require('admin.write')),session=Depends(db)):
    source=await svc.student(session,str(id),actor)
    contacts=REGISTRY['contacts']
    values=list((await session.scalars(select(contacts.value).where(contacts.student_id==source.id,contacts.institution_id==actor.institution_id,contacts.archived_at.is_(None)))).all())
    normalize=lambda value: ''.join(str(value or '').casefold().split())
    query=select(Student).where(Student.institution_id==actor.institution_id,Student.id!=source.id,Student.status!='archived')
    shared=select(contacts.student_id).where(contacts.institution_id==actor.institution_id,contacts.archived_at.is_(None),contacts.value.in_(values))
    from sqlalchemy import or_
    query=query.where(or_(func.replace(func.lower(Student.full_name),' ','')==normalize(source.full_name),Student.id.in_(shared)))
    rows=(await session.scalars(query.order_by(Student.full_name).limit(50))).all()
    return {'source':{'id':source.id,'name':source.full_name,'student_code':source.student_code},'items':[{'id':r.id,'name':r.full_name,'student_code':r.student_code,'roll_number':r.roll_number,'reason':'Matching name' if normalize(r.full_name)==normalize(source.full_name) else 'Shared contact details'} for r in rows]}

@router.post('/{id}/merge/preview')
async def preview(id:UUID,data:MergeInput,actor=Depends(require('admin.write')),session=Depends(db)):
    source,target=await pair(session,actor,id,data.target_id)
    counts,fingerprint=await state(session,actor,source,target)
    fields=list(dict.fromkeys(['full_name',*[ALIASES.get(key,key) for key in Master.model_fields]]))
    conflicts=[{'field':key,'source':str(getattr(source,key,None) or ''),'target':str(getattr(target,key,None) or '')} for key in fields if getattr(source,key,None)!=getattr(target,key,None)]
    savepoint=await session.begin_nested()
    try: await move_links(session,actor,source,target)
    except IntegrityError as error:
        raise HTTPException(409,'These profiles contain conflicting unique academic or placement records. Resolve those records before merging; nothing was changed.') from error
    finally: await savepoint.rollback()
    token=GridToken(institution_id=actor.institution_id,user_id=actor.id,module='student-merge',kind='review',fingerprint=fingerprint,payload={'source_id':source.id,'target_id':target.id,'reason':data.reason},expires_at=now()+timedelta(minutes=10),used=False)
    session.add(token);await session.commit()
    return {'token':token.id,'source_name':source.full_name,'target_name':target.full_name,'counts':counts,'conflicts':conflicts,'notice':'The target profile keeps its personal and academic mappings. Linked records and placement history move to it. Source identifiers are retained as aliases; the source profile is archived, never deleted.'}

@router.post('/merge/{token_id}/confirm')
async def confirm(token_id:UUID,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    token=await session.scalar(select(GridToken).where(GridToken.id==str(token_id),GridToken.institution_id==actor.institution_id,GridToken.user_id==actor.id,GridToken.module=='student-merge',GridToken.expires_at>now()).with_for_update())
    if not token: raise HTTPException(404,'Merge review expired or unavailable')
    if token.used: return {'student_id':token.payload['target_id'],'already_committed':True}
    source,target=await pair(session,actor,token.payload['source_id'],token.payload['target_id'])
    counts,fingerprint=await state(session,actor,source,target)
    if fingerprint!=token.fingerprint: raise HTTPException(409,'A profile or linked record changed. Review the merge again.')
    try:
        await move_links(session,actor,source,target)
        aliases=list((target.identity or {}).get('merged_profiles',[]))
        aliases.append({'id':source.id,'student_code':source.student_code,'roll_number':source.roll_number,'registration_number':source.registration_number,'name':source.full_name})
        target.identity={**(target.identity or {}),'merged_profiles':aliases}
        if source.user_id and not target.user_id:
            user_id=source.user_id;source.user_id=None;await session.flush();target.user_id=user_id
        source.status='archived';source.archived_at=now();source.record_version=(source.record_version or 1)+1
        source.identity={**(source.identity or {}),'merged_into':target.id}
        target.record_version=(target.record_version or 1)+1
        token.used=True
        session.add(Audit(institution_id=actor.institution_id,actor_id=actor.id,action='student.merge',entity='students',entity_id=target.id,correlation_id=request.state.correlation_id,summary={**token.payload,'moved':counts}))
        await session.commit()
    except IntegrityError as error:
        await session.rollback();raise HTTPException(409,'A conflicting record was added. Review the merge again; nothing was changed.') from error
    return {'student_id':target.id,'archived_source_id':source.id,'moved':counts,'already_committed':False}
