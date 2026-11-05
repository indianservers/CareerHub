"""Approved snapshots, tenant-aware outbox processing and explicit external actions."""
import asyncio,hashlib,html,json,re,uuid
import smtplib
from datetime import timedelta,timezone
from html.parser import HTMLParser
from fastapi import HTTPException
from sqlalchemy import select,func
from ..core import settings
from ..models import User,Institution,Company,Student,now
from ..security import permissions
from ..operations import service as ops
from ..operations.crm import staff,add_event
from ..operations.models import HR,RelationshipEvent,CRMFollowUp,CalendarEvent,Shortlist,ShortlistMember,ExportJob
from ..communications.models import MessageBatch,MessageDelivery,MessageTemplate,ChannelConfiguration
from ..matching.models import Requirement,Version,Run,Result
from ..matching import service as matching
from ..matching.engine import digest
from ..discovery.router import get,scope
from .models import Opportunity,Draft,Approval,Submission,Alert,MessageEvent

DEFAULT_POLICY={'batch_limit':50,'daily_limit':200,'user_daily_limit':100,'version':0}
SHARE_FIELDS={'name','student_id','department','graduation_year','outcome','alignment','degree_cgpa','degree_percentage','skills'}
METADATA=['requirement_version','matching_date','outcome','manual_selection']

class Sanitizer(HTMLParser):
    allowed={'p','br','strong','b','em','i','u','ul','ol','li','a','blockquote'}
    def __init__(self):super().__init__(convert_charrefs=True);self.parts=[];self.hidden=0
    def handle_starttag(self,tag,attrs):
        if tag in {'script','style','iframe','object','svg','math'}:self.hidden+=1;return
        if self.hidden or tag not in self.allowed:return
        safe=''
        if tag=='a':
            href=dict(attrs).get('href','')
            from ..discovery.schemas import safe_url
            try:href=safe_url(href)
            except ValueError:href=None
            if href:safe=' href="'+html.escape(href,quote=True)+'" rel="noopener noreferrer"'
        self.parts.append('<'+tag+safe+'>')
    def handle_endtag(self,tag):
        if tag in {'script','style','iframe','object','svg','math'}:self.hidden=max(0,self.hidden-1);return
        if not self.hidden and tag in self.allowed and tag!='br':self.parts.append('</'+tag+'>')
    def handle_data(self,data):
        if not self.hidden:self.parts.append(html.escape(data))
def sanitize(value):
    parser=Sanitizer();parser.feed(value);return ''.join(parser.parts)
def plain(value):return html.unescape(re.sub('<[^>]*>',' ',value)).strip()
async def read_access(session,actor):
    if 'companies.read' not in await permissions(session,actor):raise HTTPException(403,'Authorized placement staff access required')
async def permission(session,actor,name):
    await read_access(session,actor)
    if name not in await permissions(session,actor):raise HTTPException(403,'Required permission: '+name)
async def policy(session,actor,lock=False):
    statement=select(Institution).where(Institution.id==actor.institution_id)
    if lock:statement=statement.with_for_update()
    institution=await session.scalar(statement)
    return {**DEFAULT_POLICY,**(institution.config or {}).get('outreach',{})}
async def channel(session,actor):
    row=await session.scalar(select(ChannelConfiguration).where(scope(ChannelConfiguration,actor),ChannelConfiguration.channel=='email'))
    return {'mode':row.mode if row else 'local','sender':row.sender if row else '', 'enabled':row.enabled if row else True,'version':row.record_version if row else 0}
def activity(session,actor,op,kind,notes,details=None):
    event=add_event(session,actor,op.company_id,None,kind,notes,details or {});event.opportunity_id=op.id;return event
async def recent(session,actor,op):
    rows=(await session.execute(select(RelationshipEvent.actor_id,RelationshipEvent.event_type,RelationshipEvent.occurred_at).where(scope(RelationshipEvent,actor),RelationshipEvent.company_id==op.company_id,RelationshipEvent.event_type.in_(['outreach.accepted','outreach.reply_received','call']),RelationshipEvent.created_at>=now()-timedelta(days=7)).order_by(RelationshipEvent.created_at.desc()).limit(20))).all()
    return [{'actor_id':r.actor_id,'event':r.event_type,'at':r.occurred_at,'warning':'Recent recorded contact; coordinate before another approach.'} for r in rows]
