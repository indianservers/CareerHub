"""Officer outreach: every external action is explicit and snapshot-approved."""
import hashlib,hmac,json,re,uuid
from datetime import datetime,timedelta,timezone
from uuid import UUID
from fastapi import APIRouter,Depends,HTTPException,Request,Query
from pydantic import Field
from sqlalchemy import select,func,or_,delete,extract
from ..core import db,settings
from ..models import Company,User,Institution,Department,now
from ..security import require,permissions
from ..operations import service as ops
from ..operations import crm
from ..operations.models import HR,RelationshipEvent,CRMFollowUp,CalendarEvent,JobOpening,Drive,DriveEvent,Shortlist,ExportJob
from ..operations.schemas import DriveInput
from ..communications.models import MessageDelivery,MessageBatch,MessageTemplate,ChannelConfiguration
from ..matching import service as matching
from ..matching.models import Requirement,Version,Run
from ..discovery.models import Prospect,Source
from ..discovery.router import get,scope,version
from ..discovery.schemas import Strict
from .models import Opportunity,Draft,Approval,Submission,MessageEvent,Watchlist,Alert
from .schemas import *
from . import service as svc

router=APIRouter(prefix='/api/v1/outreach',tags=['Connected placement outreach'])
def public(row):return ops.jsonable(ops.raw(row))
async def reader(actor=Depends(require('companies.read'))):return actor
async def manager(actor=Depends(require('companies.write'))):return actor
def safe_delivery(row):
    data=public(row);data.pop('provider_payload',None);data['recipient']=(row.provider_payload or {}).get('recipient');data['mode']=(row.provider_payload or {}).get('snapshot',{}).get('mode');data['attachments']=(row.provider_payload or {}).get('snapshot',{}).get('attachments',[]);return data
async def opportunity_public(session,actor,row):
    company=await get(session,Company,row.company_id,actor);owner=await get(session,User,row.owner_id,actor)
    last=await session.scalar(select(func.max(RelationshipEvent.occurred_at)).where(scope(RelationshipEvent,actor),RelationshipEvent.opportunity_id==row.id))
    return {**public(row),'company_name':company.name,'owner_name':owner.name,'last_activity':last}

async def matching_available(session,actor):
    if 'students.read' not in await permissions(session,actor):return False
    try:await matching.access(session,actor);return True
    except HTTPException as error:
        if error.status_code==403:return False
        raise

@router.get('/catalog')
async def catalog(actor=Depends(reader),session=Depends(db)):
    base=await crm.catalog(actor,session)
    contacts=(await session.scalars(select(HR).where(scope(HR,actor),HR.archived_at.is_(None)).order_by(HR.full_name).limit(2000))).all()
    requirements=(await session.scalars(select(Requirement).where(scope(Requirement,actor)).order_by(Requirement.updated_at.desc()).limit(1000))).all()
    shortlists=[]
    if await matching_available(session,actor):
        shortlists=[public(x) for x in (await session.scalars(select(Shortlist).where(scope(Shortlist,actor),Shortlist.match_run_id.is_not(None)).order_by(Shortlist.updated_at.desc()).limit(500))).all()]
    from ..discovery.models import SavedSearch
    prospects=(await session.scalars(select(Prospect).where(scope(Prospect,actor)).order_by(Prospect.created_at.desc()).limit(500))).all()
    searches=(await session.scalars(select(SavedSearch).where(scope(SavedSearch,actor),SavedSearch.user_id==actor.id,SavedSearch.deleted.is_(False)))).all()
    watch_targets=[{'kind':'company','id':c['id'],'name':c['name']} for c in base['companies']]+[{'kind':'contact','id':c.id,'name':c.full_name} for c in contacts]+[{'kind':'requirement','id':r.id,'name':r.title} for r in requirements]+[{'kind':'prospect','id':p.id,'name':p.name} for p in prospects]+[{'kind':'saved_search','id':r.id,'name':r.name} for r in searches]
    return {**base,'departments':[{'id':x.id,'name':x.name} for x in (await session.scalars(select(Department).where(scope(Department,actor)))).all()],'drives':[{'id':x.id,'name':x.title} for x in (await session.scalars(select(Drive).where(scope(Drive,actor)).order_by(Drive.created_at.desc()).limit(1000))).all()],'watch_targets':watch_targets,'contacts':[{'id':x.id,'name':x.full_name,'company_id':x.company_id,'email':x.official_email,'do_not_contact':bool(x.do_not_contact)} for x in contacts],'requirements':[{'id':x.id,'name':x.title,'company_id':x.company_id,'status':x.status} for x in requirements],'shortlists':shortlists,'stages':STAGES,'templates':[public(t) for t in (await session.scalars(select(MessageTemplate).where(scope(MessageTemplate,actor),MessageTemplate.purpose.is_not(None)))).all()]}

