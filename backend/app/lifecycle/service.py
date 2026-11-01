from datetime import timedelta, timezone
from decimal import Decimal
from fastapi import HTTPException
from sqlalchemy import select, func, or_
from ..models import Student, User, Company, now
from ..security import permissions
from ..operations import service as ops
from ..operations.models import JobOpening, CalendarEvent, CalendarResource, DriveEvent
from ..student360.placement_models import Application, ApplicationStatusEvent, InterviewRound, Interview, Attendance, Assessment, Offer, OfferDecision, JoiningStatus, JobRole, Drive
from .models import AttendanceEvent, InterviewEvaluation, InterviewScheduleEvent, OfferEvent, OfferLetter, PlacementPolicy, PolicyException, NotificationEvent
from .schemas import ScheduleInput, OfferInput, EvaluationInput

ACTIVE_APPLICATIONS = {'submitted','under_review','shortlisted','assessment_scheduled','assessment_completed','interview_scheduled','interviewing','interviewed','selected','offer_released'}
APPLICATION_TRANSITIONS = {
    'submitted': {'under_review','shortlisted','rejected','withdrawn'},
    'under_review': {'shortlisted','rejected','withdrawn'},
    'shortlisted': {'assessment_scheduled','interview_scheduled','interviewing','selected','rejected','withdrawn'},
    'assessment_scheduled': {'assessment_completed','rejected','withdrawn'},
    'assessment_completed': {'shortlisted','interview_scheduled','selected','rejected','withdrawn'},
    'interview_scheduled': {'interviewed','rejected','withdrawn'},
    'interviewing': {'interviewed','selected','rejected','withdrawn'},
    'interviewed': {'shortlisted','interview_scheduled','selected','rejected','withdrawn'},
    'selected': {'offer_released','withdrawn'}, 'offer_released': set(), 'rejected': set(), 'withdrawn': set(),
}
ASSESSMENT_TYPES = {'resume_screening','online_assessment','aptitude_test','coding_test'}

async def calendar_conflicts(session,actor,student_id,start,end,resources,interviewer=None,exclude=None):
    from ..operations.calendar_workspace import planning_conflicts
    planning=await planning_conflicts(session,actor,start,end,resources,interviewer,exclude=exclude,student_ids=[student_id])
    if planning:raise HTTPException(409,{'message':'Calendar planning conflict','conflicts':planning})
    events=(await session.scalars(select(CalendarEvent).where(CalendarEvent.institution_id==actor.institution_id,CalendarEvent.status!='cancelled',CalendarEvent.starts_at<end,CalendarEvent.ends_at>start))).all()
    if not events:return []
    linked=set((await session.scalars(select(Interview.calendar_event_id).where(Interview.calendar_event_id.in_([event.id for event in events]),Interview.institution_id==actor.institution_id))).all())
    drives=set((await session.scalars(select(JobRole.drive_id).join(Application,Application.job_role_id==JobRole.id).where(Application.student_id==student_id,Application.institution_id==actor.institution_id,Application.status.not_in(['withdrawn','rejected'])))).all())
    return [event for event in events if event.id!=exclude and(set(event.resource_ids or [])&set(resources)or(interviewer and event.coordinator_id==interviewer)or(event.id not in linked and event.drive_id in drives))]

async def owner(session, actor):
    query=select(Student).where(Student.user_id==actor.id,Student.institution_id==actor.institution_id)
    if not session.info.get('request_readonly',False):query=query.with_for_update()
    row = await session.scalar(query)
    if not row: raise HTTPException(403,'Linked student account required')
    return row

async def access(session, actor, model, id, lock=False):
    row = await ops.get(session,model,id,actor,lock)
    if 'companies.read' not in await permissions(session,actor):
        student = await owner(session,actor)
        if getattr(row,'student_id',None) != student.id: raise HTTPException(404,'Record not found')
    return row

def notify(session,actor,event,row,detail=None):
    session.add(NotificationEvent(institution_id=actor.institution_id,event_type=event,entity_id=row.id,payload=ops.jsonable(detail or {})))

