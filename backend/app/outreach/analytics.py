"""Traceable outreach cohorts and distinct-student recruitment outcomes."""
from datetime import date,datetime,time,timezone,timedelta
from uuid import UUID
from fastapi import APIRouter,Depends,Query,HTTPException
from pydantic import Field
from sqlalchemy import select,func,distinct,and_,or_,String,Date
from ..core import db
from ..models import Company,Student,Department
from ..security import require
from ..operations.models import HR,RelationshipEvent,CRMFollowUp,Drive,JobRole,ShortlistMember,CalendarEvent
from ..student360.placement_models import Offer,Interview,Attendance,Application
from ..communications.models import MessageDelivery,MessageBatch
from ..discovery.models import Prospect,Source,Usage as DiscoveryUsage
from ..recruiters.models import Usage as RecruiterUsage
from ..matching.models import AIUsage
from ..matching.service import access
from ..discovery.router import scope
from ..discovery.schemas import Strict
from .models import Opportunity,MessageEvent,Draft

router=APIRouter(prefix='/api/v1/outreach/analytics',tags=['Attributed placement analytics'])
class Filters(Strict):
    date_from:date|None=None
    date_to:date|None=None
    department_id:UUID|None=None
    graduation_year:int|None=Field(default=None,ge=1900,le=2200)
    company_id:UUID|None=None
    industry:str=Field(default='',max_length=120)
    owner_id:UUID|None=None
    source:str=Field(default='',max_length=80)
    requirement_id:UUID|None=None
    drive_id:UUID|None=None

DEFINITIONS={
 'companies_discovered':'Unique saved company prospects with retained discovery-source evidence, saved in the selected date cohort. Unsaved search impressions are unavailable.',
 'prospects_saved':'Saved prospect records in the selected date cohort.',
 'prospects_converted':'Prospects in the selected saved-date cohort that currently link to a CRM company.',
 'contacts_added':'Distinct CRM HR contacts created in the selected date window and company scope.',
 'companies_contacted':'Distinct opportunity companies with a real SMTP-accepted outreach event in the selected opportunity cohort. Test captures and stage changes are excluded.',
 'opportunities_contacted':'Opportunities in the selected created-date cohort with a real SMTP-accepted outreach event.',
 'replies_received':'Contacted opportunities with an explicitly attributable manual reply record. SMTP cannot synchronize replies; test webhook replies are excluded.',
 'meetings_recorded':'Internal outreach calendar records created in the selected window; scheduled/draft events do not prove attendance.',
 'drives_created':'Actual drive records created in the selected date window and filter scope, including drafts.',
 'students_interviewed':'Unique students with present/late attendance on an interview scheduled in the selected date window.',
 'students_offered':'Unique students with a released, viewed, accepted, declined or joined offer issued in the selected date window. Draft approvals are excluded.',
 'offers_issued':'Total released/viewed/accepted/declined/joined offer records, not unique students.',
 'accepted_offers':'Total currently accepted/joined offers in the selected issued-date cohort; acceptance does not prove joining.',
 'joined_placed_students':'Unique students with confirmed joined status on an issued offer in the selected date cohort. Never inferred from a relationship stage or acceptance.',
 'test_messages':'Locally captured test messages only; excluded from real outreach/reply/placement conversion.',
}