@router.get('/opportunities')
async def opportunities(q:str=Query('',max_length=200),sort:str='updated_at',direction:str='desc',stage:str='',industry:str='',company_type:str='',location:str='',hiring_year:int|None=None,owner_id:UUID|None=None,company_id:UUID|None=None,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),actor=Depends(reader),session=Depends(db)):
    query=select(Opportunity).join(Company,Company.id==Opportunity.company_id).where(scope(Opportunity,actor),scope(Company,actor))
    if q:query=query.where(or_(Opportunity.title.ilike('%'+q+'%'),Company.name.ilike('%'+q+'%')))
    if stage:query=query.where(Opportunity.stage==stage)
    if industry:query=query.where(Company.industry==industry)
    if company_type:query=query.where(Company.sector==company_type)
    if location:query=query.where(Company.headquarters==location)
    if hiring_year:query=query.where(extract('year',Opportunity.due_at)==hiring_year)
    if owner_id:query=query.where(Opportunity.owner_id==str(owner_id))
    if company_id:query=query.where(Opportunity.company_id==str(company_id))
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    grouped=(await session.execute(select(Opportunity.stage,func.count()).where(Opportunity.id.in_(query.with_only_columns(Opportunity.id))).group_by(Opportunity.stage))).all()
    counts=dict(grouped)
    interested=await session.scalar(select(func.count(func.distinct(Opportunity.company_id))).where(Opportunity.id.in_(query.with_only_columns(Opportunity.id)),Opportunity.stage.in_(['replied','meeting_planned','drive_planned','hiring_in_progress','relationship_active'])))
    openings=select(Requirement.job_opening_id).where(scope(Requirement,actor),Requirement.id.in_(query.with_only_columns(Opportunity.requirement_id)))
    expected=await session.scalar(select(func.coalesce(func.sum(JobOpening.vacancies),0)).where(scope(JobOpening,actor),JobOpening.id.in_(openings),JobOpening.status!='closed'))
    companies=(await session.scalars(select(Company).where(scope(Company,actor),Company.archived_at.is_(None)))).all()
    years=(await session.scalars(select(extract('year',Opportunity.due_at)).where(scope(Opportunity,actor),Opportunity.due_at.is_not(None)).distinct())).all()
    ordering={'title':Opportunity.title,'company_name':Company.name,'stage':Opportunity.stage,'owner_name':User.name,'next_action':Opportunity.next_action,'due_at':Opportunity.due_at,'last_activity':Opportunity.updated_at,'updated_at':Opportunity.updated_at}
    if sort not in ordering or direction not in {'asc','desc','none'}:raise HTTPException(422,'Choose a supported opportunity sort')
    if sort=='owner_name':query=query.join(User,User.id==Opportunity.owner_id).where(scope(User,actor))
    column=ordering[sort] if direction!='none' else Opportunity.updated_at
    rows=(await session.scalars(query.order_by(column.asc().nulls_last() if direction=='asc' else column.desc().nulls_last(),Opportunity.id).offset((page-1)*size).limit(size))).all()
    return {'items':[await opportunity_public(session,actor,r) for r in rows],'total':total,'page':page,'stages':STAGES,'metrics':{'total':total,'active':sum(v for k,v in counts.items() if k not in {'researching','ready_to_contact','closed'}),'interested':interested,'expected':expected},'filter_options':{'industry':sorted({c.industry for c in companies if c.industry}),'company_type':sorted({c.sector for c in companies if c.sector}),'location':sorted({c.headquarters for c in companies if c.headquarters}),'hiring_year':sorted({int(y) for y in years if y})}}

async def save_opportunity(session,actor,data,row=None,demo=False):
    company=await svc.check_links(session,actor,data)
    if str(data.owner_id or actor.id)!=actor.id and 'admin.write' not in await permissions(session,actor):raise HTTPException(403,'Assistants can prepare opportunities owned by themselves')
    duplicate=await session.scalar(select(Opportunity).where(scope(Opportunity,actor),Opportunity.company_id==company.id,Opportunity.stage!='closed',Opportunity.id!=(row.id if row else str(uuid.uuid4()))))
    if duplicate and not data.acknowledge_duplicate:raise HTTPException(409,{'message':'An active opportunity already exists; review it or explicitly acknowledge a separate opportunity.','opportunity_id':duplicate.id})
    if row:
        await version(session,row,data.expected_version)
        if row.company_id!=company.id:raise HTTPException(422,'Create a new opportunity for a different company')
    else:
        prospects=(await session.scalars(select(Prospect).where(scope(Prospect,actor),Prospect.company_id==company.id).order_by(Prospect.created_at))).all()
        sources=(await session.scalars(select(Source).where(scope(Source,actor),Source.prospect_id.in_([p.id for p in prospects])).order_by(Source.fetched_at,Source.id))).all()
        attribution={'first_source':sources[0].provider if sources else 'manual','prospect_ids':[p.id for p in prospects],'sources':[{'id':s.id,'provider':s.provider,'url':s.source_url,'observed_at':s.fetched_at.isoformat()} for s in sources],'notice':'First recorded source attribution; later sources remain evidence, not causal placement attribution.'}
        row=Opportunity(institution_id=actor.institution_id,created_by=actor.id,stage='researching',attribution=attribution,record_version=1,demo=demo);session.add(row)
    for key,value in data.model_dump(mode='json',exclude={'expected_version','acknowledge_duplicate','owner_id'}).items():setattr(row,key,datetime.fromisoformat(value) if key=='due_at' and value else value)
    row.owner_id=str(data.owner_id or actor.id);await session.flush();svc.activity(session,actor,row,'opportunity.saved','Opportunity saved; no communication or meeting is implied');return row

@router.post('/opportunities',status_code=201)
async def create_opportunity(data:OpportunityInput,request:Request,actor=Depends(manager),session=Depends(db)):
    row=await save_opportunity(session,actor,data);ops.audit(session,request,actor,'opportunity.create',row);await session.commit();return await opportunity_public(session,actor,row)
@router.put('/opportunities/{id}')
async def edit_opportunity(id:UUID,data:OpportunityInput,request:Request,actor=Depends(manager),session=Depends(db)):
    row=await save_opportunity(session,actor,data,await get(session,Opportunity,str(id),actor,True));ops.audit(session,request,actor,'opportunity.edit',row);await session.commit();return await opportunity_public(session,actor,row)
