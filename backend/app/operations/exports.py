import hashlib, json
import csv
import io
import uuid
from datetime import timedelta,timezone
from pathlib import Path
from fastapi import APIRouter,BackgroundTasks,Depends,HTTPException,Request
from openpyxl import Workbook
from sqlalchemy import select,func
from sqlalchemy.ext.asyncio import async_sessionmaker
from ..core import db,settings
from ..core import WorkerSession as Session,worker_engine as engine
from ..models import SECTION_MODELS,User,now
from ..security import require,permissions
from ..student360 import service as students
from .models import *
from . import service as svc

router=APIRouter(prefix='/api/v1/operations',tags=['Authorized placement exports'])
COLUMNS={'name','roll_number','student_code','department','graduation_year','class10_percentage','class12_percentage','diploma_percentage','degree_cgpa','active_backlogs','historical_backlogs','skills','eligibility_outcome','inclusion_status','override_reason','college_email','contact_number'}


@router.get('/export-sources')
async def sources(actor=Depends(require('reports.read')),session=Depends(db)):
    query=select(EligibilityRule,RuleSet.name,Drive.company_id).join(RuleSet,RuleSet.id==EligibilityRule.rule_set_id).join(JobRole,JobRole.id==EligibilityRule.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(EligibilityRule.institution_id==actor.institution_id,EligibilityRule.draft==False).order_by(EligibilityRule.created_at.desc()).limit(500)
    rows=(await session.execute(query)).all()
    shortlists=(await session.scalars(select(Shortlist).where(Shortlist.institution_id==actor.institution_id))).all()
    return {'rules':[{'id':row.id,'name':name,'version':row.version,'company_id':company_id}for row,name,company_id in rows],'shortlists':[svc.raw(row)for row in shortlists]}


async def run_export(id,bind):
    factory=async_sessionmaker(bind,expire_on_commit=False)
    async with factory()as session:
        job=await session.get(ExportJob,id)
        if not job or job.status!='queued':return
        if 'matching_run_id' in job.request_data or 'company_fit_query' in job.request_data:
            from ..matching.service import worker
            return await worker(id,bind)
        if job.request_data.get('grid_module'):
            from ..grids.worker import run
            return await run(id,bind)
        actor=await session.get(User,job.actor_id)
        if not actor or not actor.active or actor.institution_id!=job.institution_id or 'reports.read'not in await permissions(session,actor):
            job.status='failed';job.error='Export permission is no longer available';await session.commit();return
        try:
            from .export_authorization import authorize
            await authorize(session,actor,job.request_data['fields'],institution_id=job.institution_id)
            job.status='processing';await session.commit()
            fields=job.request_data['fields'];ids=job.request_data['evaluation_ids'];rows=[]
            evaluations=(await session.scalars(select(Evaluation).where(Evaluation.id.in_(ids),Evaluation.institution_id==job.institution_id))).all()
            contacts=defaultdict(dict)
            if set(fields)&{'college_email','contact_number'}:
                if not await students.is_officer(session,actor):raise ValueError('Personal contact export is not authorized')
                model=SECTION_MODELS['contacts'];items=(await session.scalars(select(model).where(model.institution_id==job.institution_id,model.student_id.in_([r.student_id for r in evaluations]),model.archived_at.is_(None)))).all()
                for contact in items:
                    if contact.contact_type=='email'and contact.label in {'college_email','institutional','college'}:contacts[contact.student_id]['college_email']=contact.value
                    if contact.contact_type=='phone'and contact.is_primary:contacts[contact.student_id]['contact_number']=contact.value
            def safe(value):
                if isinstance(value,list):value=', '.join(map(str,value))
                text=''if value is None else str(value)
                return "'"+text if text.startswith(('=','+','-','@','\t','\r'))else text
            for row in evaluations:
                override=job.request_data.get('overrides',{}).get(row.student_id)
                facts={**row.facts,**contacts[row.student_id],'eligibility_outcome':row.outcome,'inclusion_status':'officer_override'if override else'eligible','override_reason':override};rows.append([safe(facts.get(field))for field in fields])
                if len(rows)%1000==0:
                    job.progress_count=len(rows);await session.commit()
            folder=Path(settings().storage_path)/'exports';folder.mkdir(parents=True,exist_ok=True)
            key=str(uuid.uuid4())+'.'+job.request_data['format'];path=folder/key
            if job.request_data['format']=='csv':
                output=io.StringIO();writer=csv.writer(output);writer.writerow(fields);writer.writerows(rows);path.write_bytes(output.getvalue().encode('utf-8-sig'))
            else:
                book=Workbook();sheet=book.active;sheet.title='Eligible students';sheet.append(fields)
                for row in rows:sheet.append(row)
                sheet.freeze_panes='A2';sheet.auto_filter.ref=sheet.dimensions
                meta=book.create_sheet('Export metadata')
                for key_name,value in [('generated_at',now().isoformat()),('rule_version_id',job.request_data['rule_version_id']),('company_id',job.request_data['company_id']),('creator_id',actor.id),('student_count',len(rows))]:meta.append([key_name,str(value)])
                book.save(path)
            from ..storage.service import put
            try:
                key=await put(path.read_bytes(),job.institution_id,path.name,
                    'text/csv' if path.suffix=='.csv' else 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','exports',module='exports',record_type='export_job',record_id=job.id,uploaded_by=actor.id)
            finally:
                path.unlink(missing_ok=True)
            job.storage_key=key;job.row_count=len(rows);job.progress_count=len(rows);job.status='ready'
            session.add(ExportAudit(institution_id=job.institution_id,export_job_id=job.id,actor_id=actor.id,company_id=job.request_data['company_id'],rule_version_id=job.request_data['rule_version_id'],fields=fields,row_count=len(rows)))
            await session.commit()
        except Exception as error:
            await session.rollback();job=await session.get(ExportJob,id);job.status='failed';job.error=str(error.detail) if isinstance(error,HTTPException) else 'Export generation failed; check input and authorized fields';await session.commit()


from collections import defaultdict


async def resume_exports():
    import asyncio
    async with Session()as session:
        jobs=(await session.scalars(select(ExportJob).where(ExportJob.status.in_(['queued','processing']),ExportJob.expires_at>now()))).all()
        ids=[job.id for job in jobs]
        for job in jobs:job.status='queued'
        await session.commit()
    semaphore=asyncio.Semaphore(2)
    async def resume(id):
        async with semaphore:await run_export(id,engine)
    await asyncio.gather(*(resume(id)for id in ids))


async def purge_expired_exports(session):
    """Worker retention: trash new cloud files and clear snapshots; retain legacy source files."""
    from ..storage.service import remove
    jobs=(await session.scalars(select(ExportJob).where(ExportJob.expires_at<=now(),ExportJob.status!='expired').limit(100).with_for_update(skip_locked=True))).all()
    for job in jobs:
        if job.storage_key:
            await remove(job.storage_key,job.institution_id,'exports')
        job.storage_key=None;job.status='expired';job.request_data={}
    await session.commit()
    return len(jobs)


@router.post('/exports',status_code=202)
async def create_export(data:dict,request:Request,tasks:BackgroundTasks,actor=Depends(require('reports.read')),session=Depends(db)):
    fields=data.get('fields',['name','roll_number','department','graduation_year','degree_cgpa','active_backlogs'])
    if not isinstance(fields,list)or not fields or any(not isinstance(field,str)for field in fields) or set(fields)-COLUMNS or len(set(fields))!=len(fields):raise HTTPException(422,'Invalid export columns')
    from .export_authorization import authorize
    await authorize(session,actor,fields,institution_id=actor.institution_id)
    if set(fields)&{'college_email','contact_number'}and not await students.is_officer(session,actor):raise HTTPException(403,'Contact exports require explicit officer authorization')
    if data.get('format','xlsx')not in {'csv','xlsx'}:raise HTTPException(422,'Export format must be CSV or XLSX')
    overrides={}
    shortlist_id=data.get('shortlist_id');rule_id=data.get('rule_version_id')
    if shortlist_id:
        shortlist=await svc.get(session,Shortlist,shortlist_id,actor);rule_id=shortlist.rule_version_id
        members=(await session.scalars(select(ShortlistMember).where(ShortlistMember.shortlist_id==shortlist.id,ShortlistMember.removed==False))).all();evaluation_ids=[r.evaluation_id for r in members]
        overrides={r.student_id:r.override_reason for r in members if r.override_by and r.override_reason}
        if overrides:fields=list(dict.fromkeys(fields+['eligibility_outcome','inclusion_status','override_reason']))
    else:
        rule=await svc.get(session,EligibilityRule,rule_id,actor)
        ranked=select(Evaluation.id.label('id'),func.row_number().over(partition_by=Evaluation.student_id,order_by=Evaluation.evaluated_at.desc()).label('rank')).where(Evaluation.rule_id==rule.id,Evaluation.institution_id==actor.institution_id).subquery()
        evaluation_ids=(await session.scalars(select(Evaluation.id).join(ranked,Evaluation.id==ranked.c.id).where(ranked.c.rank==1,Evaluation.outcome=='eligible'))).all()
    query=select(Evaluation).where(Evaluation.id.in_(evaluation_ids),Evaluation.institution_id==actor.institution_id,__import__('sqlalchemy').or_(Evaluation.outcome=='eligible',Evaluation.student_id.in_(list(overrides))))
    filters=data.get('filters',{})
    if not isinstance(filters,dict)or set(filters)-{'q','department','batch','expression'}or any(not isinstance(value,str)or len(value)>500 for key,value in filters.items()if key!='expression'):raise HTTPException(422,'Invalid export filters')
    if filters.get('expression'):
        from ..lifecycle.filters import expression_filter
        query=query.where(expression_filter(Evaluation.facts,filters['expression']))
    if filters.get('q'):
        from sqlalchemy import or_
        query=query.where(or_(Evaluation.facts['name'].as_string().ilike('%'+filters['q']+'%'),Evaluation.facts['roll_number'].as_string().ilike('%'+filters['q']+'%')))
    if filters.get('department'):query=query.where(Evaluation.facts['department'].as_string()==filters['department'])
    if filters.get('batch'):query=query.where(Evaluation.facts['graduation_year'].as_string()==filters['batch'])
    if data.get('student_ids'):query=query.where(Evaluation.student_id.in_([students.valid_id(value)for value in data['student_ids']]))
    rows=(await session.scalars(query)).all()
    if not rows:raise HTTPException(422,'No eligible students match this export')
    rule=await svc.get(session,EligibilityRule,rule_id,actor);role=await svc.get(session,JobRole,rule.job_role_id,actor);drive=await svc.get(session,Drive,role.drive_id,actor)
    filename='eligible-students-'+now().strftime('%Y%m%d-%H%M%S')+'.'+data.get('format','xlsx')
    fingerprint=hashlib.sha256(json.dumps({'evaluations':sorted(r.id for r in rows),'fields':fields,'format':data.get('format','xlsx'),'overrides':overrides},sort_keys=True).encode()).hexdigest()
    if data.get('expected_fingerprint') and data['expected_fingerprint']!=fingerprint:raise HTTPException(409,'Export selection changed after preview; preview the current selection again')
    if data.get('preview_only') is True:
        return {'status':'preview','fingerprint':fingerprint,'row_count':len(rows),'filename':filename,'fields':fields,'preview':[{field:({**r.facts,'eligibility_outcome':r.outcome,'inclusion_status':'officer_override'if r.student_id in overrides else'eligible','override_reason':overrides.get(r.student_id)}).get(field)for field in fields}for r in rows[:5]]}
    row=ExportJob(institution_id=actor.institution_id,actor_id=actor.id,shortlist_id=shortlist_id,filename=filename,expires_at=now()+timedelta(hours=24),
        request_data={'fields':fields,'format':data.get('format','xlsx'),'evaluation_ids':[r.id for r in rows],'rule_version_id':rule.id,'company_id':drive.company_id,'overrides':overrides})
    session.add(row);await session.flush();svc.audit(session,request,actor,'export.queue',row,{'row_count':len(rows),'fields':fields});await session.commit()
    tasks.add_task(run_export,row.id,engine if settings().worker_database_url else session.bind)
    return {'id':row.id,'status':'queued','row_count':len(rows),'filename':filename,'generated_at':row.created_at,'fields':fields,'preview':[{field:r.facts.get(field)for field in fields}for r in rows[:5]]}


@router.get('/exports')
async def exports(actor=Depends(require('reports.read')),session=Depends(db)):
    rows=(await session.scalars(select(ExportJob).where(ExportJob.institution_id==actor.institution_id,ExportJob.actor_id==actor.id,ExportJob.request_data['matching_run_id'].as_string().is_(None),ExportJob.request_data['company_fit_query'].as_string().is_(None)).order_by(ExportJob.created_at.desc()).limit(100))).all()
    return {'items':[{key:value for key,value in svc.raw(row).items()if key not in {'storage_key','request_data'}}for row in rows]}


@router.get('/exports/{id}/download')
async def download_export(id:str,actor=Depends(require('reports.read')),session=Depends(db)):
    row=await svc.get(session,ExportJob,id,actor)
    if 'matching_run_id' in row.request_data or 'company_fit_query' in row.request_data:raise HTTPException(404,'This background task is not an export file')
    if row.actor_id!=actor.id and not await students.is_officer(session,actor):raise HTTPException(404,'Export not found')
    if row.status!='ready'or row.expires_at.replace(tzinfo=timezone.utc)<now():raise HTTPException(409,'Export is not ready or has expired')
    from .export_authorization import authorize
    await authorize(session,actor,row.request_data['fields'],row.request_data.get('grid_module'),row.institution_id,row.request_data)
    from ..storage.service import file_response
    return await file_response(row.storage_key,actor.institution_id,row.filename,'text/csv'if row.filename.endswith('.csv')else'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','exports')


@router.post('/export-templates')
async def template(data:dict,actor=Depends(require('companies.write')),session=Depends(db)):
    await svc.get(session,Company,data.get('company_id'),actor)
    if not data.get('name')or not isinstance(data.get('fields'),list)or set(data['fields'])-COLUMNS:raise HTTPException(422,'Valid template name and fields required')
    row=ExportTemplate(institution_id=actor.institution_id,company_id=data['company_id'],name=str(data['name'])[:160],fields=data['fields']);session.add(row);await session.commit();return svc.raw(row)


@router.get('/export-templates')
async def templates(actor=Depends(require('reports.read')),session=Depends(db)):
    return {'items':[svc.raw(row)for row in(await session.scalars(select(ExportTemplate).where(ExportTemplate.institution_id==actor.institution_id))).all()],'columns':sorted(COLUMNS)}
