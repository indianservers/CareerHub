import uuid
from datetime import timezone
from fastapi import HTTPException
from sqlalchemy import select, func, update, insert
from ..models import Audit, Student, Institution, User, Department, now
from ..student360 import service as student_svc
from ..student360.placement_models import *
from .models import *
from .eligibility import validate_rule, evaluate, bulk_facts

get=student_svc.get
raw=student_svc.raw
jsonable=student_svc.jsonable


def values(data):
    return {key:str(value) if isinstance(value,uuid.UUID) else [str(v) if isinstance(v,uuid.UUID) else v for v in value] if isinstance(value,list) else value for key,value in data.items()}


def audit(session,request,actor,action,row,detail=None):
    session.add(Audit(institution_id=actor.institution_id,actor_id=actor.id,action='operations.'+action,entity=row.__tablename__,entity_id=row.id,
        correlation_id=request.state.correlation_id,summary=jsonable(detail or {})))


async def links(session,actor,data,company_id=None):
    for field,model in {'company_id':Company,'relationship_owner_id':User,'coordinator_id':User,'assistant_id':User,'campus_id':__import__('backend.app.student360.models',fromlist=['Campus']).Campus,'hr_contact_id':HR,'backup_hr_contact_id':HR}.items():
        if data.get(field):
            row=await get(session,model,data[field],actor)
            if model==User and not row.active:raise HTTPException(422,'An assigned staff account is disabled')
            if model==User:
                roles=await student_svc.role_names(session,row)
                if not roles&{'officer','assistant'}:raise HTTPException(422,'Assign an authorized placement staff member')
                if field=='assistant_id'and 'assistant'not in roles:raise HTTPException(422,'Assistant responsibility requires the assistant role')
            if field in {'hr_contact_id','backup_hr_contact_id'} and company_id:
                if row.company_id!=company_id or row.archived_at or row.contact_status=='inactive':raise HTTPException(422,'Choose an active HR association at this company')
    for batch in data.get('eligible_batch_ids',[]):await get(session,__import__('backend.app.models',fromlist=['Batch']).Batch,batch,actor)


async def version(session,row,expected):
    await student_svc.optimistic(session,row,expected)


async def latest_rule(session,actor,role_id):
    row=await session.scalar(select(EligibilityRule).where(EligibilityRule.institution_id==actor.institution_id,EligibilityRule.job_role_id==role_id,EligibilityRule.draft==False).order_by(EligibilityRule.version.desc()).limit(1))
    if not row: raise HTTPException(409,'This role has no finalized eligibility criteria')
    return row


def opening_rule(opening):
    requirements=opening.requirements or {}; conditions=[]
    for field,source in [('class10_percentage','minimum_class10_percentage'),('class12_percentage','minimum_class12_percentage'),('diploma_percentage','minimum_diploma_percentage'),('degree_cgpa','minimum_degree_cgpa'),('degree_percentage','minimum_degree_percentage')]:
        if requirements.get(source) is not None: conditions.append({'field':field,'operator':'gte','value':requirements[source]})
    for field,source in [('active_backlogs','maximum_active_backlogs'),('historical_backlogs','maximum_historical_backlogs'),('education_gap_months','maximum_education_gap_months')]:
        if requirements.get(source) is not None: conditions.append({'field':field,'operator':'lte','value':requirements[source]})
    for field,source in [('course_id','eligible_degree_programs'),('department','eligible_branches'),('graduation_year','graduation_batch')]:
        if requirements.get(source): conditions.append({'field':field,'operator':'in','value':requirements[source]})
    if requirements.get('required_skills'): conditions.append({'field':'skills','operator':'contains','value':requirements['required_skills']})
    return {'op':'and','children':conditions or [{'field':'graduation_year','operator':'exists'}]}


async def save_rule(session,actor,rule_set,expression,draft=False,restored_from=None,matching=False):
    from ..matching.models import Requirement
    if not matching and await session.scalar(select(Requirement.id).where(Requirement.institution_id==actor.institution_id,Requirement.rule_set_id==rule_set.id)):
        raise HTTPException(409,'Edit this requirement in Placement Intelligence so academic and skill criteria remain versioned together')
    if rule_set.archived_at: raise HTTPException(409,'Restore the archived template before editing')
    institution=await session.get(Institution,actor.institution_id)
    expression=validate_rule(expression,institution.config.get('allow_previous_rejection_filter',False))
    await session.scalar(select(RuleSet).where(RuleSet.id==rule_set.id).with_for_update())
    number=(await session.scalar(select(func.max(EligibilityRule.version)).where(EligibilityRule.rule_set_id==rule_set.id)) or 0)+1
    if rule_set.job_role_id:
        number=max(number,(await session.scalar(select(func.max(EligibilityRule.version)).where(EligibilityRule.job_role_id==rule_set.job_role_id)) or 0)+1)
    rule=EligibilityRule(institution_id=actor.institution_id,job_role_id=rule_set.job_role_id,rule_set_id=rule_set.id,version=number,expression=expression,created_by=actor.id,draft=draft,restored_from_id=restored_from)
    session.add(rule); await session.flush()
    def visit(node,path='0'):
        if 'op'in node:
            for index,child in enumerate(node['children']): visit(child,path+'.'+str(index))
        else:
            session.add(Condition(institution_id=actor.institution_id,rule_version_id=rule.id,path=path,field=node['field'],operator=node['operator'],value={'value':node.get('value')}))
    visit(expression)
    return rule