async def check_links(session,actor,data):
    company=await get(session,Company,str(data.company_id),actor,True)
    if company.archived_at or company.status=='archived':raise HTTPException(409,'Company is archived')
    for id in data.contact_ids:
        contact=await get(session,HR,str(id),actor)
        if contact.company_id!=company.id or contact.archived_at:raise HTTPException(422,'Choose contacts belonging to this company')
    if data.requirement_id:
        requirement=await get(session,Requirement,str(data.requirement_id),actor)
        if requirement.company_id!=company.id:raise HTTPException(422,'Requirement must belong to this company')
    if data.shortlist_id:
        await matching.access(session,actor)
        shortlist=await get(session,Shortlist,str(data.shortlist_id),actor)
        if not shortlist.match_run_id:raise HTTPException(422,'Choose a versioned requirement shortlist')
        v=await get(session,Version,shortlist.requirement_version_id,actor);requirement=await get(session,Requirement,v.requirement_id,actor)
        if requirement.company_id!=company.id or data.requirement_id and requirement.id!=str(data.requirement_id):raise HTTPException(422,'Shortlist and requirement must belong to this company')
    await staff(session,actor,str(data.owner_id or actor.id));return company
async def destinations(session,actor,op,ids):
    company=await get(session,Company,op.company_id,actor)
    if company.do_not_contact or company.archived_at or company.status=='archived':raise HTTPException(409,'Company is suppressed or archived')
    result=[];emails=set()
    for id in sorted(set(ids)):
        contact=await get(session,HR,str(id),actor)
        if contact.company_id!=company.id or contact.archived_at or contact.contact_status!='active' or contact.do_not_contact:raise HTTPException(409,'A recipient is unavailable or marked do not contact')
        email=(contact.official_email or '').strip().lower()
        if not re.fullmatch(r'[^\s<>@]+@[^\s<>@]+\.[^\s<>@]+',email):raise HTTPException(422,'Every recipient needs a valid official business email')
        if await session.scalar(select(HR.id).where(scope(HR,actor),func.lower(HR.official_email)==email,HR.do_not_contact.is_(True))):raise HTTPException(409,'Business email is suppressed by a do-not-contact record')
        if email in emails:continue
        emails.add(email);result.append({'contact_id':contact.id,'name':contact.full_name,'email':email})
    if not result:raise HTTPException(422,'Choose at least one recipient')
    return result

async def submission_current(session,actor,row):
    await matching.access(session,actor)
    if row.revoked_at:raise HTTPException(409,'Submission was revoked; downloaded copies cannot be recalled')
    shortlist=await get(session,Shortlist,row.shortlist_id,actor);run=await get(session,Run,shortlist.match_run_id,actor)
    if shortlist.record_version!=row.snapshot['shortlist_version'] or (await matching.stale(session,actor,run))['stale']:raise HTTPException(409,'Candidate submission is stale; prepare a fresh preview')
    from ..student360.models import EXTRA_MODELS
    consent=EXTRA_MODELS['profile-consent'];ids=row.snapshot['student_ids']
    records=(await session.scalars(select(consent).where(scope(consent,actor),consent.student_id.in_(ids),consent.archived_at.is_(None)).order_by(consent.updated_at.desc(),consent.created_at.desc(),consent.id.desc()))).all()
    latest={}
    for record in records:latest.setdefault(record.student_id,record)
    allowed={id for id,record in latest.items() if record.recruiter_sharing_consent and record.profile_declaration and record.consent_date}
    return [id for id in ids if id not in allowed]
