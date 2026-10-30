"""Synthetic fixtures only; no provider or external delivery is invoked."""
from datetime import timedelta
from decimal import Decimal
from sqlalchemy import select
from fastapi import HTTPException
from ..core import settings
from ..models import now,Company,Student
from ..operations.models import HR,CalendarEvent,CRMFollowUp,JobRole,JobOpening,DriveEvent
from ..student360.placement_models import Drive,Application,InterviewRound,Interview,Attendance,Offer,JoiningStatus
from ..student360.models import EXTRA_MODELS
from ..communications.models import MessageDelivery
from ..matching import demo as matching_demo,service as matching
from ..matching.models import Requirement,Run,Result,Version
from ..matching.router import create_shortlist,ShortlistSave
from .models import Opportunity,Draft,Approval,Submission,Watchlist,MessageEvent
from .schemas import OpportunityInput,DraftInput,SubmissionInput
from . import service as svc

async def repair_demo_drives(session,actor,opportunities):
    # Keep older retained synthetic previews compatible with the existing drive UI.
    for op in opportunities:
        if not op.drive_id:continue
        drive=await session.get(Drive,op.drive_id)
        if not drive or drive.institution_id!=actor.institution_id:continue
        for role in (await session.scalars(select(JobRole).where(JobRole.institution_id==actor.institution_id,JobRole.drive_id==drive.id))).all():
            if not role.job_opening_id:
                opening=JobOpening(institution_id=actor.institution_id,company_id=op.company_id,job_title=role.title,job_code='DEMO-'+role.id,description='Synthetic recruitment outcome fixture',vacancies=2,application_deadline=now()+timedelta(days=30),fixed_compensation=500000,variable_compensation=0,currency='INR',status='draft',record_version=1)
                session.add(opening);await session.flush();role.job_opening_id=opening.id
        if not await session.scalar(select(DriveEvent.id).where(DriveEvent.institution_id==actor.institution_id,DriveEvent.drive_id==drive.id,DriveEvent.event_type=='outreach.handoff')):
            session.add(DriveEvent(institution_id=actor.institution_id,drive_id=drive.id,actor_id=actor.id,event_type='outreach.handoff',detail={'opportunity_id':op.id,'requirement_id':op.requirement_id,'shortlist_id':op.shortlist_id,'attribution':op.attribution,'notes':'Synthetic demo attribution fixture','demo':True}))
    await session.commit()