async def run_evaluation(session,actor,rule,student_ids=None,persist=True,facts_override=None,context=None):
    from ..matching.models import Version
    if not rule.job_role_id and await session.scalar(select(Version.id).where(Version.institution_id==actor.institution_id,Version.rule_id==rule.id)):
        raise HTTPException(409,'Run this requirement through Placement Intelligence to evaluate its complete academic and skill criteria')
    if rule.draft: raise HTTPException(409,'Finalize draft criteria before evaluating')
    role=context[0]if context else await get(session,JobRole,rule.job_role_id,actor) if rule.job_role_id else None
    drive=context[1]if context else await get(session,Drive,role.drive_id,actor) if role else None
    facts=facts_override if facts_override is not None else await bulk_facts(session,actor.institution_id,student_ids,drive.company_id if drive else None)
    from ..lifecycle.models import PlacementPolicy,PolicyException
    from ..lifecycle.service import snapshot_policy_reasons
    policy=context[2]if context else await session.scalar(select(PlacementPolicy).where(PlacementPolicy.institution_id==actor.institution_id).order_by(PlacementPolicy.version.desc()).limit(1))if role else None
    exceptions=context[3]if context else (await session.scalars(select(PolicyException).where(PolicyException.policy_id==policy.id,PolicyException.student_id.in_(facts),PolicyException.institution_id==actor.institution_id,PolicyException.expires_at>now()))).all()if policy else []
    items=[]
    detail_rows=[]
    evaluation_rows=[]
    for student_id,record in facts.items():
        record['placement_policy_version']=policy.version if policy else None
        result,details=evaluate(rule.expression,record)
        if drive and drive.eligible_batch_ids and record.get('academic_batch_id')not in drive.eligible_batch_ids:
            missing=record.get('academic_batch_id')is None
            result=(None if result is not False else False)if missing else False
            details.append({'path':'drive.batches','outcome':'pending'if missing else'ineligible','explanation':'Academic batch is missing'if missing else'Student is outside the drive’s configured academic batches'})
        if policy:
            policy_failures=snapshot_policy_reasons(policy,role,drive,record,exceptions)
            if policy_failures:
                result=False
                details.extend({'path':f'policy.{policy.version}.{failure["rule"]}','outcome':'ineligible','explanation':failure['message'],'policy_version':policy.version}for failure in policy_failures)
        outcome='eligible' if result is True else 'ineligible' if result is False else 'pending'
        if persist:
            stamp=now()
            row={'id':str(uuid.uuid4()),'institution_id':actor.institution_id,'student_id':student_id,'rule_id':rule.id,'outcome':outcome,'reasons':details,'facts':jsonable(record),'student_record_version':record['student_record_version'],'evaluated_at':stamp,'created_at':stamp,'updated_at':stamp,'record_version':1}
            evaluation_rows.append(row)
            detail_rows.extend({'institution_id':actor.institution_id,'evaluation_id':row['id'],'condition_path':detail['path'],'outcome':detail['outcome'],'explanation':detail['explanation']}for detail in details)
            items.append({**jsonable(row),'name':record['name'],'roll_number':record['roll_number']})
        else:
            items.append({'student_id':student_id,'outcome':outcome,'reasons':details,'facts':jsonable(record)})
    # Insert snapshots first, then their explanations in bounded batches. The caller
    # owns the transaction, so failures still roll back the entire evaluation.
    for offset in range(0,len(evaluation_rows),500):await session.execute(insert(Evaluation),evaluation_rows[offset:offset+500])
    for offset in range(0,len(detail_rows),1000):await session.execute(insert(EvaluationDetail),detail_rows[offset:offset+1000])
    return items


async def lock_calendar(session,actor):
    # Institution lock serializes concurrent schedule validation and commit.
    await session.scalar(select(Institution).where(Institution.id==actor.institution_id).with_for_update())