@router.get('/opportunities/{id}')
async def opportunity_detail(id:UUID,actor=Depends(reader),session=Depends(db)):
    row=await get(session,Opportunity,str(id),actor);result=await opportunity_public(session,actor,row)
    prospects=select(Prospect.id).where(scope(Prospect,actor),Prospect.company_id==row.company_id)
    result['current_sources']=[{'id':x.id,'provider':x.provider,'url':x.source_url,'observed_at':x.fetched_at} for x in (await session.scalars(select(Source).where(scope(Source,actor),Source.prospect_id.in_(prospects)).order_by(Source.fetched_at))).all()]
    result['contacts']=[public(c) for c in (await session.scalars(select(HR).where(scope(HR,actor),HR.id.in_(row.contact_ids)))).all()]
    result['history']=[public(e) for e in (await session.scalars(select(RelationshipEvent).where(scope(RelationshipEvent,actor),RelationshipEvent.opportunity_id==row.id).order_by(RelationshipEvent.created_at.desc()).limit(100))).all()]
    for key,model in [('drafts',Draft),('meetings',CalendarEvent),('follow_ups',CRMFollowUp)]:result[key]=[public(x) for x in (await session.scalars(select(model).where(scope(model,actor),model.opportunity_id==row.id).order_by(model.created_at.desc()).limit(100))).all()]
    result['submissions']=[]
    if await matching_available(session,actor):
        result['submissions']=[public(x) for x in (await session.scalars(select(Submission).where(scope(Submission,actor),Submission.opportunity_id==row.id).order_by(Submission.created_at.desc()).limit(50))).all()]
    result['messages']=[safe_delivery(m) for m in (await session.scalars(select(MessageDelivery).join(Draft,Draft.id==MessageDelivery.outreach_draft_id).where(scope(MessageDelivery,actor),scope(Draft,actor),Draft.opportunity_id==row.id).order_by(MessageDelivery.created_at.desc()).limit(100))).all()]
    result['duplicate_outreach_warnings']=await svc.recent(session,actor,row)
    result['outcomes_url']='/drives/'+row.drive_id if row.drive_id else None
    result['actual_events_notice']='Pipeline stages describe the relationship. Sends, replies, meetings, offers, acceptance and joining come from separate records.'
    return result
@router.post('/opportunities/{id}/stage')
async def stage(id:UUID,data:StageInput,actor=Depends(manager),session=Depends(db)):
    row=await get(session,Opportunity,str(id),actor,True);await version(session,row,data.expected_version)
    if data.stage=='closed' and not data.reason.strip():raise HTTPException(422,'Closure reason required')
    old=row.stage;row.stage=data.stage;row.closure_reason=data.reason if data.stage=='closed' else None
    svc.activity(session,actor,row,'opportunity.stage',data.reason,{'previous':old,'stage':data.stage,'actual_event':False});await session.commit();return await opportunity_public(session,actor,row)
@router.post('/opportunities/{id}/events',status_code=201)
async def event(id:UUID,data:EventInput,actor=Depends(manager),session=Depends(db)):
    op=await get(session,Opportunity,str(id),actor,True)
    if data.occurred_at>now()+timedelta(minutes=5):raise HTTPException(422,'A recorded event cannot be in the future')
    if data.contact_id and str(data.contact_id) not in op.contact_ids:raise HTTPException(422,'Contact must be linked to the opportunity')
    fingerprint=svc.digest(data.model_dump(mode='json',exclude={'request_key'}));previous=await session.scalar(select(RelationshipEvent).where(scope(RelationshipEvent,actor),RelationshipEvent.actor_id==actor.id,RelationshipEvent.request_key==data.request_key))
    if previous:
        if previous.opportunity_id!=op.id or previous.details.get('fingerprint')!=fingerprint:raise HTTPException(409,'Event retry differs from the recorded event')
        return public(previous)
    kind='outreach.reply_received' if data.kind=='reply_received' else data.kind
    row=svc.activity(session,actor,op,kind,data.notes,{'method':'manual','fingerprint':fingerprint,'contact_id':str(data.contact_id) if data.contact_id else None});row.request_key=data.request_key;row.occurred_at=data.occurred_at;await session.commit();return public(row)

async def draft_references(session,actor,op,data):
    if data.submission_id:
        row=await get(session,Submission,str(data.submission_id),actor)
        if row.opportunity_id!=op.id:raise HTTPException(422,'Candidate submission belongs to another opportunity')
        await matching.access(session,actor)
    if data.meeting_id:
        row=await get(session,CalendarEvent,str(data.meeting_id),actor)
        if row.opportunity_id!=op.id:raise HTTPException(422,'Meeting belongs to another opportunity')

@router.post('/opportunities/{id}/drafts',status_code=201)
async def create_draft(id:UUID,data:DraftInput,actor=Depends(manager),session=Depends(db)):
    op=await get(session,Opportunity,str(id),actor)
    if data.template_id:
        template=await get(session,MessageTemplate,str(data.template_id),actor)
        if not template.approved or template.purpose!=data.purpose:raise HTTPException(409,'Choose an approved template for this purpose')
    await draft_references(session,actor,op,data)
    await svc.destinations(session,actor,op,[str(x) for x in data.contact_ids])
    row=Draft(institution_id=actor.institution_id,opportunity_id=op.id,actor_id=actor.id,**{**data.model_dump(mode='json',exclude={'expected_version'}),'body':svc.sanitize(data.body)})
    session.add(row);await session.flush();svc.activity(session,actor,op,'outreach.draft','Outreach draft saved; no send requested',{'draft_id':row.id});await session.commit();return public(row)
