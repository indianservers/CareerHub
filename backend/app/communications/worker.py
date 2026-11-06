"""Local-only durable outbox processor. Never equates preview with delivery."""
import asyncio, logging
from datetime import timedelta
from sqlalchemy import select,func,cast,String,or_
from ..core import WorkerSession as Session
from ..models import Institution,Student,now
from ..lifecycle.models import NotificationEvent
from .models import MessageDelivery,MessageBatch,ChannelConfiguration,CommunicationConsent,MessageTemplate

async def due_reminders(session):
    """Create idempotent due-soon events in bounded chunks; never auto-send externally."""
    from uuid import uuid5,NAMESPACE_URL
    from ..student360.placement_models import Offer,Application,JobRole,Drive
    current=now();end=current+timedelta(hours=24)
    candidates=[]
    offers=(await session.scalars(select(Offer).where(Offer.status.in_(['released','viewed']),Offer.acceptance_deadline>=current,Offer.acceptance_deadline<=end,cast(Offer.id,String).not_in(select(NotificationEvent.entity_id).where(NotificationEvent.event_type=='offer.deadline_approaching'))).limit(100))).all()
    for row in offers:candidates.append((row.institution_id,row.student_id,'offer.deadline_approaching',row.id,str(row.acceptance_deadline)))
    joining=(await session.scalars(select(Offer).where(Offer.status=='accepted',Offer.joining_date>=current.date(),Offer.joining_date<=end.date(),cast(Offer.id,String).not_in(select(NotificationEvent.entity_id).where(NotificationEvent.event_type=='joining.reminder'))).limit(100))).all()
    for row in joining:candidates.append((row.institution_id,row.student_id,'joining.reminder',row.id,str(row.joining_date)))
    apps=(await session.execute(select(Application,Drive.application_end).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(Drive.status=='applications_open',Drive.application_end>=current,Drive.application_end<=end,Application.status.in_(['submitted','under_review']),cast(Application.id,String).not_in(select(NotificationEvent.entity_id).where(NotificationEvent.event_type=='application.deadline_approaching'))).limit(100))).all()
    for row,deadline in apps:candidates.append((row.institution_id,row.student_id,'application.deadline_approaching',row.id,str(deadline)))
    for institution,student,event,entity,deadline in candidates:
        id=str(uuid5(NAMESPACE_URL,'placement-reminder:'+event+':'+entity+':'+deadline))
        if not await session.get(NotificationEvent,id):session.add(NotificationEvent(id=id,institution_id=institution,event_type=event,entity_id=entity,payload={'student_id':student}))
    await session.commit()

class LocalAdapter:
    async def send(self,message):
        return {'status':'local_preview','provider_id':None}