async def prepare_submission(session,actor,op,data):
    await matching.access(session,actor)
    if set(data.fields)-SHARE_FIELDS:raise HTTPException(422,'Candidate fields contain restricted or unrelated personal information')
    shortlist=await get(session,Shortlist,str(data.shortlist_id),actor)
    if not shortlist.match_run_id:raise HTTPException(422,'Choose a requirement matching shortlist')
    run=await get(session,Run,shortlist.match_run_id,actor);v=await get(session,Version,run.requirement_version_id,actor);requirement=await get(session,Requirement,v.requirement_id,actor)
    if requirement.company_id!=op.company_id or op.requirement_id and requirement.id!=op.requirement_id:raise HTTPException(422,'Candidate shortlist belongs to a different company/requirement')
    if (await matching.stale(session,actor,run))['stale']:raise HTTPException(409,'Recompute matching before preparing a candidate submission')
    ids=sorted(set(str(x) for x in data.student_ids));rows=(await session.execute(select(ShortlistMember,Result).join(Result,(Result.run_id==run.id)&(Result.student_id==ShortlistMember.student_id)).where(scope(ShortlistMember,actor),scope(Result,actor),ShortlistMember.shortlist_id==shortlist.id,ShortlistMember.removed.is_(False),ShortlistMember.student_id.in_(ids)))).all()
    if len(rows)!=len(ids):raise HTTPException(422,'Select only included students from this shortlist')
    output=[]
    for member,result in rows:
        facts={**result.snapshot,'student_id':result.student_id,'outcome':result.outcome,'alignment':result.alignment.get('score'),'skills':', '.join(sorted({s['name'] for s in result.alignment.get('skills',[]) if s['present']}))}
        output.append({**{k:facts.get(k) for k in data.fields},'requirement_version':v.number,'matching_date':run.created_at.isoformat(),'outcome':result.outcome,'manual_selection':(member.review_data or {}).get('action','none')})
    row=Submission(institution_id=actor.institution_id,opportunity_id=op.id,shortlist_id=shortlist.id,created_by=actor.id,status='preview',snapshot=ops.jsonable({'student_ids':ids,'fields':list(dict.fromkeys([*data.fields,*METADATA])),'rows':output,'shortlist_version':shortlist.record_version,'requirement_version':v.number,'run_id':run.id,'prepared_at':now().isoformat()}));session.add(row);await session.flush()
    missing=await submission_current(session,actor,row)
    activity(session,actor,op,'submission.prepared','Candidate sharing preview prepared',{'submission_id':row.id,'count':len(ids),'fields':row.snapshot['fields']})
    return row,missing

def calendar_bytes(event,recipients):
    esc=lambda value:str(value or '').replace('\\','\\\\').replace('\r','').replace('\n','\\n').replace(',','\\,').replace(';','\\;')
    stamp=lambda value:(value if value.tzinfo else value.replace(tzinfo=timezone.utc)).astimezone(timezone.utc).strftime('%Y%m%dT%H%M%SZ')
    method='CANCEL' if event.status=='cancelled' else 'REQUEST'
    lines=['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//Careers Hub//Placement Meeting//EN','METHOD:'+method,'BEGIN:VEVENT','UID:placement-'+event.id,'SEQUENCE:'+str(event.record_version),'DTSTAMP:'+stamp(event.updated_at or event.created_at),'DTSTART:'+stamp(event.starts_at),'DTEND:'+stamp(event.ends_at),'SUMMARY:'+esc(event.title),'LOCATION:'+esc(event.location),'DESCRIPTION:'+esc(event.notes),'STATUS:'+('CANCELLED' if event.status=='cancelled' else 'CONFIRMED')]
    for recipient in recipients:lines.append('ATTENDEE;CN='+esc(recipient['name'])+':mailto:'+recipient['email'])
    return ('\r\n'.join([*lines,'END:VEVENT','END:VCALENDAR',''])).encode()