@router.put('/drafts/{id}')
async def edit_draft(id:UUID,data:DraftInput,actor=Depends(manager),session=Depends(db)):
    row=await get(session,Draft,str(id),actor,True);await version(session,row,data.expected_version);op=await get(session,Opportunity,row.opportunity_id,actor)
    await draft_references(session,actor,op,data)
    await svc.destinations(session,actor,op,[str(x) for x in data.contact_ids])
    deliveries=(await session.scalars(select(MessageDelivery).where(scope(MessageDelivery,actor),MessageDelivery.outreach_draft_id==row.id).with_for_update())).all()
    if any(d.status=='submitting' for d in deliveries):raise HTTPException(409,'A send is in flight; wait for its result before editing')
    for d in deliveries:
        if d.status=='queued':d.status='cancelled';d.error_code='draft_edited'
    if data.template_id:
        template=await get(session,MessageTemplate,str(data.template_id),actor)
        if not template.approved or template.purpose!=data.purpose:raise HTTPException(409,'Approved template required')
    for key,value in data.model_dump(mode='json',exclude={'expected_version'}).items():setattr(row,key,svc.sanitize(value) if key=='body' else value)
    row.status='draft';row.review_notes='';svc.activity(session,actor,op,'outreach.edited','Approval invalidated by draft edit',{'draft_id':row.id,'version':row.record_version});await session.commit();return public(row)
@router.get('/drafts/{id}/preview')
async def draft_preview(id:UUID,actor=Depends(reader),session=Depends(db)):
    row=await get(session,Draft,str(id),actor);return {**public(row),'preview':await svc.preview(session,actor,row),'approvals':[public(a) for a in (await session.scalars(select(Approval).where(scope(Approval,actor),Approval.draft_id==row.id).order_by(Approval.created_at.desc()))).all()]}
@router.post('/drafts/{id}/review')
async def review(id:UUID,data:Review,actor=Depends(manager),session=Depends(db)):
    row=await get(session,Draft,str(id),actor,True)
    if row.record_version!=data.expected_version:raise HTTPException(409,'Draft changed; reload before review')
    op=await get(session,Opportunity,row.opportunity_id,actor)
    if data.action=='approve':
        await svc.permission(session,actor,'outreach.approve');snapshot=await svc.preview(session,actor,row)
        existing=await session.scalar(select(Approval).where(scope(Approval,actor),Approval.draft_id==row.id,Approval.draft_version==row.record_version))
        if existing and existing.fingerprint!=snapshot['fingerprint']:raise HTTPException(409,'Dependencies changed after approval; save a new draft version before approving again')
        if not existing:session.add(Approval(institution_id=actor.institution_id,draft_id=row.id,draft_version=row.record_version,actor_id=actor.id,fingerprint=snapshot['fingerprint'],snapshot=snapshot,reason=data.reason))
        row.status='approved'
    else:
        if data.action=='return':
            await svc.permission(session,actor,'outreach.approve');row.record_version+=1
        row.status='review' if data.action=='request_review' else 'draft'
    row.review_notes=data.reason;svc.activity(session,actor,op,'outreach.'+data.action,data.reason,{'draft_id':row.id,'version':row.record_version});await session.commit();return public(row)
@router.post('/drafts/{id}/send',status_code=202)
async def send(id:UUID,data:Send,request:Request,actor=Depends(require('outreach.send')),session=Depends(db)):
    row=await get(session,Draft,str(id),actor,True);batch=await svc.queue(session,actor,row,data,request);return {'batch_id':batch.id,'status':batch.status,'mode':batch.audience['mode'],'notice':'Queued is not sent, accepted, delivered or replied. Local mode captures messages only.'}
@router.post('/drafts/{id}/cancel')
async def cancel(id:UUID,actor=Depends(require('outreach.send')),session=Depends(db)):
    draft=await get(session,Draft,str(id),actor,True);rows=(await session.scalars(select(MessageDelivery).where(scope(MessageDelivery,actor),MessageDelivery.outreach_draft_id==draft.id,MessageDelivery.status=='queued').with_for_update())).all()
    for row in rows:row.status='cancelled';row.error_code='user_cancelled'
    op=await get(session,Opportunity,draft.opportunity_id,actor);svc.activity(session,actor,op,'outreach.cancelled','Unsent queued messages cancelled',{'count':len(rows),'draft_id':draft.id});await session.commit();return {'cancelled':len(rows),'notice':'Accepted or uncertain messages cannot be recalled.'}

@router.post('/opportunities/{id}/submissions',status_code=201)
async def submission_preview(id:UUID,data:SubmissionInput,actor=Depends(manager),session=Depends(db)):
    op=await get(session,Opportunity,str(id),actor);row,missing=await svc.prepare_submission(session,actor,op,data);await session.commit();return {**public(row),'missing_consent_ids':missing,'shareable':not missing,'notice':'Preview only. No public recruiter link exists. An exact, expiring private export must be explicitly approved and attached.'}
@router.get('/submissions/{id}')
async def submission(id:UUID,actor=Depends(reader),session=Depends(db)):
    await matching.access(session,actor);row=await get(session,Submission,str(id),actor);missing=await svc.submission_current(session,actor,row)
    job=await get(session,ExportJob,row.export_job_id,actor) if row.export_job_id else None
    return {**public(row),'missing_consent_ids':missing,'export_status':job.status if job else None,'export_filename':job.filename if job else None,'download':('/api/v1/operations/exports/'+job.id+'/download') if job else None}