async def application_state(session,actor,row,target,request,expected=None):
    if target not in APPLICATION_TRANSITIONS.get(row.status,set()): raise HTTPException(409,f'Cannot move {row.status} to {target}')
    role=await ops.get(session,JobRole,row.job_role_id,actor)
    drive=await ops.get(session,Drive,role.drive_id,actor)
    if drive.status in {'cancelled','archived','postponed'}and target!='withdrawn':raise HTTPException(409,'Recruitment drive is inactive')
    if target=='selected':
        final_round=await session.scalar(select(InterviewRound).where(InterviewRound.job_role_id==row.job_role_id,InterviewRound.institution_id==actor.institution_id).order_by(InterviewRound.sequence.desc()).limit(1))
        if final_round and not await session.scalar(select(Interview.id).where(Interview.application_id==row.id,Interview.round_id==final_round.id,Interview.result=='cleared')):raise HTTPException(409,'Final selection requires clearing the last configured round')
    await ops.version(session,row,expected if expected is not None else row.record_version or 1)
    previous = row.status; row.status = target
    session.add(ApplicationStatusEvent(institution_id=actor.institution_id,application_id=row.id,status=target,actor_id=actor.id))
    ops.audit(session,request,actor,'application.status',row,{'from':previous,'to':target})
    notify(session,actor,'application.status',row,{'student_id':row.student_id,'from':previous,'to':target})

