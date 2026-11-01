"""Version-bound live matching and auditable shortlist governance."""
import hashlib, json
from collections import Counter
from types import SimpleNamespace
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request, Query
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import select
from ..core import db
from ..models import now, Institution, User
from ..security import require
from ..student360 import service as students
from .models import RuleSet, EligibilityRule, Shortlist, ShortlistMember, ShortlistEvent, Evaluation
from . import service as svc
from .eligibility import validate_rule, evaluate

router=APIRouter(prefix='/api/v1/operations',tags=['Advanced selection'])
class Preview(BaseModel):
    model_config=ConfigDict(extra='forbid')
    expression:dict
    baseline_version_id:UUID
    page:int=Field(default=1,ge=1)
    size:int=Field(default=5,ge=1,le=100)
    q:str=Field(default='',max_length=200)
    outcome:str=Field(default='eligible',pattern='^(eligible|ineligible|pending)$')
class SelectionAction(BaseModel):
    model_config=ConfigDict(extra='forbid')
    action:str
    expected_version:int=Field(ge=1)
    reason:str=Field(default='',max_length=1000)
class Members(BaseModel):
    model_config=ConfigDict(extra='forbid')
    expected_version:int=Field(ge=1)
    student_ids:list[UUID]=Field(min_length=1,max_length=20000)
    override_reason:str=Field(default='',max_length=1000)

def event(session,actor,row,action,detail):
    session.add(ShortlistEvent(institution_id=actor.institution_id,shortlist_id=row.id,actor_id=actor.id,action=action,detail=detail))

@router.post('/rule-sets/{id}/preview')
async def preview(id:UUID,data:Preview,actor=Depends(require('companies.write')),reader=Depends(require('students.read')),session=Depends(db)):
    rules=await svc.get(session,RuleSet,str(id),actor)
    base=await svc.get(session,EligibilityRule,str(data.baseline_version_id),actor)
    if base.rule_set_id!=rules.id:raise HTTPException(422,'Baseline must belong to this ruleset')
    institution=await session.get(Institution,actor.institution_id)
    expression=validate_rule(data.expression,institution.config.get('allow_previous_rejection_filter',False))
    rule=SimpleNamespace(id=base.id,version=base.version,job_role_id=rules.job_role_id,draft=False,expression=expression)
    rows=await svc.run_evaluation(session,actor,rule,persist=False)
    counts=Counter(row['outcome']for row in rows);branches=Counter();changes=Counter()
    for row in rows:
        if row['outcome']=='eligible':branches[row['facts'].get('department')or 'Unassigned']+=1
        old,_=evaluate(base.expression,row['facts'])
        previous='eligible'if old is True else'ineligible'if old is False else'pending'
        # Institutional/batch failures apply equally to both expressions.
        enforced=[reason['outcome'] for reason in row['reasons'] if reason['path'].startswith(('policy.','drive.'))]
        if 'ineligible'in enforced:previous='ineligible'
        elif 'pending'in enforced and previous=='eligible':previous='pending'
        if previous!=row['outcome']:changes[previous+' → '+row['outcome']]+=1
    digest=hashlib.sha256(json.dumps([r['facts']for r in rows],sort_keys=True,default=str).encode()).hexdigest()
    query=data.q.strip().casefold()
    matching=[r for r in rows if r['outcome']==data.outcome and (not query or query in str(r['facts'].get('name','')).casefold() or query in str(r['facts'].get('roll_number','')).casefold())]
    matching.sort(key=lambda r:(str(r['facts'].get('name','')).casefold(),str(r['student_id'])))
    # Return only bounded, display-safe facts; never expose the full eligibility
    # fact snapshot (which contains private academic and placement context).
    from ..student360.contact_summary import summaries
    contacts=await summaries(session,actor,[r['student_id'] for r in matching[(data.page-1)*data.size:data.page*data.size]])
    for r in matching:
        r['facts']={**r['facts'],**contacts.get(r['student_id'],{})}
    fields={'email','phone','name','roll_number','department','degree_cgpa','active_backlogs'}
    if not await students.is_officer(session,actor):
        hidden={(p.section,p.field) for p in await students.policies(session,actor) if p.privacy=='confidential'}
        if any(section=='master' and field in {'full_name','first_name','middle_name','last_name','preferred_name'} for section,field in hidden):fields.discard('name')
        if ('master','roll_number') in hidden:fields.discard('roll_number')
        if ('master','department_id') in hidden:fields.discard('department')
        if any(section in {'degrees','semesters'} and field in {'cgpa','sgpa'} for section,field in hidden):fields.discard('degree_cgpa')
        if any(section=='backlogs' for section,field in hidden):fields.discard('active_backlogs')
        if query and not {'name','roll_number'}<=fields:raise HTTPException(403,'Student search fields are confidential')
    items=[{'student_id':r['student_id'],'outcome':r['outcome'],'facts':{k:r['facts'].get(k) for k in fields}} for r in matching[(data.page-1)*data.size:data.page*data.size]]
    return {'items':items,'matching_total':len(matching),'page':data.page,'size':data.size,'counts':{key:counts[key]for key in ['eligible','ineligible','pending']},'total':len(rows),'eligible_percentage':round(100*counts['eligible']/len(rows),2)if rows else 0,'branches':dict(branches),'changes':dict(changes),'baseline_version_id':base.id,'baseline_version':base.version,'expression_hash':hashlib.sha256(json.dumps(expression,sort_keys=True).encode()).hexdigest(),'academic_snapshot_hash':digest,'evaluated_at':now(),'preview_only':True}