@router.post('/submissions/{id}/approve')
async def approve_submission(id:UUID,request:Request,actor=Depends(require('outreach.share')),session=Depends(db)):
    await svc.permission(session,actor,'matching.export');row=await get(session,Submission,str(id),actor,True)
    if await svc.submission_current(session,actor,row):raise HTTPException(409,'Recorded recruiter-sharing consent is required for every selected student')
    if row.export_job_id:return public(row)
    job=ExportJob(institution_id=actor.institution_id,actor_id=actor.id,filename='candidate-submission-'+row.id+'.csv',row_count=len(row.snapshot['rows']),progress_count=0,status='queued',expires_at=now()+timedelta(hours=24),request_data={'grid_module':'placement-matching','format':'csv','fields':row.snapshot['fields'],'rows':row.snapshot['rows'],'source_match_run':row.snapshot['run_id'],'candidate_submission_id':row.id})
    session.add(job);await session.flush();row.export_job_id=job.id;row.status='approved';ops.audit(session,request,actor,'outreach.submission_approved',row,{'fields':row.snapshot['fields'],'students':len(row.snapshot['rows'])});await session.commit();matching.dispatch(job.id);return public(row)
@router.post('/submissions/{id}/revoke')
async def revoke_submission(id:UUID,actor=Depends(require('outreach.share')),session=Depends(db)):
    row=await get(session,Submission,str(id),actor,True);row.revoked_at=now();row.status='revoked'
    if row.export_job_id:
        job=await get(session,ExportJob,row.export_job_id,actor,True);job.expires_at=now();job.status='expired'
    await session.commit();return {'status':'revoked','notice':'Future attachment sends/downloads are blocked. Copies already received cannot be recalled.'}

@router.post('/opportunities/{id}/follow-ups',status_code=201)
async def create_follow(id:UUID,data:FollowInput,actor=Depends(manager),session=Depends(db)):
    op=await get(session,Opportunity,str(id),actor)
    if data.contact_id and str(data.contact_id) not in op.contact_ids:raise HTTPException(422,'Link this contact to the opportunity first')
    assigned=str(data.assigned_to) if data.assigned_to else actor.id
    row=await crm.make_followup(session,actor,crm.FollowInput(company_id=op.company_id,contact_id=data.contact_id,title=data.title,due_at=data.due_at,assigned_to=assigned,priority=data.priority,notes=data.notes))
    row.opportunity_id=op.id;await session.commit();return public(row)
@router.get('/follow-ups')
async def follow_queue(view:str='today',page:int=Query(1,ge=1),actor=Depends(reader),session=Depends(db)):
    start,end,_=await crm.local_day(session,actor)
    q=select(CRMFollowUp).where(scope(CRMFollowUp,actor))
    if view=='unassigned':q=q.where(CRMFollowUp.assigned_to.is_(None),CRMFollowUp.status=='pending')
    else:q=q.where(crm.follow_condition(view,start,end))
    total=await session.scalar(select(func.count()).select_from(q.subquery()));rows=(await session.scalars(q.order_by(CRMFollowUp.due_at,CRMFollowUp.id).offset((page-1)*20).limit(20))).all();items=[]
    for row in rows:
        company=await get(session,Company,row.company_id,actor);items.append({**public(row),'company_name':company.name,'recent_communication':[public(e) for e in (await session.scalars(select(RelationshipEvent).where(scope(RelationshipEvent,actor),RelationshipEvent.company_id==company.id).order_by(RelationshipEvent.created_at.desc()).limit(3))).all()]})
    return {'items':items,'total':total,'page':page}

class FollowAction(Strict):
    expected_version:int=Field(ge=1)
    action:Literal['complete','cancel','reschedule','snooze','reassign','unassign']
    due_at:datetime|None=None
    assigned_to:UUID|None=None
    notes:str=Field(default='',max_length=5000)
@router.post('/follow-ups/{id}/action')
async def follow_action(id:UUID,data:FollowAction,request:Request,actor=Depends(manager),session=Depends(db)):
    if data.action=='unassign':
        if 'admin.write' not in await permissions(session,actor):raise HTTPException(403,'Only officers can unassign a follow-up')
        row=await get(session,CRMFollowUp,str(id),actor,True);await version(session,row,data.expected_version);row.assigned_to=None;await session.commit();return public(row)
    if data.action=='reassign' and not data.assigned_to:raise HTTPException(422,'Choose an assigned owner')
    fields={'expected_version':data.expected_version,'action':'reschedule' if data.action=='snooze' else 'edit' if data.action=='reassign' else data.action,'notes':data.notes}
    if data.due_at:fields['due_at']=data.due_at
    if data.assigned_to:fields['assigned_to']=data.assigned_to
    return await crm.change_followup(id,crm.FollowChange.model_validate(fields),request,actor,session)

@router.post('/opportunities/{id}/meetings',status_code=201)
async def create_meeting(id:UUID,data:MeetingInput,actor=Depends(manager),session=Depends(db)):
    op=await get(session,Opportunity,str(id),actor,True)
    existing=await session.scalar(select(CalendarEvent).where(scope(CalendarEvent,actor),CalendarEvent.request_key==data.request_key))
    if existing:
        if existing.opportunity_id!=op.id:raise HTTPException(409,'Meeting request key belongs to another opportunity')
        comparable={'title':existing.title,'starts_at':existing.starts_at,'ends_at':existing.ends_at,'timezone':existing.timezone,'contact_ids':(existing.participants or {}).get('contact_ids',[]),'user_ids':(existing.participants or {}).get('user_ids',[]),'location':existing.location or '', 'notes':existing.notes or '', 'outcome':existing.outcome or '', 'status':existing.status}
        requested=data.model_dump(exclude={'request_key','expected_version','meeting_url'})
        requested['location']=data.meeting_url or data.location
        normalize=lambda value: value.replace(tzinfo=timezone.utc).isoformat() if isinstance(value,datetime) and value.tzinfo is None else value.astimezone(timezone.utc).isoformat() if isinstance(value,datetime) else sorted(str(x) for x in value) if isinstance(value,list) else value
        if any(normalize(comparable[k])!=normalize(v) for k,v in requested.items()):raise HTTPException(409,'Meeting request key already used for different details')
        return public(existing)
    return await save_meeting(session,actor,op,data)