async def seed(session,actor,request):
    if not settings().outreach_demo or settings().environment=='production':raise HTTPException(403,'Enable OUTREACH_DEMO explicitly in local/test environments')
    if (await svc.channel(session,actor))['mode']!='local':raise HTTPException(409,'Select local test transport before creating demo messages')
    existing=(await session.scalars(select(Opportunity).where(Opportunity.institution_id==actor.institution_id,Opportunity.demo.is_(True)))).all()
    if existing:
        await repair_demo_drives(session,actor,existing)
        return {'opportunity_ids':[r.id for r in existing],'demo':True,'notice':'Labeled local fixtures reused. No live provider calls or external messages.'}
    # The existing matching fixture switch is not silently enabled.
    if not settings().placement_matching_demo:raise HTTPException(409,'Enable PLACEMENT_MATCHING_DEMO as well for consent/submission fixtures')
    matching_data=await matching_demo.seed(session,actor,request)
    requirements=(await session.scalars(select(Requirement).where(Requirement.institution_id==actor.institution_id,Requirement.id.in_(matching_data['requirements'])))).all()
    primary=next(r for r in requirements if 'Python' in r.title)
    primary.status='approved';v=await matching.latest(session,actor,primary);v.approved_by=actor.id;v.approved_at=now();from ..operations.models import EligibilityRule
    (await session.get(EligibilityRule,v.rule_id)).draft=False
    ids=[]
    from .router import save_opportunity
    for number,stage in enumerate(['ready_to_contact','meeting_planned','relationship_active']):
        contact=HR(institution_id=actor.institution_id,company_id=primary.company_id,full_name='DEMO Recruiter '+str(number+1),official_email=f'placement-demo-{number+1}@example.test',contact_status='active',preferred_channel='email',record_version=1,data={});session.add(contact);await session.flush()
        op=await save_opportunity(session,actor,OpportunityInput(company_id=primary.company_id,title='DEMO Placement Opportunity '+str(number+1),contact_ids=[contact.id],requirement_id=primary.id,acknowledge_duplicate=True,notes='SYNTHETIC LOCAL FIXTURE. Stage changes do not prove messages or placements.'),demo=True)
        op.stage=stage;op.attribution={**op.attribution,'first_source':'demo'};ids.append(op.id)
        draft=Draft(institution_id=actor.institution_id,opportunity_id=op.id,actor_id=actor.id,purpose='introduction',contact_ids=[contact.id],subject='DEMO campus introduction',body='<p>Synthetic test message from {college_name} to {company_name}.</p>',status='draft',record_version=1)
        session.add(draft);await session.flush()
        if number<2:
            preview=await svc.preview(session,actor,draft);approval=Approval(institution_id=actor.institution_id,draft_id=draft.id,draft_version=1,actor_id=actor.id,snapshot=preview,fingerprint=preview['fingerprint'],reason='DEMO approval fixture: synthetic recipients, local transport only');session.add(approval);await session.flush();draft.status='approved'
            if number==0:
                from .schemas import Send
                await svc.queue(session,actor,draft,Send(idempotency_key='demo-outreach-'+draft.id,fingerprint=preview['fingerprint'],confirmed=True),request)
        due=now()+timedelta(days=1) if number==1 else now()-timedelta(days=number+1)
        session.add(CRMFollowUp(institution_id=actor.institution_id,opportunity_id=op.id,company_id=op.company_id,contact_id=contact.id,title='DEMO follow-up '+str(number+1),due_at=due,assigned_to=actor.id,created_by=actor.id,notes='Synthetic follow-up fixture',priority='high' if number==0 else 'normal',channel='email',reminder_minutes=30,reminder_state='pending',status='pending',record_version=1))
        if number==1:
            session.add(CalendarEvent(institution_id=actor.institution_id,company_id=op.company_id,opportunity_id=op.id,drive_id=None,title='DEMO internal recruitment meeting',event_type='outreach_meeting',starts_at=now()+timedelta(days=3),ends_at=now()+timedelta(days=3,hours=1),coordinator_id=actor.id,hr_contact_id=contact.id,department_ids=[],resource_ids=[],participants={'contact_ids':[contact.id],'user_ids':[actor.id]},timezone='Asia/Kolkata',location='Internal planning room',notes='Local fixture; no invitations sent',invitation_state='internal_only',status='draft',record_version=1))
    await session.commit();await svc.process(session)
    # Explicitly synthetic bounced/synchronized events never become real metrics.
    op=await session.get(Opportunity,ids[0]);delivery=await session.scalar(select(MessageDelivery).join(Draft,Draft.id==MessageDelivery.outreach_draft_id).where(Draft.opportunity_id==op.id))
    if delivery:
        session.add(MessageEvent(institution_id=actor.institution_id,delivery_id=delivery.id,identity='demo-synchronized-reply:'+delivery.id,kind='test_reply',evidence={'source':'Synthetic synchronized-reply fixture. SMTP mailbox sync is unavailable.'}))
        bounced=MessageDelivery(institution_id=actor.institution_id,outreach_draft_id=delivery.outreach_draft_id,contact_id=delivery.contact_id,student_id=None,channel='email',subject='DEMO bounced fixture',body='<p>Synthetic bounce only</p>',status='test_bounced',attempts=1,provider_id='demo-bounce:'+delivery.id,provider_payload=delivery.provider_payload);session.add(bounced)
    svc.activity(session,actor,op,'outreach.reply_received','DEMO manually recorded reply; fixture only',{'method':'manual','demo':True})
    from ..matching.schemas import Cohort
    await session.commit();run,created=await matching.enqueue(session,actor,primary,Cohort(student_ids=matching_data['student_ids']))
    if created:await matching.worker(run.job_id,session.bind)
    await session.refresh(run)
    eligible=list((await session.scalars(select(Result.student_id).where(Result.run_id==run.id,Result.institution_id==actor.institution_id,Result.outcome=='eligible'))).all())
    if eligible:
        for student in eligible:
            consent=EXTRA_MODELS['profile-consent'](institution_id=actor.institution_id,student_id=student,profile_declaration=True,recruiter_sharing_consent=True,consent_date=now().date(),record_owner='DEMO fixture',source_of_entry='Explicit local fixture creation',verification='verified',record_version=1);session.add(consent)
        await session.commit()
        # Consent changes are outside the matching academic/professional revision.
        shortlist=await create_shortlist(run.id,ShortlistSave(name='DEMO consent-reviewed candidate shortlist',student_ids=eligible),actor,session)
        op.shortlist_id=shortlist['id'];await session.commit()
        submission,_=await svc.prepare_submission(session,actor,op,SubmissionInput(shortlist_id=shortlist['id'],student_ids=eligible));await session.commit()
        # Actual synthetic recruitment records demonstrate offer totals vs unique joining.
        drive=Drive(institution_id=actor.institution_id,company_id=op.company_id,title='DEMO recruitment drive',status='completed',scheduled_at=now()-timedelta(days=1),application_start=now()-timedelta(days=7),application_end=now()-timedelta(days=2),record_version=1,created_by=actor.id,updated_by=actor.id,coordinator_id=actor.id,mode='on_campus');session.add(drive);await session.flush();op.drive_id=drive.id
        role=JobRole(institution_id=actor.institution_id,drive_id=drive.id,title='DEMO graduate role',annual_ctc=Decimal(500000));session.add(role);await session.flush()
        application=Application(institution_id=actor.institution_id,student_id=eligible[0],job_role_id=role.id,status='offer_released',applied_at=now()-timedelta(days=3),record_version=1);session.add(application);await session.flush()
        round=InterviewRound(institution_id=actor.institution_id,job_role_id=role.id,name='DEMO interview',sequence=1,duration_minutes=30,maximum_score=100,passing_score=50,assessment_type='technical',status='completed',record_version=1);session.add(round);await session.flush()
        interview=Interview(institution_id=actor.institution_id,student_id=eligible[0],application_id=application.id,round_id=round.id,scheduled_at=now()-timedelta(days=1),ends_at=now()-timedelta(days=1)+timedelta(minutes=30),status='completed',record_version=1);session.add(interview);await session.flush();session.add(Attendance(institution_id=actor.institution_id,interview_id=interview.id,status='present',recorded_at=now(),record_version=1))
        for status in ['accepted','joined']:
            offer=Offer(institution_id=actor.institution_id,student_id=eligible[0],application_id=application.id,annual_ctc=500000,fixed_compensation=500000,variable_compensation=0,joining_bonus=0,offered_at=now().date(),currency='INR',status=status,created_by=actor.id,approved_by=actor.id,released_by=actor.id,record_version=1);session.add(offer);await session.flush()
            if status=='joined':session.add(JoiningStatus(institution_id=actor.institution_id,student_id=eligible[0],offer_id=offer.id,status='joined',joining_date=now().date()))
    watch=Watchlist(institution_id=actor.institution_id,user_id=actor.id,kind='company',target_id=op.company_id,label='DEMO company watch',baseline={'name':'DEMO old company evidence'},frequency_hours=24,next_check_at=now(),in_app=True,digest=False,record_version=1);session.add(watch);await session.commit()
    await repair_demo_drives(session,actor,(await session.scalars(select(Opportunity).where(Opportunity.id.in_(ids)))).all())
    from .watches import tick
    await tick(session)
    return {'opportunity_ids':ids,'demo':True,'notice':'Synthetic stages, drafts, local test capture/bounce/reply, tasks, internal meeting, consent preview and recruitment outcomes created. No external communications or invitations.'}