async def process(session,limit=100):
    from ..outreach.service import process as process_outreach
    await process_outreach(session,min(limit,10))
    events=(await session.scalars(select(NotificationEvent).where(NotificationEvent.status.in_(['pending_provider','pending'])).order_by(NotificationEvent.created_at).limit(limit).with_for_update(skip_locked=True))).all()
    for event in events:
        if await session.scalar(select(Institution.status).where(Institution.id==event.institution_id)) != 'active':
            event.status='tenant_inactive';continue
        if event.event_type in {'offer.draft','offer.approved'}:
            event.status='internal_only';continue
        if event.event_type.startswith('offer.'):
            from ..student360.placement_models import Offer
            offer=await session.get(Offer,event.entity_id)
            if not offer or offer.institution_id!=event.institution_id or not offer.released_by:
                event.status='internal_only';continue
        if (event.payload or {}).get('drive_id')or(event.payload or {}).get('shortlist_id'):
            from ..student360.placement_models import Application,JobRole,EligibilityRule,Evaluation
            from ..operations.models import ShortlistMember
            from uuid import uuid5,NAMESPACE_URL
            query=select(Student.id).where(Student.institution_id==event.institution_id,Student.user_id.is_not(None))
            if event.payload.get('shortlist_id'):
                query=query.where(Student.id.in_(select(ShortlistMember.student_id).where(ShortlistMember.shortlist_id==event.payload['shortlist_id'],ShortlistMember.institution_id==event.institution_id,ShortlistMember.removed.is_(False))))
            else:
                roles=select(JobRole.id).where(JobRole.drive_id==event.payload['drive_id'],JobRole.institution_id==event.institution_id)
                if event.payload.get('audience') in {'eligible','eligible_and_applicants'}:
                    ranked=select(Evaluation.student_id,Evaluation.outcome,func.row_number().over(partition_by=[Evaluation.student_id,Evaluation.rule_id],order_by=[Evaluation.evaluated_at.desc(),Evaluation.id]).label('rank')).join(EligibilityRule,EligibilityRule.id==Evaluation.rule_id).where(EligibilityRule.job_role_id.in_(roles),Evaluation.institution_id==event.institution_id).subquery()
                    eligible=Student.id.in_(select(ranked.c.student_id).where(ranked.c.rank==1,ranked.c.outcome=='eligible'))
                    applicants=Student.id.in_(select(Application.student_id).where(Application.job_role_id.in_(roles),Application.institution_id==event.institution_id))
                    query=query.where(or_(eligible,applicants) if event.payload.get('audience')=='eligible_and_applicants' else eligible)
                else:query=query.where(Student.id.in_(select(Application.student_id).where(Application.job_role_id.in_(roles),Application.institution_id==event.institution_id)))
            if event.payload.get('cursor'):query=query.where(Student.id>event.payload['cursor'])
            ids=(await session.scalars(query.order_by(Student.id).limit(101))).all()
            for id in ids[:100]:
                child_id=str(uuid5(NAMESPACE_URL,'placement-event:'+event.id+':'+id))
                if not await session.get(NotificationEvent,child_id):session.add(NotificationEvent(id=child_id,institution_id=event.institution_id,event_type=event.event_type,entity_id=event.entity_id,payload={'student_id':id}))
            if len(ids)>100:event.payload={**event.payload,'cursor':ids[99]}
            else:event.status='audience_expanded'
            continue
        student_id=(event.payload or {}).get('student_id')
        student=await session.get(Student,student_id)if student_id else None
        if student and student.institution_id==event.institution_id and student.user_id:
            # Notification content never includes unreleased evaluations/private comments.
            title=event.event_type.replace('.',' ').replace('_',' ').capitalize()
            session.add(MessageDelivery(institution_id=event.institution_id,event_id=event.id,student_id=student.id,user_id=student.user_id,channel='in_app',subject=title,body='A placement record was updated. Open your secure portal to view the information available to you.',category=event.event_type,status='available'))
            configs=(await session.scalars(select(ChannelConfiguration).where(ChannelConfiguration.institution_id==event.institution_id,ChannelConfiguration.enabled.is_(True)))).all()
            for config in configs:
                if config.channel not in {'email','whatsapp'}:continue
                consent=await session.scalar(select(CommunicationConsent).where(CommunicationConsent.institution_id==event.institution_id,CommunicationConsent.student_id==student.id,CommunicationConsent.channel==config.channel,CommunicationConsent.allowed.is_(True)))
                if not consent:continue
                if config.channel=='whatsapp':
                    key={'interview.scheduled':'interview','interview.rescheduled':'reschedule','offer.released':'offer','joining.reminder':'joining','application.deadline_approaching':'deadline_reminder'}.get(event.event_type)
                    template=await session.scalar(select(MessageTemplate).where(MessageTemplate.institution_id==event.institution_id,MessageTemplate.channel=='whatsapp',MessageTemplate.key==key,MessageTemplate.approved.is_(True),MessageTemplate.provider_template.is_not(None)))if key else None
                    if not template:continue
                session.add(MessageDelivery(institution_id=event.institution_id,event_id=event.id,student_id=student.id,user_id=student.user_id,channel=config.channel,subject=title,body='A placement update is available in your secure portal.',category=event.event_type,status='queued',provider_payload={'template_id':template.id,'template':template.provider_template,'language':template.language,'parameters':[student.full_name if key=='student_name' else '' for key in __import__('re').findall(r'{([a-z_]+)}',template.body)]} if config.channel=='whatsapp' else None))
        event.status='inbox_processed'if student and student.user_id else'no_linked_recipient'
    await session.flush()
    deliveries=(await session.scalars(select(MessageDelivery).where(MessageDelivery.outreach_draft_id.is_(None),MessageDelivery.status=='queued', (MessageDelivery.next_attempt_at.is_(None))|(MessageDelivery.next_attempt_at<=now())).order_by(MessageDelivery.created_at).limit(limit).with_for_update(skip_locked=True))).all()
    for delivery in deliveries:
        if await session.scalar(select(Institution.status).where(Institution.id==delivery.institution_id)) != 'active':
            delivery.status='suppressed';delivery.error_code='tenant_inactive';continue
        config=await session.scalar(select(ChannelConfiguration).where(ChannelConfiguration.institution_id==delivery.institution_id,ChannelConfiguration.channel==delivery.channel))
        consent=await session.scalar(select(CommunicationConsent).where(CommunicationConsent.institution_id==delivery.institution_id,CommunicationConsent.student_id==delivery.student_id,CommunicationConsent.channel==delivery.channel))
        if delivery.channel=='in_app':delivery.status='available';continue
        if not consent or not consent.allowed:delivery.status='suppressed';delivery.error_code='consent_required';continue
        if config and not config.enabled:delivery.status='suppressed';delivery.error_code='channel_disabled';continue
        if config and config.mode!='local':continue
        delivery.attempts+=1
        try:
            result=await LocalAdapter().send(delivery)
            if result.get('status')!='local_preview':raise ValueError('Invalid local adapter response')
        except Exception:
            # A transient adapter failure must not roll back unrelated deliveries
            # or retry the entire batch forever. Never log message/provider data.
            delivery.error_code='adapter_request_failed'
            delivery.status='failed' if delivery.attempts>=6 else 'queued'
            delivery.next_attempt_at=None if delivery.status=='failed' else now()+timedelta(seconds=min(3600,30*2**(delivery.attempts-1)))
            continue
        delivery.status=result['status'];delivery.provider_id=result['provider_id'];delivery.error_code=None;delivery.next_attempt_at=None
    await session.flush()
    batches=(await session.scalars(select(MessageBatch).where(MessageBatch.status=='queued').limit(limit).with_for_update(skip_locked=True))).all()
    for batch in batches:
        pending=await session.scalar(select(func.count()).select_from(MessageDelivery).where(MessageDelivery.batch_id==batch.id,MessageDelivery.status.in_(['queued','submitting','reconciliation_required'])))
        if not pending:batch.status='processed'
    await session.commit()
    return {'events':len(events),'deliveries':len(deliveries)}