async def build(session,actor,f):
    await access(session,actor)
    if f.date_from and f.date_to and f.date_from>f.date_to:raise HTTPException(422,'Start date must precede end date')
    def period(column):
        clauses=[]
        if f.date_from:clauses.append(column>=f.date_from if isinstance(column.type,Date) else column>=datetime.combine(f.date_from,time.min,timezone.utc))
        if f.date_to:clauses.append(column<=f.date_to if isinstance(column.type,Date) else column<datetime.combine(f.date_to+timedelta(days=1),time.min,timezone.utc))
        return clauses
    companies=select(Company.id).where(scope(Company,actor),Company.archived_at.is_(None))
    if f.company_id:companies=companies.where(Company.id==str(f.company_id))
    if f.industry:companies=companies.where(Company.industry==f.industry)
    students=select(Student.id).where(scope(Student,actor),Student.archived_at.is_(None))
    if f.department_id:students=students.where(Student.department_id==str(f.department_id))
    if f.graduation_year:students=students.where(Student.expected_graduation_year==f.graduation_year)
    ops=select(Opportunity.id).where(scope(Opportunity,actor),Opportunity.company_id.in_(companies),*period(Opportunity.created_at))
    if f.owner_id:ops=ops.where(Opportunity.owner_id==str(f.owner_id))
    if f.source:ops=ops.where(func.coalesce(Opportunity.attribution['first_source'].as_string(),'unattributed')==f.source)
    if f.requirement_id:ops=ops.where(Opportunity.requirement_id==str(f.requirement_id))
    if f.drive_id:ops=ops.where(Opportunity.drive_id==str(f.drive_id))
    if f.department_id or f.graduation_year:
        applications=select(Application.id).join(JobRole,JobRole.id==Application.job_role_id).where(scope(Application,actor),scope(JobRole,actor),Application.student_id.in_(students),JobRole.drive_id==Opportunity.drive_id).exists()
        members=select(ShortlistMember.id).where(scope(ShortlistMember,actor),ShortlistMember.shortlist_id==Opportunity.shortlist_id,ShortlistMember.student_id.in_(students),ShortlistMember.removed.is_(False)).exists()
        ops=ops.where(or_(applications,members))
    op_companies=select(Opportunity.company_id).where(scope(Opportunity,actor),Opportunity.id.in_(ops))
    drive_scope=select(Drive.id).where(scope(Drive,actor),Drive.company_id.in_(companies))
    if f.drive_id:drive_scope=drive_scope.where(Drive.id==str(f.drive_id))
    if f.owner_id or f.source or f.requirement_id or f.department_id or f.graduation_year:drive_scope=drive_scope.where(Drive.id.in_(select(Opportunity.drive_id).where(scope(Opportunity,actor),Opportunity.id.in_(ops))))
    roles=select(JobRole.id).where(scope(JobRole,actor),JobRole.drive_id.in_(drive_scope))
    accepted=select(MessageDelivery.id).where(scope(MessageDelivery,actor),MessageDelivery.outreach_draft_id.is_not(None),select(MessageEvent.id).where(scope(MessageEvent,actor),MessageEvent.delivery_id==MessageDelivery.id,MessageEvent.kind=='accepted').exists())
    contacted=select(Draft.opportunity_id).join(MessageDelivery,MessageDelivery.outreach_draft_id==Draft.id).where(scope(Draft,actor),scope(MessageDelivery,actor),Draft.opportunity_id.in_(ops),MessageDelivery.id.in_(accepted)).distinct()
    replied=select(RelationshipEvent.opportunity_id).where(scope(RelationshipEvent,actor),RelationshipEvent.opportunity_id.in_(contacted),RelationshipEvent.event_type=='outreach.reply_received').distinct()
    def labeled(model,label,conditions):return select(model.id.label('id'),label.label('label')).where(*conditions)
    prospects=select(Prospect.id).where(scope(Prospect,actor),*period(Prospect.created_at))
    if f.company_id or f.industry:prospects=prospects.where(Prospect.company_id.in_(companies))
    if f.owner_id:prospects=prospects.where(Prospect.owner_id==str(f.owner_id))
    if f.source:prospects=prospects.where(select(Source.id).where(scope(Source,actor),Source.prospect_id==Prospect.id,Source.provider==f.source).exists())
    offered_conditions=[scope(Offer,actor),Offer.student_id.in_(students),Offer.application_id.in_(select(Application.id).where(scope(Application,actor),Application.job_role_id.in_(roles))),Offer.status.in_(['released','viewed','accepted','declined','joined']),Offer.released_by.is_not(None),*period(Offer.offered_at)]
    interviews=select(Interview.student_id).join(Attendance,Attendance.interview_id==Interview.id).where(scope(Interview,actor),scope(Attendance,actor),Interview.student_id.in_(students),Interview.application_id.in_(select(Application.id).where(scope(Application,actor),Application.job_role_id.in_(roles))),Attendance.status.in_(['present','late']),*period(Interview.scheduled_at)).distinct()
    offered=select(Offer.student_id).where(*offered_conditions).distinct()
    student_rows=lambda ids:select(Student.id.label('id'),Student.full_name.label('label')).where(scope(Student,actor),Student.id.in_(ids))
    queries={
      'companies_discovered':labeled(Prospect,Prospect.name,[scope(Prospect,actor),Prospect.id.in_(prospects),select(Source.id).where(scope(Source,actor),Source.prospect_id==Prospect.id).exists()]),
      'prospects_saved':labeled(Prospect,Prospect.name,[scope(Prospect,actor),Prospect.id.in_(prospects)]),
      'prospects_converted':labeled(Prospect,Prospect.name,[scope(Prospect,actor),Prospect.id.in_(prospects),Prospect.company_id.is_not(None)]),
      'contacts_added':labeled(HR,HR.full_name,[scope(HR,actor),HR.company_id.in_(companies),HR.archived_at.is_(None),*period(HR.created_at)]),
      'companies_contacted':labeled(Company,Company.name,[scope(Company,actor),Company.id.in_(select(Opportunity.company_id).where(scope(Opportunity,actor),Opportunity.id.in_(contacted)))]),
      'opportunities_contacted':labeled(Opportunity,Opportunity.title,[scope(Opportunity,actor),Opportunity.id.in_(contacted)]),
      'replies_received':labeled(Opportunity,Opportunity.title,[scope(Opportunity,actor),Opportunity.id.in_(replied)]),
      'meetings_recorded':labeled(CalendarEvent,CalendarEvent.title,[CalendarEvent.institution_id==actor.institution_id,CalendarEvent.opportunity_id.in_(ops),*period(CalendarEvent.created_at)]),
      'drives_created':labeled(Drive,Drive.title,[scope(Drive,actor),Drive.id.in_(drive_scope),*period(Drive.created_at)]),
      'students_interviewed':student_rows(interviews),
      'students_offered':student_rows(offered),
      'offers_issued':labeled(Offer,func.cast(Offer.id,String),offered_conditions),
      'accepted_offers':labeled(Offer,func.cast(Offer.id,String),[*offered_conditions,Offer.status.in_(['accepted','joined'])]),
      'joined_placed_students':student_rows(select(Offer.student_id).where(*offered_conditions,Offer.status=='joined').distinct()),
      'test_messages':labeled(MessageDelivery,MessageDelivery.subject,[scope(MessageDelivery,actor),MessageDelivery.outreach_draft_id.in_(select(Draft.id).where(scope(Draft,actor),Draft.opportunity_id.in_(ops))),MessageDelivery.status.in_(['test_accepted','test_delivered','test_bounced'])]),
    }
    return queries,ops,drive_scope,period,interviews,offered