@router.post('/rule-sets/{id}/archive')
async def archive(id:UUID,data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    if not await students.is_officer(session,actor):raise HTTPException(403,'Only officers archive or restore templates')
    row=await svc.get(session,RuleSet,str(id),actor,True)
    if not row.is_template:raise HTTPException(409,'Only reusable templates may be archived')
    if not isinstance(data.get('archived'),bool):raise HTTPException(422,'Supply archived true or false')
    row.archived_at=now()if data['archived']else None
    svc.audit(session,request,actor,'rules.archive'if row.archived_at else'rules.restore',row);await session.commit();return svc.raw(row)

@router.post('/shortlists/{id}/action')
async def shortlist_action(id:UUID,data:SelectionAction,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.get(session,Shortlist,str(id),actor,True)
    if row.match_run_id:raise HTTPException(409,'Use Placement Intelligence to review this requirement-bound shortlist; publishing/notifications are not part of this workflow')
    if data.action not in {'finalize','approve','reopen'}:raise HTTPException(422,'Choose finalize, approve or reopen')
    officer=await students.is_officer(session,actor)
    if data.action in {'approve','reopen'}and not officer:raise HTTPException(403,'Only officers approve or reopen shortlists')
    if data.action=='reopen'and not data.reason.strip():raise HTTPException(422,'Reopening requires a reason')
    if data.action in {'finalize','approve'}and row.finalized:raise HTTPException(409,'Shortlist is already finalized')
    if data.action=='reopen'and not row.finalized:raise HTTPException(409,'Shortlist is already a draft')
    await svc.version(session,row,data.expected_version)
    row.finalized=data.action!='reopen'
    row.approved_by=actor.id if data.action=='approve'else None;row.approved_at=now()if data.action=='approve'else None
    event(session,actor,row,data.action,{'reason':data.reason,'record_version':row.record_version})
    if row.finalized:
        from ..lifecycle.service import notify
        notify(session,actor,'shortlist.published',row,{'shortlist_id':row.id})
    svc.audit(session,request,actor,'shortlist.'+data.action,row,{'reason':data.reason});await session.commit();return svc.raw(row)

@router.post('/shortlists/{id}/add')
async def add_members(id:UUID,data:Members,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.get(session,Shortlist,str(id),actor,True)
    if row.match_run_id:raise HTTPException(409,'Use Placement Intelligence to review this requirement-bound shortlist; publishing/notifications are not part of this workflow')
    if row.finalized:raise HTTPException(409,'Reopen a finalized shortlist before changing membership')
    ids=list(dict.fromkeys(map(str,data.student_ids)))
    rule=await svc.get(session,EligibilityRule,row.rule_version_id,actor)
    results=await svc.run_evaluation(session,actor,rule,ids)
    if len(results)!=len(ids):raise HTTPException(422,'Some students are unavailable or outside this institution')
    exceptional=[r for r in results if r['outcome']!='eligible']
    if exceptional and (not data.override_reason.strip()or not await students.is_officer(session,actor)):
        raise HTTPException(403,'Ineligible/incomplete inclusion requires an officer and an explicit override reason')
    await svc.version(session,row,data.expected_version)
    existing={m.student_id:m for m in(await session.scalars(select(ShortlistMember).where(ShortlistMember.shortlist_id==row.id))).all()}
    added=0
    for result in results:
        member=existing.get(result['student_id'])
        if member and not member.removed:continue
        if not member:
            member=ShortlistMember(institution_id=actor.institution_id,shortlist_id=row.id,student_id=result['student_id'],evaluation_id=result['id']);session.add(member)
        member.evaluation_id=result['id'];member.removed=False;member.removal_reason=None
        member.override_reason=data.override_reason if result['outcome']!='eligible'else None
        member.override_by=actor.id if member.override_reason else None
        added+=1
    event(session,actor,row,'add',{'added':added,'override_count':len(exceptional),'reason':data.override_reason})
    svc.audit(session,request,actor,'shortlist.add',row,{'added':added,'overrides':len(exceptional)})
    await session.commit();return {'added':added,'record_version':row.record_version}

@router.get('/shortlists/{id}/history')
async def shortlist_history(id:UUID,page:int=Query(1,ge=1),actor=Depends(require('companies.write')),session=Depends(db)):
    row=await svc.get(session,Shortlist,str(id),actor)
    if row.match_run_id:
        from ..matching.service import access
        await access(session,actor)
    events=(await session.scalars(select(ShortlistEvent).where(ShortlistEvent.shortlist_id==str(id),ShortlistEvent.institution_id==actor.institution_id).order_by(ShortlistEvent.created_at.desc()).offset((page-1)*20).limit(21))).all()
    authors=dict((await session.execute(select(User.id,User.name).where(User.id.in_([e.actor_id for e in events]),User.institution_id==actor.institution_id))).all())
    return {'items':[{**svc.raw(e),'actor_name':authors.get(e.actor_id,'Legacy record')}for e in events[:20]],'has_more':len(events)>20}

@router.post('/shortlists/{id}/recheck')
async def recheck_shortlist(id:UUID,actor=Depends(require('companies.write')),reader=Depends(require('students.read')),session=Depends(db)):
    """Preview a fresh role-wide cohort; existing reviewed membership is immutable."""
    row=await svc.get(session,Shortlist,str(id),actor)
    if row.match_run_id:raise HTTPException(409,'Refresh requirement-bound shortlists in Placement Intelligence')
    rule=await session.scalar(select(EligibilityRule).where(
        EligibilityRule.institution_id==actor.institution_id,
        EligibilityRule.job_role_id==row.job_role_id,EligibilityRule.draft.is_(False)
    ).order_by(EligibilityRule.version.desc(),EligibilityRule.created_at.desc()).limit(1))
    if not rule:raise HTTPException(409,'No published criteria for this role')
    results=await svc.run_evaluation(session,actor,rule,persist=False)
    previous=set((await session.scalars(select(ShortlistMember.student_id).where(
        ShortlistMember.institution_id==actor.institution_id,ShortlistMember.shortlist_id==row.id,
        ShortlistMember.removed.is_(False)))).all())
    eligible={item['student_id'] for item in results if item['outcome']=='eligible'}
    by_id={item['student_id']:item for item in results}
    show_names=await students.is_officer(session,actor) or not any(
        p.section=='master' and p.field in {'full_name','first_name','middle_name','last_name','preferred_name'} and p.privacy=='confidential'
        for p in await students.policies(session,actor))
    # Only return identifiers and outcomes; private academic facts stay in Explain/profile.
    return {'job_role_id':row.job_role_id,'rule_version_id':rule.id,'rule_version':rule.version,
        'previous_rule_version_id':row.rule_version_id,'student_ids':sorted(eligible),
        'student_labels':{key:(value['facts'].get('name') or key) if show_names else 'Restricted student' for key,value in by_id.items()},
        'retained':len(previous&eligible),'additions':sorted(eligible-previous),
        'removals':[{'student_id':value,'outcome':by_id[value]['outcome'] if value in by_id else 'unavailable'} for value in sorted(previous-eligible)],
        'scope':'All currently eligible students for this role. Existing manual exclusions and exceptions require fresh review.'}

@router.get('/shortlists/{id}/compare/{other}')
async def compare(id:UUID,other:UUID,page:int=Query(1,ge=1),actor=Depends(require('companies.write')),session=Depends(db)):
    left=await svc.get(session,Shortlist,str(id),actor);right=await svc.get(session,Shortlist,str(other),actor)
    if left.match_run_id or right.match_run_id:
        from ..matching.service import access
        await access(session,actor)
    rows=(await session.execute(select(ShortlistMember.shortlist_id,ShortlistMember.student_id).where(ShortlistMember.shortlist_id.in_([left.id,right.id]),ShortlistMember.institution_id==actor.institution_id,ShortlistMember.removed==False))).all()
    a={student for shortlist,student in rows if shortlist==left.id};b={student for shortlist,student in rows if shortlist==right.id}
    differences=sorted([{'student_id':value,'membership':'left_only'}for value in a-b]+[{'student_id':value,'membership':'right_only'}for value in b-a],key=lambda r:r['student_id'])
    return {'left':left.name,'right':right.name,'shared':len(a&b),'left_only':len(a-b),'right_only':len(b-a),'total':len(differences),'items':differences[(page-1)*20:page*20]}


@router.post('/rule-sets/{id}/clone',status_code=201)
async def clone(id:UUID,data:dict,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    source=await svc.get(session,RuleSet,str(id),actor)
    if source.archived_at:raise HTTPException(409,'Restore the template before cloning')
    version=await svc.get(session,EligibilityRule,data.get('version_id'),actor)
    if version.rule_set_id!=source.id:raise HTTPException(422,'Version belongs to another template')
    name=data.get('name','')
    if not isinstance(name,str)or not name.strip()or len(name)>160:raise HTTPException(422,'Template name required')
    row=RuleSet(institution_id=actor.institution_id,name=name,company_id=source.company_id,is_template=True,created_by=actor.id)
    session.add(row);await session.flush()
    expression=data.get('expression',version.expression)
    new=await svc.save_rule(session,actor,row,expression)
    svc.audit(session,request,actor,'rules.clone',row,{'source':source.id,'version_id':version.id});await session.commit()
    return {'rule_set':svc.raw(row),'version':svc.raw(new)}
