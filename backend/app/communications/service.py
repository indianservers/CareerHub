"""Deterministic template rendering and bounded, authorized audiences."""
import hashlib, json, re
from string import Formatter
from fastapi import HTTPException
from sqlalchemy import select
from ..models import Student, User, now
from ..student360.placement_models import Application, Interview, Offer, JobRole, Drive
from ..operations.models import ShortlistMember, Shortlist
from ..student360.placement_models import Evaluation
from .models import MessageTemplate, MessageDelivery, MessageBatch, CommunicationConsent

VARIABLES={'student_name','company','job_role','drive_date','venue','application_deadline'}
async def names_visible(session,actor):
    from ..student360 import service as students
    if await students.is_officer(session,actor):return True
    rules=await students.policies(session,actor)
    return not any(rule.field in {'first_name','middle_name','last_name','full_name'}and rule.privacy=='confidential'for rule in rules)

DEFAULTS=[
 ('drive_announcement','New company drive','Recruitment drive: {company}','Dear {student_name}, a recruitment drive for {job_role} is available. Check your portal for verified eligibility and details.'),
 ('application_opening','Applications open','Applications open: {company}','Dear {student_name}, applications for {job_role} are open. Deadline: {application_deadline}.'),
 ('deadline_reminder','Application deadline','Application reminder: {company}','Dear {student_name}, the application deadline is {application_deadline}. Check your portal before applying.'),
 ('shortlist','Shortlist published','Shortlist: {company}','Dear {student_name}, a shortlist update is available in your placement portal.'),
 ('aptitude','Aptitude schedule','Assessment: {company}','Dear {student_name}, your assessment is scheduled for {drive_date} at {venue}. Check the portal for details.'),
 ('interview','Interview invitation','Interview: {company}','Dear {student_name}, your interview is scheduled for {drive_date} at {venue}.'),
 ('reschedule','Interview rescheduled','Schedule update: {company}','Dear {student_name}, your interview schedule changed to {drive_date} at {venue}. Check your portal.'),
 ('result','Selection result','Result update: {company}','Dear {student_name}, a released recruitment result is available in your portal.'),
 ('offer','Offer release','Offer update: {company}','Dear {student_name}, your offer is available through your secure placement portal.'),
 ('joining','Joining reminder','Joining reminder: {company}','Dear {student_name}, review your joining details and confirm your status through the portal.'),
 ('academic_correction','Academic correction','Academic record review','Dear {student_name}, please review the academic correction request in your portal.'),
 ('certificate','Certificate verification','Certificate verification update','Dear {student_name}, your certificate verification status has changed. Check your portal.'),
]

def validate_template(text):
    try:
        for _,field,spec,conversion in Formatter().parse(text):
            if field is not None and (field not in VARIABLES or spec or conversion):raise ValueError()
    except ValueError:raise HTTPException(422,'Use only approved template variables without formatting expressions')

def render(text,values):
    validate_template(text)
    return text.format_map({key:str(values.get(key) or 'See portal')for key in VARIABLES})

async def templates(session,actor):
    rows=(await session.scalars(select(MessageTemplate).where(MessageTemplate.institution_id==actor.institution_id).order_by(MessageTemplate.name,MessageTemplate.channel))).all()
    return rows