@router.get('')
async def analytics(f:Filters=Depends(),actor=Depends(require('reports.read')),session=Depends(db)):
    queries,ops,drives,period,interviews,offered=await build(session,actor,f)
    metrics={key:await session.scalar(select(func.count()).select_from(query.subquery())) or 0 for key,query in queries.items()}
    contacted=metrics['opportunities_contacted'];attended=metrics['students_interviewed'];supported_offers=await session.scalar(select(func.count()).select_from(select(Student.id).where(scope(Student,actor),Student.id.in_(interviews),Student.id.in_(offered)).subquery())) or 0
    ratios={'reply_rate':{'numerator':metrics['replies_received'],'denominator':contacted,'percent':round(100*metrics['replies_received']/contacted,2) if contacted else None,'definition':'Attributable replies / opportunities with real accepted outreach in the selected created-date cohort.'},'offer_rate':{'numerator':supported_offers,'denominator':attended,'percent':round(100*supported_offers/attended,2) if attended else None,'definition':'Interview-attended students who also have issued offers / distinct interview-attended students. Unlinked/missing attendance is excluded from the numerator.'}}
    sources=[];source_key=Opportunity.attribution['first_source'].as_string()
    for source,op_count in (await session.execute(select(source_key,func.count()).where(scope(Opportunity,actor),Opportunity.id.in_(ops)).group_by(source_key))).all():
        source_drives=select(Opportunity.drive_id).where(scope(Opportunity,actor),Opportunity.id.in_(ops),Opportunity.attribution['first_source'].as_string()==source)
        source_queries,*_=await build(session,actor,f.model_copy(update={'source':source or 'unattributed'}))
        joined=await session.scalar(select(func.count()).select_from(source_queries['joined_placed_students'].subquery())) or 0
        sources.append({'source':source or 'unattributed','opportunities':op_count,'joined_students':joined,'drill_metric':'joined_placed_students'})
    aging=[]
    from ..models import now
    for label,low,high in [('upcoming',None,0),('0–7 days',0,7),('8–30 days',7,30),('over 30 days',30,None)]:
        conditions=[scope(CRMFollowUp,actor),CRMFollowUp.opportunity_id.in_(ops),CRMFollowUp.status=='pending']
        if label=='upcoming':conditions.append(CRMFollowUp.due_at>=now())
        else:
            conditions.append(CRMFollowUp.due_at<now()-timedelta(days=low))
            if high:conditions.append(CRMFollowUp.due_at>=now()-timedelta(days=high))
        aging.append({'label':label,'count':await session.scalar(select(func.count()).select_from(CRMFollowUp).where(*conditions)) or 0,'drill_url':'/placement/follow-ups'})
    branch=[]
    joined_ids=select(queries['joined_placed_students'].subquery().c.id)
    for department,id,count in (await session.execute(select(Department.name,Student.department_id,func.count()).select_from(Student).outerjoin(Department,Department.id==Student.department_id).where(scope(Student,actor),Student.id.in_(joined_ids)).group_by(Department.name,Student.department_id))).all():branch.append({'branch':department or 'Unknown','department_id':id,'joined_students':count})
    month_key=func.substr(func.cast(RelationshipEvent.occurred_at,String),1,7)
    engagement=[{'period':str(month),'events':count} for month,count in (await session.execute(select(month_key,func.count()).where(scope(RelationshipEvent,actor),RelationshipEvent.opportunity_id.in_(ops),RelationshipEvent.event_type.in_(['outreach.accepted','outreach.reply_received']),*period(RelationshipEvent.occurred_at)).group_by(month_key).order_by(month_key))).all()]
    usage=[]
    for model,kind in [(DiscoveryUsage,'Company provider requests'),(RecruiterUsage,'Recruiter enrichment/search/verification'),(AIUsage,'Structured AI calls')]:
        counts=(await session.execute(select(model.status,func.count()).where(scope(model,actor),*period(model.created_at)).group_by(model.status))).all();usage.append({'kind':kind,'count':sum(n for _,n in counts),'states':dict(counts),'known_cost':None,'cost_label':'Cost unavailable; usage counts only'})
    usage.append({'kind':'Outreach messages in cohort','count':await session.scalar(select(func.count()).select_from(MessageDelivery).join(Draft,Draft.id==MessageDelivery.outreach_draft_id).where(scope(MessageDelivery,actor),scope(Draft,actor),Draft.opportunity_id.in_(ops))),'known_cost':None,'cost_label':'SMTP/test transport does not supply billing data'})
    return {'metrics':metrics,'definitions':DEFINITIONS,'ratios':ratios,'charts':{'funnel':[{'metric':key,'count':metrics[key]} for key in ['opportunities_contacted','replies_received','meetings_recorded','drives_created','students_interviewed','offers_issued','joined_placed_students']],'source_outcomes':sources,'engagement':engagement,'follow_up_aging':aging,'joined_by_branch':branch},'usage':usage,'usage_scope':'Provider/AI counts are tenant-wide within the date window; company/owner/branch attribution is not invented for provider bills.','filter_notice':'Outreach uses opportunity created-date cohorts. Recruitment outcomes use actual interview/offer dates. Branch/year restricts candidate-linked opportunities; placement outcomes otherwise include selected existing drives. UTC date boundaries.','attribution_notice':'First recorded discovery source plus later source evidence; correlation is not causal placement attribution.','policy':await __import__('backend.app.outreach.service',fromlist=['policy']).policy(session,actor)}