async def run():
    iteration=0
    while True:
        try:
            async with Session()as session:
                if iteration%30==0:
                    await due_reminders(session)
                    from ..operations.exports import purge_expired_exports
                    await purge_expired_exports(session)
                from .chat import publish_due
                await publish_due(session)
                await process(session)
        except asyncio.CancelledError:raise
        except Exception:logging.getLogger('placement').error('Communication worker iteration failed; retrying without logging message content')
        iteration+=1
        await asyncio.sleep(2)


async def process_external(session,limit=10):
    """Persist intent before network IO. A crash cannot requeue an uncertain send."""
    from .providers import SMTPAdapter,WhatsAppCloudAdapter,ProviderRateLimited,ProviderRejected
    from ..core import settings
    from ..models import User,SECTION_MODELS
    if not settings().external_delivery_enabled:return 0
    # Old in-flight submissions require human/provider reconciliation, never retry.
    stale=(await session.scalars(select(MessageDelivery).where(MessageDelivery.outreach_draft_id.is_(None),MessageDelivery.status=='submitting',MessageDelivery.updated_at<now()-timedelta(minutes=5)).with_for_update(skip_locked=True))).all()
    for row in stale:row.status='reconciliation_required';row.error_code='interrupted_submission'
    await session.commit()
    count=0
    for _ in range(limit):
        row=await session.scalar(select(MessageDelivery).join(ChannelConfiguration,(ChannelConfiguration.institution_id==MessageDelivery.institution_id)&(ChannelConfiguration.channel==MessageDelivery.channel)).where(MessageDelivery.outreach_draft_id.is_(None),MessageDelivery.status=='queued',ChannelConfiguration.mode=='external',ChannelConfiguration.enabled.is_(True),(MessageDelivery.next_attempt_at.is_(None))|(MessageDelivery.next_attempt_at<=now())).order_by(MessageDelivery.created_at).limit(1).with_for_update(skip_locked=True,of=MessageDelivery))
        if not row:break
        if await session.scalar(select(Institution.status).where(Institution.id==row.institution_id)) != 'active':
            row.status='suppressed';row.error_code='tenant_inactive';await session.commit();continue
        consent=await session.scalar(select(CommunicationConsent).where(CommunicationConsent.institution_id==row.institution_id,CommunicationConsent.student_id==row.student_id,CommunicationConsent.channel==row.channel,CommunicationConsent.allowed.is_(True)))
        if not consent:row.status='suppressed';row.error_code='consent_required';await session.commit();continue
        student=await session.get(Student,row.student_id,populate_existing=True)
        user=await session.get(User,student.user_id,populate_existing=True) if student and student.user_id else None
        Contact=SECTION_MODELS['contacts']
        contact=await session.scalar(select(Contact).where(Contact.student_id==row.student_id,Contact.institution_id==row.institution_id,Contact.contact_type.in_(['whatsapp','mobile','phone']),Contact.archived_at.is_(None)).order_by(Contact.is_primary.desc(),Contact.id).limit(1)) if row.channel=='whatsapp' else None
        recipient=user.email if row.channel=='email' and user and user.active and user.institution_id==row.institution_id else contact.value if contact else None
        if not student or student.institution_id!=row.institution_id or student.status=='archived':recipient=None
        if not recipient:row.status='failed';row.error_code='recipient_unavailable';await session.commit();continue
        payload=row.provider_payload or {}
        approved=await session.scalar(select(MessageTemplate.id).where(MessageTemplate.id==payload.get('template_id'),MessageTemplate.institution_id==row.institution_id,MessageTemplate.approved.is_(True),MessageTemplate.provider_template==payload.get('template'))) if row.channel=='whatsapp' else True
        if row.channel=='whatsapp' and not approved:
            row.status='failed';row.error_code='approved_template_required';await session.commit();continue
        row.status='submitting';row.attempts+=1;row.next_attempt_at=None
        await session.commit()
        try:
            adapter=SMTPAdapter() if row.channel=='email' else WhatsAppCloudAdapter()
            result=await adapter.send(recipient,row.subject,row.body,delivery_id=row.id,**(row.provider_payload or {}))
            row.status=result['status'];row.provider_id=result['provider_id'];row.error_code=None
        except ProviderRateLimited:
            row.status='failed' if row.attempts>=6 else 'queued';row.error_code='provider_rate_limited'
            row.next_attempt_at=now()+timedelta(seconds=min(3600,30*2**row.attempts)) if row.status=='queued' else None
        except ProviderRejected:
            row.status='failed';row.error_code='provider_rejected'
        except Exception:
            row.status='reconciliation_required';row.error_code='uncertain_provider_outcome'
        await session.commit();count+=1
    return count


async def run_external():
    while True:
        try:
            async with Session() as session:await process_external(session,limit=10)
        except asyncio.CancelledError:raise
        except Exception:logging.getLogger('placement').error('External delivery worker failed; durable claims require reconciliation')
        await asyncio.sleep(2)