async def conflicts(session,actor,starts,ends,resources,coordinator=None,exclude=None,drive_id=None,hr_contact_id=None):
    query=select(CalendarEvent).where(CalendarEvent.institution_id==actor.institution_id,CalendarEvent.status!='cancelled',CalendarEvent.starts_at<ends,CalendarEvent.ends_at>starts)
    if exclude: query=query.where(CalendarEvent.id!=exclude)
    candidates=(await session.scalars(query)).all()
    # An HR person may have several employer associations; compare identity,
    # not just the contact row, when preventing double bookings.
    target_event=await session.get(CalendarEvent,exclude) if exclude else None
    target_drive_id=drive_id or (target_event.drive_id if target_event else None)
    target_drive=await session.get(Drive,target_drive_id) if target_drive_id else None
    target_hr=hr_contact_id or (target_event.hr_contact_id if target_event else None) or (target_drive.hr_contact_id if target_drive else None)
    drive_rows=(await session.scalars(select(Drive).where(Drive.institution_id==actor.institution_id,Drive.id.in_([row.drive_id for row in candidates if row.drive_id])))).all() if candidates else []
    drive_hr={row.id:row.hr_contact_id for row in drive_rows}
    hr_ids={value for value in [target_hr,*[row.hr_contact_id or drive_hr.get(row.drive_id) for row in candidates]] if value}
    contacts=(await session.scalars(select(HR).where(HR.institution_id==actor.institution_id,HR.id.in_(hr_ids)))).all() if hr_ids else []
    identities={row.id:row.person_id or row.id for row in contacts}
    target_identity=identities.get(target_hr)
    participants={}
    if drive_id and candidates:
        from collections import defaultdict
        participants=defaultdict(set)
        drive_ids={drive_id,*[row.drive_id for row in candidates]}
        applications=(await session.execute(select(JobRole.drive_id,Application.student_id).join(JobRole,JobRole.id==Application.job_role_id).where(JobRole.drive_id.in_(drive_ids),Application.institution_id==actor.institution_id,Application.status.not_in(['rejected','withdrawn'])))).all()
        selected=(await session.execute(select(JobRole.drive_id,ShortlistMember.student_id).join(Shortlist,Shortlist.id==ShortlistMember.shortlist_id).join(JobRole,JobRole.id==Shortlist.job_role_id).where(JobRole.drive_id.in_(drive_ids),ShortlistMember.institution_id==actor.institution_id,ShortlistMember.removed==False))).all()
        for group,id in [*applications,*selected]:participants[group].add(id)
    return [row for row in candidates if (target_identity and identities.get(row.hr_contact_id or drive_hr.get(row.drive_id))==target_identity) or set(row.resource_ids)&set(resources) or (coordinator and row.coordinator_id==coordinator) or (drive_id and participants.get(drive_id,set())&participants.get(row.drive_id,set()))]


async def validate_event(session,actor,data,drive):
    await links(session,actor,data,drive.company_id)
    for id in data.get('resource_ids',[]): await get(session,CalendarResource,id,actor)
    for id in data.get('department_ids',[]): await get(session,Department,id,actor)
    if drive.status in {'cancelled','archived','completed','postponed'}: raise HTTPException(409,'This drive cannot be scheduled')
    expected=data.get('expected_attendees') or (data.get('participants') or {}).get('expected_attendees',0)
    if expected:
        resources=(await session.scalars(select(CalendarResource).where(CalendarResource.institution_id==actor.institution_id,CalendarResource.id.in_(data.get('resource_ids',[]))))).all()
        facilities=[r for r in resources if r.kind in {'venue','room','lab','auditorium','computer_lab'}]
        if facilities and (any(r.capacity is None for r in facilities) or sum(r.capacity for r in facilities)<expected):raise HTTPException(422,'Selected facilities have insufficient or unconfirmed capacity for the expected audience')


async def affected(session,actor,drive_id):
    roles=(await session.scalars(select(JobRole.id).where(JobRole.drive_id==drive_id,JobRole.institution_id==actor.institution_id))).all()
    students=set((await session.scalars(select(Application.student_id).where(Application.job_role_id.in_(roles),Application.institution_id==actor.institution_id,Application.status.not_in(['rejected','withdrawn'])))).all())
    lists=(await session.scalars(select(Shortlist.id).where(Shortlist.job_role_id.in_(roles),Shortlist.institution_id==actor.institution_id))).all()
    students.update((await session.scalars(select(ShortlistMember.student_id).where(ShortlistMember.shortlist_id.in_(lists),ShortlistMember.removed==False))).all())
    rows=(await session.scalars(select(Student).where(Student.id.in_(students),Student.institution_id==actor.institution_id))).all()
    return [{'id':row.id,'name':row.full_name,'roll_number':row.roll_number} for row in rows]