@router.get('/drilldown')
async def drilldown(metric:str,bucket:str='',month:str='',f:Filters=Depends(),page:int=Query(1,ge=1),actor=Depends(require('reports.read')),session=Depends(db)):
    queries,ops,_,period,*_=await build(session,actor,f)
    definition=DEFINITIONS.get(metric,'Recorded cohort rows')
    if metric=='followup_aging':
        from ..models import now
        ranges={'upcoming':(None,0),'0–7 days':(0,7),'8–30 days':(7,30),'over 30 days':(30,None)}
        if bucket not in ranges:raise HTTPException(422,'Choose an aging bucket')
        low,high=ranges[bucket];conditions=[scope(CRMFollowUp,actor),CRMFollowUp.opportunity_id.in_(ops),CRMFollowUp.status=='pending']
        if low is None:conditions.append(CRMFollowUp.due_at>=now())
        else:
            conditions.append(CRMFollowUp.due_at<now()-timedelta(days=low))
            if high:conditions.append(CRMFollowUp.due_at>=now()-timedelta(days=high))
        queries[metric]=select(CRMFollowUp.id.label('id'),CRMFollowUp.title.label('label')).where(*conditions)
        definition='Pending follow-ups in the selected opportunity cohort and aging bucket, measured at request time.'
    if metric=='joined_branch':
        ids=select(queries['joined_placed_students'].subquery().c.id)
        queries[metric]=select(Student.id.label('id'),Student.full_name.label('label')).where(scope(Student,actor),Student.id.in_(ids),Student.department_id.is_(None) if bucket=='unknown' else Student.department_id==bucket)
        definition=DEFINITIONS['joined_placed_students']+' Selected branch only.'
    if metric=='engagement_events':
        if len(month)!=7 or month[4]!='-' or not month.replace('-','').isdigit():raise HTTPException(422,'Choose YYYY-MM')
        queries[metric]=select(RelationshipEvent.id.label('id'),RelationshipEvent.notes.label('label')).where(scope(RelationshipEvent,actor),RelationshipEvent.opportunity_id.in_(ops),RelationshipEvent.event_type.in_(['outreach.accepted','outreach.reply_received']),*period(RelationshipEvent.occurred_at),func.substr(func.cast(RelationshipEvent.occurred_at,String),1,7)==month)
        definition='Real accepted outreach and explicitly logged reply events in this month and selected cohort.'
    if metric not in queries:raise HTTPException(422,'Choose a defined metric')
    q=queries[metric];total=await session.scalar(select(func.count()).select_from(q.subquery()));rows=(await session.execute(q.order_by('id').offset((page-1)*20).limit(20))).mappings().all();return {'items':[dict(r) for r in rows],'total':total,'page':page,'definition':definition}