async def preview(session,actor,draft):
    op=await get(session,Opportunity,draft.opportunity_id,actor);company=await get(session,Company,op.company_id,actor);institution=await session.get(Institution,actor.institution_id)
    recipients=await destinations(session,actor,op,draft.contact_ids);variables={'company_name':company.name,'college_name':institution.name,'role_title':'','contact_name':'Placement recruitment team','student_strengths':'No approved student aggregate is included.'}
    if len(recipients)==1:variables['contact_name']=recipients[0]['name']
    if op.requirement_id:
        requirement=await get(session,Requirement,op.requirement_id,actor)
        if requirement.status=='approved':variables['role_title']=(await matching.latest(session,actor,requirement,True)).data['role_title']
    attachments=[];submission_version=None
    if draft.submission_id:
        submission=await get(session,Submission,draft.submission_id,actor)
        if submission.opportunity_id!=op.id:raise HTTPException(422,'Submission belongs to another opportunity')
        missing=await submission_current(session,actor,submission)
        if missing:raise HTTPException(409,'Recorded recruiter-sharing consent is missing for '+str(len(missing))+' selected students')
        if submission.status!='approved' or not submission.export_job_id:raise HTTPException(409,'An officer must approve and prepare the exact candidate export first')
        job=await get(session,ExportJob,submission.export_job_id,actor)
        if job.status!='ready' or job.expires_at.replace(tzinfo=timezone.utc)<=now():raise HTTPException(409,'Candidate attachment is not ready or has expired')
        from ..storage.service import read
        content=await read(job.storage_key,actor.institution_id,'exports')
        attachments.append({'kind':'candidate_export','export_id':job.id,'filename':job.filename,'bytes':len(content),'sha256':hashlib.sha256(content).hexdigest(),'fields':submission.snapshot['fields'],'students':len(submission.snapshot['student_ids'])})
        variables['student_strengths']=str(len(submission.snapshot['student_ids']))+' reviewed candidates in the attached, consent-checked snapshot.';submission_version=submission.snapshot['shortlist_version']
    if draft.purpose=='candidate_submission' and not draft.submission_id:raise HTTPException(409,'Prepare and approve a candidate submission before sharing candidate fields or files')
    meeting_version=None
    if draft.meeting_id:
        meeting=await get(session,CalendarEvent,draft.meeting_id,actor)
        if meeting.opportunity_id!=op.id:raise HTTPException(422,'Meeting belongs to another opportunity')
        if set(draft.contact_ids)!=set((meeting.participants or {}).get('contact_ids',[])):raise HTTPException(409,'Invitation recipients must match the previewed contact participants')
        payload=calendar_bytes(meeting,recipients);meeting_version=meeting.record_version
        attachments.append({'kind':'calendar_invitation','meeting_id':meeting.id,'filename':'placement-meeting.ics','bytes':len(payload),'sha256':hashlib.sha256(payload).hexdigest(),'timezone':meeting.timezone,'participants':meeting.participants,'starts_at':meeting.starts_at.replace(tzinfo=timezone.utc).isoformat() if meeting.starts_at.tzinfo is None else meeting.starts_at.astimezone(timezone.utc).isoformat(),'ends_at':meeting.ends_at.replace(tzinfo=timezone.utc).isoformat() if meeting.ends_at.tzinfo is None else meeting.ends_at.astimezone(timezone.utc).isoformat(),'status':meeting.status})
    def merge(value):return re.sub(r'\{([a-z_]+)\}',lambda m:html.escape(str(variables[m[1]])) if m[1] in variables and variables[m[1]] else m[0],value)
    subject=html.unescape(merge(draft.subject));body=sanitize(merge(draft.body))
    if re.search(r'\{[^{}]+\}',subject+body):raise HTTPException(409,'Resolve all merge fields before approval/sending')
    if not plain(body):raise HTTPException(422,'Message body is empty after sanitization')
    config=await channel(session,actor);limits=await policy(session,actor)
    if not config['enabled']:raise HTTPException(409,'Email integration is disconnected/disabled')
    if len(recipients)>limits['batch_limit']:raise HTTPException(422,'Audience exceeds the configured batch limit')
    if config['mode']=='external' and (not settings().external_delivery_enabled or not settings().smtp_host or not settings().smtp_sender or config['sender']!=settings().smtp_sender):raise HTTPException(503,'External SMTP delivery or its authorized sender is not configured')
    value={'opportunity_id':op.id,'company_id':company.id,'draft_version':draft.record_version,'purpose':draft.purpose,'recipients':recipients,'subject':subject,'body':body,'attachments':attachments,'sender':config,'policy_version':limits['version'],'submission_version':submission_version,'meeting_version':meeting_version,'mode':config['mode'],'notice':'TEST MODE: captured locally; no external delivery, reply or placement is implied.' if config['mode']=='local' else 'SMTP acceptance is not confirmed delivery. Mailbox sending/reply synchronization are unavailable; replies can be recorded manually.'}
    return {**value,'fingerprint':digest(value)}

async def approved(session,actor,draft):
    current=await preview(session,actor,draft)
    approval=await session.scalar(select(Approval).where(scope(Approval,actor),Approval.draft_id==draft.id,Approval.draft_version==draft.record_version))
    if not approval or approval.fingerprint!=current['fingerprint']:raise HTTPException(409,'Content, recipients, attachments, consent or configuration changed; review and approve the current snapshot again')
    reviewer=await get(session,User,approval.actor_id,actor)
    if not reviewer.active or 'outreach.approve' not in await permissions(session,reviewer):raise HTTPException(409,'The approving officer is no longer authorized')
    return current,approval