async def save_meeting(session,actor,op,data,row=None):
    if any(str(id) not in op.contact_ids for id in data.contact_ids):raise HTTPException(422,'Link meeting contacts to the opportunity first')
    for id in data.user_ids:await crm.staff(session,actor,str(id))
    await ops.lock_calendar(session,actor)
    if data.status not in {'cancelled','completed'}:
        collisions=await ops.conflicts(session,actor,data.starts_at,data.ends_at,[],op.owner_id,row.id if row else None)
        if collisions:raise HTTPException(409,{'message':'Coordinator calendar conflict','conflicts':[public(x) for x in collisions]})
    if row:await version(session,row,data.expected_version)
    else:row=CalendarEvent(institution_id=actor.institution_id,company_id=op.company_id,opportunity_id=op.id,drive_id=op.drive_id,event_type='outreach_meeting',record_version=1,department_ids=[],resource_ids=[],request_key=data.request_key);session.add(row)
    row.title=data.title;row.starts_at=data.starts_at;row.ends_at=data.ends_at;row.timezone=data.timezone;row.location=data.meeting_url or data.location;row.notes=data.notes;row.outcome=data.outcome;row.status=data.status;row.coordinator_id=op.owner_id;row.hr_contact_id=str(data.contact_ids[0]) if data.contact_ids else None;row.participants={'contact_ids':[str(x) for x in data.contact_ids],'user_ids':[str(x) for x in data.user_ids]};row.invitation_state='internal_only'
    await session.flush();svc.activity(session,actor,op,'meeting.'+data.status,'Internal meeting saved; no invitation was sent',{'event_id':row.id,'timezone':row.timezone,'starts_at':row.starts_at.isoformat()});await session.commit();return public(row)
@router.put('/meetings/{id}')
async def edit_meeting(id:UUID,data:MeetingInput,actor=Depends(manager),session=Depends(db)):
    row=await get(session,CalendarEvent,str(id),actor,True)
    if not row.opportunity_id:raise HTTPException(404,'Use the recruitment calendar for drive events')
    return await save_meeting(session,actor,await get(session,Opportunity,row.opportunity_id,actor),data,row)

class Handoff(Strict):
    expected_version:int=Field(ge=1)
    drive_id:UUID|None=None
    drive:DriveInput|None=None
@router.post('/opportunities/{id}/drive')
async def drive_handoff(id:UUID,data:Handoff,request:Request,actor=Depends(manager),session=Depends(db)):
    op=await get(session,Opportunity,str(id),actor,True)
    if op.drive_id:return {'drive_id':op.drive_id,'reused':True}
    await version(session,op,data.expected_version)
    requirement=await get(session,Requirement,op.requirement_id,actor) if op.requirement_id else None
    if requirement and requirement.status!='approved':raise HTTPException(409,'Approve the hiring requirement before drive handoff')
    if op.shortlist_id:
        await matching.access(session,actor);shortlist=await get(session,Shortlist,op.shortlist_id,actor);run=await get(session,Run,shortlist.match_run_id,actor)
        if (await matching.stale(session,actor,run))['stale']:raise HTTPException(409,'Shortlist is stale; recompute and link a current shortlist')
    if data.drive_id:
        drive=await get(session,Drive,str(data.drive_id),actor)
        if drive.company_id!=op.company_id:raise HTTPException(422,'Drive company does not match')
    else:
        if not data.drive or str(data.drive.company_id)!=op.company_id:raise HTTPException(422,'Review company, contacts, owner and dates before creating a drive')
        values=ops.values(data.drive.model_dump());await ops.links(session,actor,values,op.company_id)
        drive=Drive(institution_id=actor.institution_id,created_by=actor.id,updated_by=actor.id,record_version=1,**values);session.add(drive);await session.flush();ops.audit(session,request,actor,'drive.create_from_outreach',drive)
    linked=await session.scalar(select(Opportunity.id).where(scope(Opportunity,actor),Opportunity.drive_id==drive.id,Opportunity.id!=op.id))
    if linked:raise HTTPException(409,'This drive is already linked to another outreach opportunity')
    session.add(DriveEvent(institution_id=actor.institution_id,drive_id=drive.id,actor_id=actor.id,event_type='outreach.handoff',detail=ops.jsonable({'opportunity_id':op.id,'requirement_id':op.requirement_id,'shortlist_id':op.shortlist_id,'attribution':op.attribution,'contact_ids':op.contact_ids,'owner_id':op.owner_id,'notes':op.notes,'handed_off_at':now()})))
    op.drive_id=drive.id;svc.activity(session,actor,op,'drive.created','Opportunity linked to recruitment drive; no invitations or applications inferred',{'drive_id':drive.id,'requirement_id':op.requirement_id,'shortlist_id':op.shortlist_id});await session.commit();return {'drive_id':drive.id,'reused':False}

@router.get('/integrations')
async def integrations(actor=Depends(reader),session=Depends(db)):
    config=await svc.channel(session,actor);return {'email':config,'authorized_sender':settings().smtp_sender or None,'policy':await svc.policy(session,actor),'capabilities':{'transactional_outbound':'Existing SMTP integration','connected_mailbox':False,'reply_sync':False,'delivery_webhooks':False,'calendar_provider':False,'internal_calendar':True,'manual_reply_logging':True,'test_transport':True},'external_enabled':settings().external_delivery_enabled,'smtp_configured':bool(settings().smtp_host and settings().smtp_sender),'ai_configured':bool(settings().matching_ai_url or settings().discovery_ai_url),'demo_enabled':settings().outreach_demo and settings().environment!='production','notice':'Local/test mode captures messages only. SMTP acceptance does not prove delivery, a reply, meeting attendance or joining. No OAuth/mailbox tokens are requested; existing SMTP credentials remain server-only.'}