async def policy_reasons(session,actor,student_id,role,action='apply',offer_id=None):
    policy = await session.scalar(select(PlacementPolicy).where(PlacementPolicy.institution_id==actor.institution_id).order_by(PlacementPolicy.version.desc()).limit(1))
    if not policy: return []
    rules = policy.rules; drive = await ops.get(session,Drive,role.drive_id,actor)
    applications = (await session.scalars(select(Application).where(Application.student_id==student_id,Application.institution_id==actor.institution_id))).all()
    offers = (await session.scalars(select(Offer).where(Offer.student_id==student_id,Offer.institution_id==actor.institution_id,Offer.status.in_(['released','viewed','accepted','joined'])))).all()
    accepted = [offer for offer in offers if offer.status in {'accepted','joined'} and offer.id != offer_id]
    salary = role.annual_ctc or Decimal(0); reasons = []
    def reject(key,message): reasons.append({'rule':key,'message':message,'policy_version':policy.version})
    if action=='accept':
        if rules.get('maximum_accepted_offers') and len(accepted)>=rules['maximum_accepted_offers']: reject('maximum_accepted_offers','Accepted-offer limit reached')
    else:
        dream = (rules.get('allow_dream_after_offer') and rules.get('dream_threshold') is not None and salary>=Decimal(str(rules['dream_threshold']))) or (rules.get('allow_super_dream_after_offer') and rules.get('super_dream_threshold') is not None and salary>=Decimal(str(rules['super_dream_threshold'])))
        if rules.get('maximum_active_applications') and sum(app.status in ACTIVE_APPLICATIONS for app in applications)>=rules['maximum_active_applications']: reject('maximum_active_applications','Active application limit reached')
        if rules.get('block_applications_after_acceptance') and accepted and not dream: reject('block_applications_after_acceptance','Institution policy restricts applications after accepting an offer')
        if rules.get('maximum_offers') and len(offers)>=rules['maximum_offers'] and not dream: reject('maximum_offers','Institution offer limit reached')
        if rules.get('minimum_salary_multiplier') and offers and salary < max(offer.annual_ctc for offer in offers)*Decimal(str(rules['minimum_salary_multiplier'])) and not dream: reject('minimum_salary_multiplier','Role package does not meet the configured salary upgrade multiplier')
        if drive.company_id in rules.get('restricted_company_ids',[]): reject('restricted_company_ids','Company requires a policy exception')
        cooling = rules.get('reapplication_cooling_days',0)
        if cooling:
            prior = await session.scalar(select(Application.id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(Application.student_id==student_id,Application.institution_id==actor.institution_id,Drive.company_id==drive.company_id,Application.applied_at>now()-timedelta(days=cooling)).limit(1))
            if prior: reject('reapplication_cooling_days','Company cooling period has not elapsed')
    exceptions = (await session.scalars(select(PolicyException).where(PolicyException.policy_id==policy.id,PolicyException.student_id==student_id,PolicyException.institution_id==actor.institution_id,PolicyException.expires_at>now(),or_(PolicyException.job_role_id.is_(None),PolicyException.job_role_id==role.id)))).all()
    waived = {key for exception in exceptions for key in exception.rule_keys}
    return [reason for reason in reasons if reason['rule'] not in waived]

async def enforce_policy(session,actor,student_id,role,action='apply',offer_id=None):
    reasons = await policy_reasons(session,actor,student_id,role,action,offer_id)
    if reasons: raise HTTPException(409,{'message':'Institution placement policy requires officer approval','reasons':reasons})

def snapshot_policy_reasons(policy,role,drive,facts,exceptions):
    from datetime import datetime
    rules=policy.rules;salary=role.annual_ctc or Decimal(0);reasons=[]
    waived={key for exception in exceptions if exception.student_id==facts['student_id']and exception.job_role_id in {None,role.id}for key in exception.rule_keys}
    def reject(key,message):
        if key not in waived:reasons.append({'rule':key,'message':message})
    dream=(rules.get('allow_dream_after_offer')and rules.get('dream_threshold')is not None and salary>=Decimal(str(rules['dream_threshold'])))or(rules.get('allow_super_dream_after_offer')and rules.get('super_dream_threshold')is not None and salary>=Decimal(str(rules['super_dream_threshold'])))
    if rules.get('maximum_active_applications')and facts['active_application_count']>=rules['maximum_active_applications']:reject('maximum_active_applications','Active application limit reached')
    if rules.get('block_applications_after_acceptance')and facts['accepted_offers']and not dream:reject('block_applications_after_acceptance','Applications restricted after accepting an offer')
    if rules.get('maximum_offers')and facts['existing_offers']>=rules['maximum_offers']and not dream:reject('maximum_offers','Institution offer limit reached')
    if rules.get('minimum_salary_multiplier')and facts['existing_offers']and salary<Decimal(facts['highest_offer_ctc'])*Decimal(str(rules['minimum_salary_multiplier']))and not dream:reject('minimum_salary_multiplier','Role package is below the configured salary upgrade threshold')
    if drive.company_id in rules.get('restricted_company_ids',[]):reject('restricted_company_ids','Company requires an officer policy exception')
    if rules.get('reapplication_cooling_days')and facts['previous_application_at']and datetime.fromisoformat(facts['previous_application_at']).replace(tzinfo=timezone.utc)>now()-timedelta(days=rules['reapplication_cooling_days']):reject('reapplication_cooling_days','Company cooling period has not elapsed')
    return reasons

async def schedule(session,actor,data:ScheduleInput,request):
    await ops.lock_calendar(session,actor)
    round = await ops.get(session,InterviewRound,str(data.round_id),actor,True)
    role = await ops.get(session,JobRole,round.job_role_id,actor)
    drive = await ops.get(session,Drive,role.drive_id,actor)
    if drive.status not in {'applications_closed','in_progress'}: raise HTTPException(409,'Close applications before scheduling selection rounds')
    if data.interviewer_id:
        interviewer = await ops.get(session,User,str(data.interviewer_id),actor)
        if not interviewer.active: raise HTTPException(422,'Interviewer account is disabled')
    for resource in data.resource_ids: await ops.get(session,CalendarResource,str(resource),actor)
    prior_round = await session.scalar(select(InterviewRound).where(InterviewRound.job_role_id==role.id,InterviewRound.sequence<round.sequence).order_by(InterviewRound.sequence.desc()).limit(1))
    if data.allow_parallel and round.assessment_type not in ASSESSMENT_TYPES:raise HTTPException(422,'Parallel scheduling is reserved for group assessments')
    created = []
    for index, app_id in enumerate(data.application_ids):
        application = await ops.get(session,Application,str(app_id),actor,True)
        if application.job_role_id != role.id: raise HTTPException(422,'Candidate belongs to another drive role')
        if application.status not in {'shortlisted','assessment_completed','interviewed','interviewing'}: raise HTTPException(409,'Only qualified shortlisted candidates can be scheduled')
        if prior_round:
            qualified = await session.scalar(select(Interview.id).where(Interview.application_id==application.id,Interview.round_id==prior_round.id,Interview.result=='cleared'))
            if not qualified: raise HTTPException(409,'Candidate has not cleared the previous round')
        if await session.scalar(select(Interview.id).where(Interview.application_id==application.id,Interview.round_id==round.id,Interview.status!='cancelled')): raise HTTPException(409,'Candidate already scheduled for this round')
        start = data.starts_at + timedelta(minutes=(0 if data.allow_parallel else index)*round.duration_minutes)
        end = start + timedelta(minutes=round.duration_minutes)
        collisions = (await session.scalars(select(Interview).where(Interview.institution_id==actor.institution_id,Interview.status.not_in(['cancelled','rescheduled']),Interview.scheduled_at<end,Interview.ends_at>start))).all()
        for other in collisions:
            if data.allow_parallel and other.round_id==round.id and other.scheduled_at.replace(tzinfo=timezone.utc)==start and other.student_id!=application.student_id:continue
            if other.student_id==application.student_id or (data.interviewer_id and other.interviewer_id==str(data.interviewer_id)) or (data.interviewer_name and other.interviewer_name==data.interviewer_name) or set(other.resource_ids or [])&{str(item) for item in data.resource_ids} or (data.venue and other.venue==data.venue): raise HTTPException(409,{'message':'Interview scheduling conflict','interview_id':other.id,'student_id':other.student_id})
        external=await calendar_conflicts(session,actor,application.student_id,start,end,[str(item)for item in data.resource_ids],str(data.interviewer_id)if data.interviewer_id else None)
        external=[event for event in external if not(data.allow_parallel and event.id in {item.get('calendar_event_id')for item in created})]
        if external:raise HTTPException(409,'Calendar student/resource/interviewer conflict')
        row = Interview(institution_id=actor.institution_id,student_id=application.student_id,application_id=application.id,round_id=round.id,scheduled_at=start,ends_at=end,venue=data.venue,meeting_url=data.meeting_url,interviewer_id=str(data.interviewer_id) if data.interviewer_id else None,interviewer_name=data.interviewer_name,resource_ids=[str(item) for item in data.resource_ids],status='scheduled',record_version=1)
        session.add(row); await session.flush()
        event = CalendarEvent(institution_id=actor.institution_id,drive_id=drive.id,title=round.name,event_type=round.assessment_type if round.assessment_type in {'aptitude_test','technical_interview','hr_interview','group_discussion'} else 'online_assessment',starts_at=start,ends_at=end,coordinator_id=row.interviewer_id,resource_ids=row.resource_ids,department_ids=[],status='scheduled',record_version=1)
        session.add(event); await session.flush(); row.calendar_event_id=event.id
        session.add(Attendance(institution_id=actor.institution_id,interview_id=row.id,status='not_marked',recorded_at=now(),recorded_by=actor.id,record_version=1))
        await application_state(session,actor,application,'assessment_scheduled' if round.assessment_type in ASSESSMENT_TYPES else 'interview_scheduled',request)
        ops.audit(session,request,actor,'interview.schedule',row); notify(session,actor,'interview.scheduled',row,{'student_id':row.student_id,'starts_at':start})
        created.append(ops.jsonable(ops.raw(row)))
    return created

async def mark_attendance(session,actor,interview,status,version,reason,request):
    if interview.status in {'cancelled','rescheduled'}: raise HTTPException(409,'This interview appointment is inactive')
    row = await session.scalar(select(Attendance).where(Attendance.interview_id==interview.id,Attendance.institution_id==actor.institution_id).with_for_update())
    if not row: raise HTTPException(409,'Attendance record missing')
    await ops.version(session,row,version)
    previous = row.status; row.status=status; row.recorded_at=now(); row.recorded_by=actor.id
    session.add(AttendanceEvent(institution_id=actor.institution_id,interview_id=interview.id,actor_id=actor.id,previous_status=previous,status=status,reason=reason))
    ops.audit(session,request,actor,'attendance.mark',row,{'from':previous,'to':status})
    return row

async def evaluate_interview(session,actor,interview,data:EvaluationInput,request):
    if interview.status not in {'scheduled','completed'}: raise HTTPException(409,'Interview is inactive')
    round = await ops.get(session,InterviewRound,interview.round_id,actor)
    attendance = await session.scalar(select(Attendance).where(Attendance.interview_id==interview.id))
    if not attendance or attendance.status not in {'present','late','attended'}: raise HTTPException(409,'Mark candidate present or late before recording results')
    rubric = {item['name']:Decimal(str(item['maximum'])) for item in round.rubric or []} or {'Overall':round.maximum_score}
    if set(data.scores)!=set(rubric) or any(data.scores[key]>maximum for key,maximum in rubric.items()): raise HTTPException(422,'Scores must match the round rubric and maximum values')
    await ops.version(session,interview,data.expected_version)
    prior = await session.scalar(select(InterviewEvaluation).where(InterviewEvaluation.interview_id==interview.id).order_by(InterviewEvaluation.created_at.desc()).limit(1))
    total = sum(data.scores.values())
    evaluation = InterviewEvaluation(institution_id=actor.institution_id,interview_id=interview.id,actor_id=actor.id,scores=ops.jsonable(data.scores),total_score=total,factual_notes=data.factual_notes,confidential_comments=data.confidential_comments,recommendation=data.recommendation,comments_released=False,supersedes_id=prior.id if prior else None)
    session.add(evaluation); await session.flush()
    interview.result={'qualified':'cleared','not_qualified':'rejected','on_hold':'on_hold','awaiting_evaluation':'pending'}[data.recommendation]
    if data.recommendation in {'qualified','not_qualified'}: interview.status='completed'
    application = await ops.get(session,Application,interview.application_id,actor,True)
    if not prior and application.status in {'assessment_scheduled','interview_scheduled','interviewing'}:
        await application_state(session,actor,application,'assessment_completed' if round.assessment_type in ASSESSMENT_TYPES else 'interviewed',request)
    assessment = Assessment(institution_id=actor.institution_id,student_id=interview.student_id,application_id=application.id,round_id=round.id,interview_id=interview.id,title=round.name,score=total,maximum_score=round.maximum_score,result=interview.result)
    session.add(assessment)
    ops.audit(session,request,actor,'interview.evaluate',evaluation,{'score':str(total),'recommendation':data.recommendation,'passing_score':str(round.passing_score)})
    notify(session,actor,'interview.result',interview,{'student_id':interview.student_id,'result':interview.result})
    return evaluation

async def prepare_offer(session,actor,data:OfferInput,request):
    application = await ops.get(session,Application,str(data.application_id),actor,True)
    if application.status not in {'selected','offer_released'}: raise HTTPException(409,'Only selected candidates may receive offer drafts')
    if data.acceptance_deadline<=now(): raise HTTPException(422,'Offer deadline has passed')
    row = Offer(institution_id=actor.institution_id,student_id=application.student_id,status='draft',record_version=1,created_by=actor.id,**ops.values(data.model_dump()))
    session.add(row); await session.flush()
    session.add(OfferEvent(institution_id=actor.institution_id,offer_id=row.id,actor_id=actor.id,status='draft',detail={}))
    ops.audit(session,request,actor,'offer.prepare',row)
    return row

async def offer_state(session,actor,row,target,version,reason,request):
    transitions={'draft':{'approved','withdrawn'},'approved':{'draft','released','withdrawn'},'released':{'withdrawn','expired'},'viewed':{'withdrawn','expired'},'accepted':{'joined','withdrawn'},'declined':set(),'expired':set(),'withdrawn':set(),'joined':set()}
    if target not in transitions.get(row.status or 'draft',set()): raise HTTPException(409,'Invalid offer state transition')
    if target in {'approved','released'} and (not row.acceptance_deadline or row.acceptance_deadline.replace(tzinfo=timezone.utc)<=now()): raise HTTPException(409,'Offer deadline has passed')
    if target in {'approved','released'} and not await session.scalar(select(OfferLetter.id).where(OfferLetter.offer_id==row.id)): raise HTTPException(409,'Upload an official offer letter while the offer is draft before approval or release')
    if target=='expired' and row.acceptance_deadline.replace(tzinfo=timezone.utc)>now(): raise HTTPException(409,'Offer has not expired')
    await ops.version(session,row,version)
    previous=row.status; row.status=target
    if target=='draft': row.approved_by=None
    if target=='approved': row.approved_by=actor.id
    if target=='released':
        row.released_by=actor.id
        application=await ops.get(session,Application,row.application_id,actor,True)
        if application.status=='selected': await application_state(session,actor,application,'offer_released',request)
    if target=='joined': session.add(JoiningStatus(institution_id=actor.institution_id,student_id=row.student_id,offer_id=row.id,status='joined',joining_date=row.joining_date))
    session.add(OfferEvent(institution_id=actor.institution_id,offer_id=row.id,actor_id=actor.id,previous_status=previous,status=target,detail={'reason':reason}))
    ops.audit(session,request,actor,'offer.status',row,{'from':previous,'to':target}); notify(session,actor,'offer.'+target,row,{'student_id':row.student_id})
    return row