async def queue(session,actor,draft,data,request):
    await permission(session,actor,'outreach.send')
    await policy(session,actor,True)
    op=await get(session,Opportunity,draft.opportunity_id,actor)
    current,approval=await approved(session,actor,draft)
    if current['fingerprint']!=data.fingerprint:raise HTTPException(409,'Audience preview changed; review the exact snapshot')
    previous=await session.scalar(select(MessageBatch).where(scope(MessageBatch,actor),MessageBatch.audience['outreach_draft_id'].as_string()==draft.id,MessageBatch.fingerprint==approval.fingerprint))
    if previous:return previous
    duplicate=await session.scalar(select(MessageBatch).where(scope(MessageBatch,actor),MessageBatch.actor_id==actor.id,MessageBatch.idempotency_key==data.idempotency_key))
    if duplicate:raise HTTPException(409,'Idempotency key was already used for different content')
    limits=await policy(session,actor);day=now().replace(hour=0,minute=0,second=0,microsecond=0)
    usage=select(func.count()).select_from(MessageDelivery).join(MessageBatch,MessageBatch.id==MessageDelivery.batch_id).where(scope(MessageDelivery,actor),MessageDelivery.outreach_draft_id.is_not(None),MessageDelivery.created_at>=day)
    if await session.scalar(usage)+len(current['recipients'])>limits['daily_limit'] or await session.scalar(usage.where(MessageBatch.actor_id==actor.id))+len(current['recipients'])>limits['user_daily_limit']:raise HTTPException(429,'Outreach daily budget exhausted',headers={'Retry-After':'86400'})
    batch=MessageBatch(institution_id=actor.institution_id,actor_id=actor.id,idempotency_key=data.idempotency_key,fingerprint=approval.fingerprint,channel='email',status='queued',audience={'outreach_draft_id':draft.id,'approval_id':approval.id,'count':len(current['recipients']),'mode':current['mode']});session.add(batch);await session.flush()
    for recipient in current['recipients']:
        session.add(MessageDelivery(institution_id=actor.institution_id,batch_id=batch.id,student_id=None,contact_id=recipient['contact_id'],outreach_draft_id=draft.id,channel='email',subject=current['subject'],body=current['body'],status='queued',category='outreach.'+draft.purpose,provider_payload={'snapshot':current,'recipient':recipient,'approval_id':approval.id}))
    draft.status='queued';activity(session,actor,op,'outreach.queued','Explicit approved outreach queued',{'batch_id':batch.id,'recipients':len(current['recipients']),'mode':current['mode']});ops.audit(session,request,actor,'outreach.queue',draft,{'count':len(current['recipients']),'approval_id':approval.id});await session.commit();return batch

async def notify(session,actor,title,evidence,identity,watchlist=None,in_app=True):
    key=digest(identity)
    existing=await session.scalar(select(Alert).where(scope(Alert,actor),Alert.user_id==actor.id,Alert.identity==key))
    if existing:return existing
    row=Alert(institution_id=actor.institution_id,user_id=actor.id,watchlist_id=watchlist,title=title,identity=key,evidence=ops.jsonable(evidence));session.add(row);await session.flush()
    if in_app:session.add(MessageDelivery(institution_id=actor.institution_id,user_id=actor.id,student_id=None,alert_id=row.id,channel='in_app',subject=title,body='Open Watchlists & Alerts to review the source, observed date and suggested action.',category='outreach.alert',status='available'))
    return row

