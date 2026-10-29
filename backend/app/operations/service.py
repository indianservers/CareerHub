import uuid
from datetime import timezone
from fastapi import HTTPException
from sqlalchemy import select, func, update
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
    for field,model in {'company_id':Company,'relationship_owner_id':User,'coordinator_id':User,'campus_id':__import__('backend.app.student360.models',fromlist=['Campus']).Campus,'hr_contact_id':HR}.items():
        if data.get(field):
            row=await get(session,model,data[field],actor)
            if model==User and not row.active:raise HTTPException(422,'An assigned staff account is disabled')
            if field=='hr_contact_id' and company_id and row.company_id!=company_id:
                raise HTTPException(422,'HR contact belongs to a different company')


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


async def save_rule(session,actor,rule_set,expression,draft=False,restored_from=None):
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


async def run_evaluation(session,actor,rule,student_ids=None,persist=True):
    if rule.draft: raise HTTPException(409,'Finalize draft criteria before evaluating')
    role=await get(session,JobRole,rule.job_role_id,actor) if rule.job_role_id else None
    drive=await get(session,Drive,role.drive_id,actor) if role else None
    facts=await bulk_facts(session,actor.institution_id,student_ids,drive.company_id if drive else None)
    items=[]
    detail_rows=[]
    for student_id,record in facts.items():
        result,details=evaluate(rule.expression,record)
        outcome='eligible' if result is True else 'ineligible' if result is False else 'pending'
        if persist:
            row=Evaluation(id=str(uuid.uuid4()),institution_id=actor.institution_id,student_id=student_id,rule_id=rule.id,outcome=outcome,reasons=details,
                facts=jsonable(record),student_record_version=record['student_record_version'],evaluated_at=now())
            session.add(row)
            detail_rows.extend(EvaluationDetail(institution_id=actor.institution_id,evaluation_id=row.id,condition_path=detail['path'],outcome=detail['outcome'],explanation=detail['explanation']) for detail in details)
            items.append({**jsonable(raw(row)),'name':record['name'],'roll_number':record['roll_number']})
        else:
            items.append({'student_id':student_id,'outcome':outcome,'reasons':details,'facts':jsonable(record)})
    await session.flush()
    session.add_all(detail_rows)
    await session.flush()
    return items


async def lock_calendar(session,actor):
    # Institution lock serializes concurrent schedule validation and commit.
    await session.scalar(select(Institution).where(Institution.id==actor.institution_id).with_for_update())


async def conflicts(session,actor,starts,ends,resources,coordinator=None,exclude=None,drive_id=None):
    query=select(CalendarEvent).where(CalendarEvent.institution_id==actor.institution_id,CalendarEvent.status!='cancelled',CalendarEvent.starts_at<ends,CalendarEvent.ends_at>starts)
    if exclude: query=query.where(CalendarEvent.id!=exclude)
    candidates=(await session.scalars(query)).all()
    participants={}
    if drive_id and candidates:
        from collections import defaultdict
        participants=defaultdict(set)
        drive_ids={drive_id,*[row.drive_id for row in candidates]}
        applications=(await session.execute(select(JobRole.drive_id,Application.student_id).join(JobRole,JobRole.id==Application.job_role_id).where(JobRole.drive_id.in_(drive_ids),Application.institution_id==actor.institution_id,Application.status.not_in(['rejected','withdrawn'])))).all()
        selected=(await session.execute(select(JobRole.drive_id,ShortlistMember.student_id).join(Shortlist,Shortlist.id==ShortlistMember.shortlist_id).join(JobRole,JobRole.id==Shortlist.job_role_id).where(JobRole.drive_id.in_(drive_ids),ShortlistMember.institution_id==actor.institution_id,ShortlistMember.removed==False))).all()
        for group,id in [*applications,*selected]:participants[group].add(id)
    return [row for row in candidates if set(row.resource_ids)&set(resources) or (coordinator and row.coordinator_id==coordinator) or (drive_id and participants.get(drive_id,set())&participants.get(row.drive_id,set()))]


async def validate_event(session,actor,data,drive):
    await links(session,actor,data,drive.company_id)
    for id in data.get('resource_ids',[]): await get(session,CalendarResource,id,actor)
    for id in data.get('department_ids',[]): await get(session,Department,id,actor)
    if drive.status in {'cancelled','archived','completed'}: raise HTTPException(409,'This drive cannot be scheduled')


async def affected(session,actor,drive_id):
    roles=(await session.scalars(select(JobRole.id).where(JobRole.drive_id==drive_id,JobRole.institution_id==actor.institution_id))).all()
    students=set((await session.scalars(select(Application.student_id).where(Application.job_role_id.in_(roles),Application.institution_id==actor.institution_id,Application.status.not_in(['rejected','withdrawn'])))).all())
    lists=(await session.scalars(select(Shortlist.id).where(Shortlist.job_role_id.in_(roles),Shortlist.institution_id==actor.institution_id))).all()
    students.update((await session.scalars(select(ShortlistMember.student_id).where(ShortlistMember.shortlist_id.in_(lists),ShortlistMember.removed==False))).all())
    rows=(await session.scalars(select(Student).where(Student.id.in_(students),Student.institution_id==actor.institution_id))).all()
    return [{'id':row.id,'name':row.full_name,'roll_number':row.roll_number} for row in rows]