@router.put('/integrations')
async def configure(data:Policy,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    institution=await session.scalar(select(Institution).where(Institution.id==actor.institution_id).with_for_update());old=await svc.policy(session,actor)
    if data.expected_version!=old['version']:raise HTTPException(409,'Configuration changed; reload')
    if data.mode=='external' and (not settings().external_delivery_enabled or not settings().smtp_host or data.sender!=settings().smtp_sender):raise HTTPException(503,'Configure the existing SMTP transport and its exact authorized sender on the server first')
    institution.config={**(institution.config or {}),'outreach':{**data.model_dump(exclude={'sender','mode','enabled','expected_version'}),'version':old['version']+1}}
    channel=await session.scalar(select(ChannelConfiguration).where(scope(ChannelConfiguration,actor),ChannelConfiguration.channel=='email'))
    if not channel:channel=ChannelConfiguration(institution_id=actor.institution_id,channel='email',record_version=1);session.add(channel)
    else:channel.record_version+=1
    channel.mode=data.mode;channel.enabled=data.enabled;channel.sender=data.sender;ops.audit(session,request,actor,'outreach.configuration',institution);await session.commit();return await integrations(actor,session)
@router.post('/templates/initialize')
async def initialize_templates(actor=Depends(require('outreach.approve')),session=Depends(db)):
    defaults={'introduction':('Placement introduction from {college_name}','<p>Dear {contact_name},</p><p>We are contacting {company_name} from {college_name} to explore suitable placement discussions.</p>'),'campus_proposal':('Campus recruitment discussion','<p>Dear {contact_name},</p><p>Would {company_name} be open to discussing a campus recruitment process with {college_name}?</p>'),'internship_proposal':('Internship discussion','<p>Dear {contact_name},</p><p>We would like to discuss internship requirements and an appropriate review process with {company_name}.</p>'),'follow_up':('Following up on our placement discussion','<p>Dear {contact_name},</p><p>Please let us know whether a placement discussion would be appropriate. No hiring commitment is assumed.</p>'),'meeting_request':('Placement meeting request','<p>Dear {contact_name},</p><p>Please review the proposed meeting details. This invitation does not confirm attendance.</p>'),'candidate_submission':('Reviewed candidates for {role_title}','<p>Dear {contact_name},</p><p>{student_strengths}</p><p>Please review the exact attached fields and let us know your next steps.</p>')}
    for purpose,(subject,body) in defaults.items():
        key='outreach_'+purpose
        if not await session.scalar(select(MessageTemplate.id).where(scope(MessageTemplate,actor),MessageTemplate.key==key,MessageTemplate.channel=='email')):session.add(MessageTemplate(institution_id=actor.institution_id,key=key,purpose=purpose,name=purpose.replace('_',' ').title(),channel='email',subject=subject,body=body,approved=True,record_version=1))
    await session.commit();return {'initialized':True,'notice':'Reusable factual templates approved. Every message still needs its own exact audience/content approval.'}

class Suggestion(Strict):
    subject:str=Field(max_length=200)
    body:str=Field(max_length=15000)
    uncertainties:list[str]=Field(default_factory=list,max_length=20)
@router.post('/opportunities/{id}/suggest-text')
async def suggest(id:UUID,data:dict,actor=Depends(manager),session=Depends(db)):
    from ..matching import ai
    op=await get(session,Opportunity,str(id),actor);company=await get(session,Company,op.company_id,actor);institution=await session.get(Institution,actor.institution_id)
    payload={'company':{'name':company.name,'industry':company.industry,'description':company.description},'college_name':institution.name,'purpose':data.get('purpose','introduction'),'constraints':'Use only these source facts. Do not invent relationships, hiring promises, achievements, accreditation, salaries or statistics. No student personal data or resumes. Produce a draft suggestion only.'}
    if op.requirement_id:
        r=await get(session,Requirement,op.requirement_id,actor)
        if r.status=='approved':payload['approved_requirement']=(await matching.latest(session,actor,r,True)).data
    proposal=await ai.request(session,actor,'draft_placement_outreach',payload,Suggestion);return {**proposal.model_dump(),'body':svc.sanitize(proposal.body),'applied':False,'notice':'AI proposal only; edit, review and approve separately. No communication was sent.'}

class Suppression(Strict):
    do_not_contact:bool
    reason:str=Field(min_length=3,max_length=1000)
@router.post('/contacts/{id}/suppression')
async def suppress(id:UUID,data:Suppression,actor=Depends(require('outreach.approve')),session=Depends(db)):
    row=await get(session,HR,str(id),actor,True);row.do_not_contact=data.do_not_contact;row.record_version=(row.record_version or 0)+1
    crm.add_event(session,actor,row.company_id,row.id,'contact.suppression',data.reason,{'do_not_contact':data.do_not_contact});await session.commit();return {'do_not_contact':row.do_not_contact}

@router.get('/watchlists')
async def watchlists(actor=Depends(reader),session=Depends(db)):
    rows=(await session.scalars(select(Watchlist).where(scope(Watchlist,actor),Watchlist.user_id==actor.id).order_by(Watchlist.created_at.desc()).limit(200))).all();return {'items':[public(r) for r in rows]}
@router.post('/watchlists',status_code=201)
async def watch(data:WatchInput,actor=Depends(reader),session=Depends(db)):
    from .watches import snapshot
    if data.kind=='saved_search':
        from ..discovery.models import SavedSearch
        saved=await get(session,SavedSearch,str(data.target_id),actor)
        if saved.user_id!=actor.id:raise HTTPException(404,'Choose your own saved search')
    label,baseline=await snapshot(session,actor,data.kind,str(data.target_id))
    existing=await session.scalar(select(Watchlist).where(scope(Watchlist,actor),Watchlist.user_id==actor.id,Watchlist.kind==data.kind,Watchlist.target_id==str(data.target_id)))
    if existing:return public(existing)
    row=Watchlist(institution_id=actor.institution_id,user_id=actor.id,kind=data.kind,target_id=str(data.target_id),label=label,baseline=baseline,frequency_hours=data.frequency_hours,paused=data.paused,in_app=data.in_app,digest=data.digest,next_check_at=now()+timedelta(hours=data.frequency_hours),checked_at=now(),record_version=1);session.add(row);await session.commit();return public(row)
@router.put('/watchlists/{id}')
async def update_watch(id:UUID,data:WatchInput,actor=Depends(reader),session=Depends(db)):
    row=await get(session,Watchlist,str(id),actor,True)
    if row.user_id!=actor.id:raise HTTPException(404,'Watchlist unavailable')
    if row.kind!=data.kind or row.target_id!=str(data.target_id):raise HTTPException(422,'Create a new watch for a different target')
    await version(session,row,data.expected_version)
    for key in ['frequency_hours','paused','in_app','digest']:setattr(row,key,getattr(data,key))
    row.next_check_at=now()+timedelta(hours=row.frequency_hours);row.failures=0;row.error=None;await session.commit();return public(row)
@router.post('/watchlists/{id}/check')
async def check_watch(id:UUID,actor=Depends(reader),session=Depends(db)):
    row=await get(session,Watchlist,str(id),actor,True)
    if row.user_id!=actor.id:raise HTTPException(404,'Watchlist unavailable')
    if row.checked_at and row.checked_at.replace(tzinfo=timezone.utc)>now()-timedelta(minutes=15):raise HTTPException(429,'Manual checks are limited to one per 15 minutes',headers={'Retry-After':'900'})
    row.paused=False;row.next_check_at=now();await session.commit();return {'queued':True,'notice':'The existing CRM scheduler performs bounded checks; no external message is sent.'}
@router.get('/alerts')
async def alerts(unread:bool=False,page:int=Query(1,ge=1),actor=Depends(reader),session=Depends(db)):
    query=select(Alert).where(scope(Alert,actor),Alert.user_id==actor.id)
    if unread:query=query.where(Alert.read_at.is_(None))
    total=await session.scalar(select(func.count()).select_from(query.subquery()));rows=(await session.scalars(query.order_by(Alert.created_at.desc()).offset((page-1)*20).limit(20))).all();return {'items':[public(x) for x in rows],'total':total,'page':page}
@router.post('/alerts/{id}/read')
async def read_alert(id:UUID,actor=Depends(reader),session=Depends(db)):
    row=await get(session,Alert,str(id),actor)
    if row.user_id!=actor.id:raise HTTPException(404,'Alert unavailable')
    row.read_at=now()
    for delivery in (await session.scalars(select(MessageDelivery).where(scope(MessageDelivery,actor),MessageDelivery.alert_id==row.id,MessageDelivery.user_id==actor.id))).all():delivery.read_at=row.read_at
    await session.commit();return {'read':True}

@router.post('/test-webhook')
async def test_webhook(request:Request,session=Depends(db)):
    if settings().environment=='production' or not settings().outreach_demo:raise HTTPException(404,'Test transport endpoint unavailable')
    secret=settings().outreach_test_webhook_secret
    if not secret:raise HTTPException(503,'Configure the local test webhook secret')
    raw=await request.body()
    if len(raw)>10000:raise HTTPException(413,'Event too large')
    stamp=request.headers.get('x-outreach-timestamp','');signature=request.headers.get('x-outreach-signature','')
    try:
        if abs(now().timestamp()-int(stamp))>180:raise ValueError()
    except ValueError:raise HTTPException(401,'Invalid event timestamp')
    expected=hmac.new(secret.get_secret_value().encode(),stamp.encode()+b'.'+raw,hashlib.sha256).hexdigest()
    if not hmac.compare_digest(signature,expected):raise HTTPException(401,'Invalid event signature')
    try:data=json.loads(raw);identity=str(data['event_id']);delivery_id=str(UUID(data['delivery_id']));kind=data['state']
    except (ValueError,KeyError,TypeError):raise HTTPException(422,'Invalid test event')
    if not 1<=len(identity)<=100 or kind not in {'test_delivered','test_bounced','test_reply'}:raise HTTPException(422,'Unsupported test event')
    row=await session.scalar(select(MessageDelivery).where(MessageDelivery.id==delivery_id).with_for_update())
    if not row or not row.outreach_draft_id or (row.provider_payload or {}).get('snapshot',{}).get('mode')!='local':raise HTTPException(404,'Local delivery unavailable')
    prior=await session.scalar(select(MessageEvent).where(MessageEvent.institution_id==row.institution_id,MessageEvent.identity=='test-webhook:'+identity))
    if prior:return {'received':True,'duplicate':True}
    session.add(MessageEvent(institution_id=row.institution_id,delivery_id=row.id,identity='test-webhook:'+identity,kind=kind,evidence={'source':'signed synthetic test event','observed_at':now().isoformat()}))
    if kind!='test_reply':row.status=kind
    await session.commit();return {'received':True,'duplicate':False,'notice':'Synthetic test evidence only; never counted as a real reply or delivery.'}

@router.post('/demo')
async def demo(request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    from .demo import seed
    return await seed(session,actor,request)