async def process(session,limit=10):
    """Called by the existing communications worker; never a separate queue."""
    stale=(await session.scalars(select(MessageDelivery).where(MessageDelivery.outreach_draft_id.is_not(None),MessageDelivery.status=='submitting',MessageDelivery.updated_at<now()-timedelta(minutes=5)).with_for_update(skip_locked=True))).all()
    for row in stale:row.status='reconciliation_required';row.error_code='uncertain_outreach_submission'
    await session.commit()
    for _ in range(limit):
        row=await session.scalar(select(MessageDelivery).where(MessageDelivery.outreach_draft_id.is_not(None),MessageDelivery.status=='queued',(MessageDelivery.next_attempt_at.is_(None))|(MessageDelivery.next_attempt_at<=now())).order_by(MessageDelivery.created_at).limit(1).with_for_update(skip_locked=True))
        if not row:break
        batch=await session.get(MessageBatch,row.batch_id);actor=await session.get(User,batch.actor_id)
        try:
            session.info.clear()
            if not actor or not actor.active or actor.institution_id!=row.institution_id:raise HTTPException(403,'Sending actor unavailable')
            await permission(session,actor,'outreach.send');draft=await get(session,Draft,row.outreach_draft_id,actor);current,approval=await approved(session,actor,draft)
            if current['fingerprint']!=batch.fingerprint:raise HTTPException(409,'Approved snapshot changed')
            op=await get(session,Opportunity,draft.opportunity_id,actor)
            if current['mode']=='external' and not settings().external_delivery_enabled:raise HTTPException(503,'External delivery disabled')
            attachments=[]
            for attachment in current['attachments']:
                if attachment['kind']=='candidate_export':
                    from ..storage.service import read
                    job=await get(session,ExportJob,attachment['export_id'],actor);content=await read(job.storage_key,actor.institution_id,'exports');mime='text/csv' if job.filename.endswith('.csv') else 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
                    if hashlib.sha256(content).hexdigest()!=attachment['sha256']:raise HTTPException(409,'Attachment checksum changed')
                else:
                    meeting=await get(session,CalendarEvent,attachment['meeting_id'],actor);content=calendar_bytes(meeting,current['recipients']);mime='text/calendar'
                if len(content)>10_000_000:raise HTTPException(422,'Attachment exceeds the safe mail size')
                attachments.append((content,mime,attachment['filename']))
        except HTTPException as error:
            row.status='suppressed';row.error_code='outreach_preflight_failed';await session.commit();continue
        row.status='submitting';row.attempts+=1;await session.commit()
        try:
            if current['mode']=='local':
                result=await TestTransport().send(row)
            else:
                from ..communications.providers import SMTPAdapter
                result=await SMTPAdapter().send(row.provider_payload['recipient']['email'],row.subject,plain(row.body),html_body=row.body,attachments=attachments,delivery_id=row.id)
                result={'status':'accepted','provider_id':result['provider_id']}
            row.status=result['status'];row.provider_id=result['provider_id'];row.error_code=None
        except TestRetryable:
            row.status='failed' if row.attempts>=3 else 'queued';row.error_code='test_transport_retryable';row.next_attempt_at=now()+timedelta(seconds=30*row.attempts)
        except (smtplib.SMTPAuthenticationError,smtplib.SMTPRecipientsRefused,smtplib.SMTPSenderRefused,smtplib.SMTPDataError) as error:
            # These explicit negative replies prove non-acceptance. A socket
            # failure after DATA remains uncertain and is never auto-retried.
            code=getattr(error,'smtp_code',550)
            row.status='queued' if 400<=code<500 and row.attempts<3 else 'failed'
            row.error_code='smtp_temporary_rejection' if 400<=code<500 else 'smtp_rejected'
            row.next_attempt_at=now()+timedelta(seconds=60*row.attempts) if row.status=='queued' else None
        except Exception:
            row.status='reconciliation_required';row.error_code='uncertain_provider_outcome'
        identity='delivery:'+row.id+':'+str(row.attempts)+':'+row.status
        session.add(MessageEvent(institution_id=row.institution_id,delivery_id=row.id,identity=identity,kind=row.status,evidence={'mode':current['mode'],'provider_id':row.provider_id,'attempt':row.attempts}))
        if row.status in {'accepted','test_accepted'}:activity(session,actor,op,'outreach.'+row.status,'SMTP accepted submission' if row.status=='accepted' else 'Test transport captured a message; no external delivery',{'delivery_id':row.id,'contact_id':row.contact_id})
        if row.status in {'failed','test_bounced','reconciliation_required'}:await notify(session,actor,'Outreach delivery needs attention',{'delivery_id':row.id,'status':row.status,'source':'Local test transport' if current['mode']=='local' else 'SMTP submission evidence','observed_at':now().isoformat(),'suggested_action':'Review delivery history before retrying; unknown sends require reconciliation.'},identity)
        if draft.meeting_id and row.status in {'accepted','test_accepted'}:
            meeting=await get(session,CalendarEvent,draft.meeting_id,actor);meeting.invitation_state='test_invitation_captured' if current['mode']=='local' else 'invitation_requested'
        await session.commit()
    return True

class TestRetryable(Exception):pass
class TestTransport:
    async def send(self,row):
        # Only synthetic/local outcomes; this adapter performs no network calls.
        outcome=(row.provider_payload or {}).get('test_outcome','accepted')
        if outcome=='retry' and row.attempts==1:raise TestRetryable()
        if outcome=='unknown':raise RuntimeError('Synthetic uncertain submission')
        return {'status':'test_bounced' if outcome=='bounce' else 'test_accepted','provider_id':'local-test:'+row.id}