async def audience(session,actor,data):
    from uuid import UUID
    allowed={'kind','student_ids','department_id','batch_id','drive_id','shortlist_id','company_id'}
    if set(data)-allowed:raise HTTPException(422,'Unknown audience option')
    try:
        for key in ['department_id','batch_id','drive_id','shortlist_id','company_id']:
            if data.get(key):UUID(data[key])
        if isinstance(data.get('student_ids'),list):
            for id in data['student_ids']:UUID(id)
    except (ValueError,TypeError,AttributeError):raise HTTPException(422,'Audience identifiers must be valid UUIDs')
    kind=data.get('kind','individual')
    query=select(Student).where(Student.institution_id==actor.institution_id,Student.status!='archived')
    if kind=='individual':
        ids=data.get('student_ids',[])
        if not isinstance(ids,list)or not 1<=len(ids)<=2000 or any(not isinstance(i,str)for i in ids):raise HTTPException(422,'Select 1–2000 students')
        query=query.where(Student.id.in_(ids))
    elif kind in {'department','batch'}:
        field=Student.department_id if kind=='department'else Student.batch_id
        value=data.get(kind+'_id')
        if not value:raise HTTPException(422,'Select the audience cohort')
        query=query.where(field==value)
    elif kind=='company':
        if not data.get('company_id'):raise HTTPException(422,'Select a company')
        query=query.where(Student.id.in_(select(Application.student_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(Application.institution_id==actor.institution_id,Drive.institution_id==actor.institution_id,Drive.company_id==data['company_id'])))
    elif kind=='shortlist':
        query=query.where(Student.id.in_(select(ShortlistMember.student_id).join(Shortlist,Shortlist.id==ShortlistMember.shortlist_id).where(Shortlist.institution_id==actor.institution_id,Shortlist.id==data.get('shortlist_id'),Shortlist.finalized.is_(True),ShortlistMember.removed.is_(False))))
    elif kind in {'applicants','interview','selected','eligible'}:
        drive=data.get('drive_id')
        if not drive:raise HTTPException(422,'Select a drive')
        role_ids=select(JobRole.id).where(JobRole.institution_id==actor.institution_id,JobRole.drive_id==drive)
        if kind=='eligible':
            from ..student360.placement_models import EligibilityRule
            from sqlalchemy import func
            latest=select(Evaluation.student_id,Evaluation.outcome,func.row_number().over(partition_by=[Evaluation.student_id,Evaluation.rule_id],order_by=Evaluation.evaluated_at.desc()).label('rank')).join(EligibilityRule,EligibilityRule.id==Evaluation.rule_id).where(Evaluation.institution_id==actor.institution_id,EligibilityRule.job_role_id.in_(role_ids)).subquery()
            query=query.where(Student.id.in_(select(latest.c.student_id).where(latest.c.rank==1,latest.c.outcome=='eligible')))
        else:
            apps=select(Application.student_id).where(Application.institution_id==actor.institution_id,Application.job_role_id.in_(role_ids))
            if kind=='selected':apps=apps.where(Application.status.in_(['selected','offer_released']))
            if kind=='interview':apps=apps.where(Application.id.in_(select(Interview.application_id).where(Interview.institution_id==actor.institution_id,Interview.status!='cancelled')))
            query=query.where(Student.id.in_(apps))
    else:raise HTTPException(422,'Unknown audience kind')
    rows=(await session.scalars(query.order_by(Student.id).limit(2001))).all()
    if len(rows)>2000:raise HTTPException(422,'Refine audience to at most 2000 students')
    if kind=='individual'and len(rows)!=len(set(data['student_ids'])):raise HTTPException(404,'Audience contains unavailable students')
    return rows

async def create_batch(session,actor,data):
    from .router import MessageInput
    payload=MessageInput.model_validate(data)
    fingerprint=hashlib.sha256(json.dumps(payload.model_dump(mode='json'),sort_keys=True).encode()).hexdigest()
    existing=await session.scalar(select(MessageBatch).where(MessageBatch.institution_id==actor.institution_id,MessageBatch.actor_id==actor.id,MessageBatch.idempotency_key==payload.idempotency_key))
    if existing:
        if existing.fingerprint!=fingerprint:raise HTTPException(409,'Idempotency key already used with different content')
        return existing
    template=await session.get(MessageTemplate,str(payload.template_id))
    if not template or template.institution_id!=actor.institution_id:raise HTTPException(404,'Template not found')
    if payload.channel=='whatsapp'and not template.approved:raise HTTPException(409,'WhatsApp requires an approved template')
    if template.channel!=payload.channel:raise HTTPException(422,'Template channel mismatch')
    if payload.scheduled_at and (payload.scheduled_at.tzinfo is None or payload.scheduled_at <= now()):
        raise HTTPException(422,'Schedule a future time including its timezone')
    students=await audience(session,actor,payload.audience)
    if not students:raise HTTPException(422,'No authorized recipients match')
    if payload.review_token:
        from ..grids.models import GridToken
        from datetime import timezone
        review=await session.scalar(select(GridToken).where(GridToken.id==str(payload.review_token),GridToken.institution_id==actor.institution_id,GridToken.user_id==actor.id,GridToken.module=='communications',GridToken.kind=='message_review').with_for_update())
        expected=hashlib.sha256(json.dumps(payload.model_dump(mode='json',exclude={'review_token'}),sort_keys=True).encode()).hexdigest()
        if not review or review.used or review.expires_at.replace(tzinfo=timezone.utc)<=now()or review.fingerprint!=expected or review.payload['ids']!=sorted(s.id for s in students)or review.payload['template_version']!=template.record_version:raise HTTPException(409,'Message audience or template changed; preview again')
        review.used=True
    row=MessageBatch(institution_id=actor.institution_id,actor_id=actor.id,idempotency_key=payload.idempotency_key,fingerprint=fingerprint,channel=payload.channel,audience=payload.audience)
    session.add(row);await session.flush()
    for student in students:
        values={**payload.variables,'student_name':student.full_name}
        session.add(MessageDelivery(institution_id=actor.institution_id,batch_id=row.id,student_id=student.id,user_id=student.user_id,channel=payload.channel,subject=render(template.subject,values),body=render(template.body,values),priority=payload.priority,next_attempt_at=payload.scheduled_at,provider_payload={'template_id':template.id,'template':template.provider_template,'language':template.language,'parameters':[values.get(key,'') for key in __import__('re').findall(r'{([a-z_]+)}',template.body)]} if payload.channel=='whatsapp' else None))
    return row
