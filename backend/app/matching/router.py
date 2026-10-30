"""Staff-only placement research. Deterministic matching never sends messages."""
import io,json,re,uuid
from collections import Counter
from datetime import timedelta,timezone
from typing import Literal
from fastapi import APIRouter,Depends,HTTPException,Request,UploadFile,File
from fastapi.responses import Response
from pydantic import Field,ValidationError
from sqlalchemy import select,func,text
from ..core import db,settings
from ..models import Company,Student,User,Department,Course,now
from ..security import require,permissions
from ..operations import service as ops
from ..operations.models import RuleSet,EligibilityRule,Shortlist,ShortlistMember,ShortlistEvent,ExportJob,JobOpening
from ..operations.crm import staff
from ..discovery.models import Prospect as CompanyProspect,Source as CompanySource
from ..discovery.router import get,scope,signed,verify,version
from ..discovery.schemas import Strict
from .models import Requirement,Version,Source,Configuration,Run,Result,Activity,Brief,AIUsage
from .schemas import Criteria,Cohort,Config,Save,Proposal,SourceText,Select
from . import service as svc,engine,ai,documents

router=APIRouter(prefix='/api/v1/placement-matching',tags=['Placement Intelligence · Phase 3'])

async def read(actor=Depends(require('companies.read')),session=Depends(db)):
    await svc.access(session,actor);return actor

def public(row):return ops.jsonable(ops.raw(row))
async def requirement_public(session,actor,row):
    current=await svc.latest(session,actor,row)
    label=(await get(session,Company,row.company_id,actor)).name if row.company_id else (await get(session,CompanyProspect,row.company_prospect_id,actor)).name if row.company_prospect_id else None
    return {**public(row),'company_name':label,'current_version':public(current)}

@router.get('/settings')
async def settings_view(actor=Depends(require('admin.write')),session=Depends(db)):
    return {'configuration':await svc.config(session,actor),'ai_configured':bool(settings().matching_ai_url or settings().discovery_ai_url),'demo_enabled':settings().placement_matching_demo and settings().environment!='production','setup':['MATCHING_AI_URL and MATCHING_AI_KEY are server-only; the existing DISCOVERY_AI_URL/KEY are a fallback. A trusted structured service must support the documented Phase 3 task schemas.','Manual entry, approved criteria and deterministic matching work without AI. No full Student 360 records are sent to AI.','Scores are a deterministic alignment index, never a hiring probability. Alias/configuration changes require administrator approval.']}

@router.put('/settings')
async def change_config(data:Config,actor=Depends(require('admin.write')),session=Depends(db)):
    await session.scalar(select(User).where(User.id==actor.id).with_for_update())
    # Only existing, college-scoped courses can participate in equivalence mappings.
    for course,others in data.approved_course_equivalents.items():
        await get(session,Course,course,actor)
        for other in others:await get(session,Course,other,actor)
    row=Configuration(institution_id=actor.institution_id,version=(await svc.config(session,actor))['configuration_version']+1,data=data.model_dump(mode='json'),approved_by=actor.id)
    session.add(row);svc.event(session,actor,'configuration.approved',detail={'version':row.version});await session.commit();return public(row)

@router.get('/catalog')
async def catalog(actor=Depends(read),session=Depends(db)):
    return {name:[{'id':r.id,'name':r.name} for r in (await session.scalars(select(model).where(scope(model,actor)))).all()] for name,model in [('companies',Company),('company_prospects',CompanyProspect),('courses',Course),('departments',Department),('users',User)]}

@router.get('/requirements')
async def requirements(q:str='',status:str='',company_id:str='',company_prospect_id:str='',page:int=1,actor=Depends(read),session=Depends(db)):
    if len(q)>200 or page<1:raise HTTPException(422,'Invalid search')
    query=select(Requirement).where(scope(Requirement,actor))
    if status:query=query.where(Requirement.status==status)
    if company_id:await get(session,Company,company_id,actor);query=query.where(Requirement.company_id==company_id)
    if company_prospect_id:await get(session,CompanyProspect,company_prospect_id,actor);query=query.where(Requirement.company_prospect_id==company_prospect_id)
    if q:query=query.where(Requirement.title.ilike('%'+q+'%'))
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    rows=(await session.scalars(query.order_by(Requirement.updated_at.desc()).offset((page-1)*20).limit(20))).all()
    return {'items':[await requirement_public(session,actor,r) for r in rows],'total':total,'page':page}

async def save_requirement(session,actor,data,row=None,demo=False):
    if data.company_id:await get(session,Company,data.company_id,actor)
    if data.company_prospect_id:await get(session,CompanyProspect,data.company_prospect_id,actor)
    if not data.company_id and not data.company_prospect_id:raise HTTPException(422,'Associate a company or saved company prospect')
    if data.job_opening_id:
        opening=await get(session,JobOpening,data.job_opening_id,actor)
        if opening.company_id!=data.company_id:raise HTTPException(422,'Job opening must belong to the selected company')
    for id in data.criteria.course_ids:await get(session,Course,id,actor)
    for id in data.criteria.department_ids:await get(session,Department,id,actor)
    owner=data.owner_id or actor.id;await staff(session,actor,owner)
    if owner!=actor.id and 'admin.write' not in await permissions(session,actor):raise HTTPException(403,'Only officers may assign another owner')
    source=await get(session,Source,data.source_id,actor) if data.source_id else None
    if source and source.actor_id!=actor.id and 'admin.write' not in await permissions(session,actor):raise HTTPException(403,'Only the source owner or an officer may use this extraction')
    if row:
        await version(session,row,data.expected_version);row.status='draft';number=(await svc.latest(session,actor,row)).number+1
        ruleset=await get(session,RuleSet,row.rule_set_id,actor)
    else:
        ruleset=RuleSet(institution_id=actor.institution_id,name=data.criteria.role_title,company_id=data.company_id,created_by=actor.id,is_template=False);session.add(ruleset);await session.flush()
        row=Requirement(institution_id=actor.institution_id,rule_set_id=ruleset.id,title=data.criteria.role_title,owner_id=owner,demo=demo);session.add(row);await session.flush();number=1
    ruleset.company_id=data.company_id;ruleset.name=data.criteria.role_title
    row.title=data.criteria.role_title;row.owner_id=owner;row.company_id=data.company_id;row.company_prospect_id=data.company_prospect_id;row.job_opening_id=data.job_opening_id
    # Reuse existing versioned eligibility entities for the base expression.
    conditions=[]
    for field,value in [('graduation_year',data.criteria.graduation_years),('course_id',data.criteria.course_ids),('department_id',data.criteria.department_ids)]:
        if value:conditions.append({'field':field,'operator':'in','value':value})
    expression={'op':'and','children':conditions or [{'field':'graduation_year','operator':'exists'}]}
    rule=await ops.save_rule(session,actor,ruleset,expression,draft=True,matching=True)
    payload=data.criteria.model_dump(mode='json');proposed=source.proposal.get('criteria',{}) if source and source.proposal else {}
    saved=Version(institution_id=actor.institution_id,requirement_id=row.id,number=number,rule_id=rule.id,data=payload,source_id=source.id if source else None,created_by=actor.id,corrections={k:{'proposed':proposed.get(k),'approved_draft':v} for k,v in payload.items() if proposed and proposed.get(k)!=v})
    session.add(saved);svc.event(session,actor,'requirement.draft_saved',row.id,{'number':number});await session.flush();return row

@router.post('/requirements',status_code=201)
async def create(data:Save,actor=Depends(require('companies.write')),session=Depends(db)):
    await svc.access(session,actor);row=await save_requirement(session,actor,data);await session.commit();return await requirement_public(session,actor,row)

@router.put('/requirements/{id}')
async def edit(id:str,data:Save,actor=Depends(require('companies.write')),session=Depends(db)):
    await svc.access(session,actor);row=await save_requirement(session,actor,data,await get(session,Requirement,id,actor,True));await session.commit();return await requirement_public(session,actor,row)

@router.get('/requirements/{id}')
async def detail(id:str,actor=Depends(read),session=Depends(db)):
    row=await get(session,Requirement,id,actor);r=await requirement_public(session,actor,row)
    r['versions']=[public(v) for v in (await session.scalars(select(Version).where(scope(Version,actor),Version.requirement_id==row.id).order_by(Version.number.desc()))).all()]
    r['sources']=[public(s) for s in (await session.scalars(select(Source).where(scope(Source,actor),Source.id.in_([v['source_id'] for v in r['versions'] if v['source_id']])))).all()]
    r['activity']=[public(e) for e in (await session.scalars(select(Activity).where(scope(Activity,actor),Activity.requirement_id==row.id).order_by(Activity.created_at.desc()).limit(100))).all()]
    version_ids=[v['id'] for v in r['versions']]
    r['runs']=[public(x) for x in (await session.scalars(select(Run).where(scope(Run,actor),Run.requirement_version_id.in_(version_ids)).order_by(Run.created_at.desc()).limit(20))).all()]
    r['shortlists']=[public(x) for x in (await session.scalars(select(Shortlist).where(scope(Shortlist,actor),Shortlist.requirement_version_id.in_(version_ids)))).all()]
    return r

class Action(Strict):
    expected_version:int=Field(ge=1)
    action:Literal['approve','close','reopen']
    reason:str=Field(min_length=3,max_length=2000)
@router.post('/requirements/{id}/action')
async def action(id:str,data:Action,actor=Depends(require('matching.approve')),session=Depends(db)):
    await svc.access(session,actor);row=await get(session,Requirement,id,actor,True);await version(session,row,data.expected_version)
    current=await svc.latest(session,actor,row)
    if data.action=='approve':
        if current.data.get('ambiguities'):raise HTTPException(409,'Clarify all ambiguous criteria before approval')
        current.approved_by=actor.id;current.approved_at=now();row.status='approved'
        (await get(session,EligibilityRule,current.rule_id,actor)).draft=False
    else:row.status='closed' if data.action=='close' else 'draft'
    svc.event(session,actor,'requirement.'+data.action,row.id,{'reason':data.reason,'version':current.number});await session.commit();return await requirement_public(session,actor,row)

@router.post('/sources',status_code=201)
async def source(data:SourceText,actor=Depends(require('companies.write')),session=Depends(db)):
    row=Source(institution_id=actor.institution_id,actor_id=actor.id,name=data.name,text=data.text,locations=[{'location':'pasted text','text':data.text}],digest=engine.digest(data.text));session.add(row);await session.commit();return public(row)
@router.post('/sources/upload',status_code=201)
async def upload(file:UploadFile=File(...),actor=Depends(require('companies.write')),session=Depends(db)):
    name,text,locations=await documents.extract(file)
    row=Source(institution_id=actor.institution_id,actor_id=actor.id,name=name,text=text,locations=locations,digest=engine.digest(text));session.add(row);await session.commit();return public(row)

@router.post('/sources/{id}/extract')
async def extract(id:str,actor=Depends(require('companies.write')),session=Depends(db)):
    row=await get(session,Source,id,actor)
    if row.proposal:return public(row)
    text=re.sub(r'\b[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}\b','[contact omitted]',row.text)
    text=re.sub(r'\b\d{10,}\b','[identifier omitted]',text)
    clean=lambda value:re.sub(r'\b\d{10,}\b','[identifier omitted]',re.sub(r'\b[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}\b','[contact omitted]',value))
    proposal=await ai.request(session,actor,'extract_hiring_requirement',{'text':text,'locations':[{'location':loc['location'],'text':clean(loc['text'])} for loc in row.locations]},Proposal)
    evidence=[]
    for e in proposal.evidence:
        if set(e)-{'field','excerpt','location'} or not isinstance(e.get('excerpt'),str) or not 1<=len(e['excerpt'])<=1000 or e['excerpt'] not in row.text:raise HTTPException(502,'AI evidence did not match the source; use manual review')
        if e.get('location') and not any(loc['location']==e['location'] and e['excerpt'] in loc['text'] for loc in row.locations):raise HTTPException(502,'AI source location did not match the quoted evidence')
        evidence.append(e)
    critical=['graduation_years','academics','active_backlog_limit','historical_backlog_limit','compensation_min','compensation_max','required_skills','openings','deadline','open_eligibility']
    proposed=proposal.model_dump(mode='json')
    for field in critical:
        value=proposed['criteria'][field]
        if value is not None and value!=[] and value!='' and (not isinstance(value,bool) or value) and not any(str(e.get('field','')).split('.')[0]==field for e in evidence):
            proposed['criteria'][field]=[] if isinstance(proposed['criteria'][field],list) else False if isinstance(proposed['criteria'][field],bool) else None
            proposed['criteria']['ambiguities'].append('Clarify '+field+': no matching source evidence was supplied')
    if re.search(r'\b(good|excellent|strong|consistent)\s+academic\s+record',row.text,re.I) and not proposed['criteria']['academics']:
        proposed['criteria']['ambiguities'].append('The stated academic record is qualitative; clarify its exact units and thresholds with the employer')
    for a in proposed['criteria']['academics']:
        excerpts=' '.join(e['excerpt'] for e in evidence if str(e.get('field','')).split('.')[0]=='academics')
        values=[__import__('decimal').Decimal(x) for x in re.findall(r'\b\d+(?:\.\d+)?\b',excerpts)]
        if __import__('decimal').Decimal(str(a['minimum'])) not in values or not re.search(r'%|percent|\b[cs]?gpa\b',excerpts,re.I):
            proposed['criteria']['academics']=[];proposed['criteria']['ambiguities'].append('Academic value/unit lacked explicit source evidence; officer clarification required');break
        if a['unit']=='cgpa' and not re.search(r'(?:/\s*|scale\s*(?:of\s*)?)'+re.escape(str(a['scale']).rstrip('0').rstrip('.') if '.' in str(a['scale']) else str(a['scale']))+r'\b',excerpts,re.I):
            proposed['criteria']['academics']=[];proposed['criteria']['ambiguities'].append('The CGPA scale was not explicit in source evidence');break
    if proposed['criteria'].get('source_url') and proposed['criteria']['source_url'] not in row.text:proposed['criteria']['source_url']=None
    row.proposal=proposed;row.extraction_version=ai.TEMPLATE;await session.commit();return public(row)

@router.post('/requirements/{id}/runs',status_code=202)
async def run(id:str,data:Cohort,actor=Depends(require('matching.run')),session=Depends(db)):
    row,created=await svc.enqueue(session,actor,await get(session,Requirement,id,actor),data)
    if created:svc.dispatch(row.job_id)
    return {**public(row),'reused':not created}

@router.get('/runs/{id}')
async def run_status(id:str,actor=Depends(read),session=Depends(db)):
    row=await get(session,Run,id,actor);job=await get(session,ExportJob,row.job_id,actor)
    return {**public(row),**await svc.stale(session,actor,row),'progress':job.progress_count,'total':job.row_count}

@router.get('/runs/{id}/results')
async def results(id:str,q:str='',outcome:str='',department_id:str='',graduation_year:int|None=None,min_alignment:float=0,page:int=1,size:int=20,actor=Depends(read),session=Depends(db)):
    run=await get(session,Run,id,actor)
    if run.status!='complete':raise HTTPException(409,'Only completed matching results can be reviewed')
    if page<1 or not 1<=size<=100 or len(q)>200 or not 0<=min_alignment<=100:raise HTTPException(422,'Invalid result filters')
    query=select(Result).where(scope(Result,actor),Result.run_id==run.id)
    if outcome:query=query.where(Result.outcome==outcome)
    if department_id:query=query.where(Result.snapshot['department_id'].as_string()==department_id)
    if graduation_year:query=query.where(Result.snapshot['graduation_year'].as_integer()==graduation_year)
    if q:query=query.where((Result.snapshot['name'].as_string().ilike('%'+q+'%')) | (Result.snapshot['roll_number'].as_string().ilike('%'+q+'%')))
    score=func.coalesce(Result.alignment['score'].as_float(),0)
    query=query.where(score>=min_alignment)
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    rows=(await session.scalars(query.order_by(score.desc(),Result.student_id).offset((page-1)*size).limit(size))).all()
    return {'items':[public(r) for r in rows],'total':total,'page':page,**await svc.stale(session,actor,run)}

@router.get('/runs/{id}/gaps')
async def gaps(id:str,actor=Depends(read),session=Depends(db)):
    run=await get(session,Run,id,actor)
    if run.status!='complete':raise HTTPException(409,'Complete the matching run first')
    records=(await session.execute(select(Result.student_id,Result.alignment,Result.explanation).where(scope(Result,actor),Result.run_id==run.id))).all();skills={};blockers=Counter()
    for row in records:
        for s in row.alignment['skills']:
            key=(s['group'],s['name']);bucket=skills.setdefault(key,{'name':s['name'],'group':s['group'],'total':0,'declared_or_better':0,'supported':0,'unknown':0,'student_ids':[]})
            bucket['total']+=1;bucket['declared_or_better']+=int(s['present']);bucket['supported']+=int(s['supported']);bucket['unknown']+=int(s['state']=='unknown')
            if s['state']!='pass' and len(bucket['student_ids'])<50:bucket['student_ids'].append(row.student_id)
        for reason in row.explanation:
            if reason['state']!='pass' and not reason['rule'].startswith('skill.') and (not reason['rule'].startswith('additional.') or reason['rule']=='additional.group'):blockers[(reason['rule'],reason['state'])]+=1
    return {'skills':list(skills.values()),'blockers':[{'rule':k,'state':s,'count':n} for (k,s),n in blockers.items()],'notice':'No evidence recorded does not mean a student lacks the skill. Declared and supported coverage are separate.',**await svc.stale(session,actor,run)}

@router.get('/runs/{id}/gap-records')
async def gap_records(id:str,name:str,group:Literal['required','preferred'],page:int=1,actor=Depends(read),session=Depends(db)):
    run=await get(session,Run,id,actor)
    if run.status!='complete' or len(name)>120 or page<1:raise HTTPException(422,'Use a completed run, skill and valid page')
    rows=(await session.execute(select(Result.student_id,Result.snapshot['name'].as_string().label('name'),Result.alignment).where(scope(Result,actor),Result.run_id==run.id))).all()
    found=[{'student_id':r.student_id,'name':r.name} for r in rows if any(s['name']==name and s['group']==group and s['state']!='pass' for s in r.alignment['skills'])]
    return {'items':found[(page-1)*50:page*50],'total':len(found),'page':page}

class ShortlistSave(Strict):
    name:str=Field(min_length=2,max_length=160)
    student_ids:list[str]=Field(min_length=1,max_length=500)
@router.post('/runs/{id}/shortlists',status_code=201)
async def create_shortlist(id:str,data:ShortlistSave,actor=Depends(require('companies.write')),session=Depends(db)):
    await svc.access(session,actor);run=await get(session,Run,id,actor)
    if run.status!='complete' or (await svc.stale(session,actor,run))['stale']:raise HTTPException(409,'Recompute stale/incomplete results before preparing a shortlist')
    version=await get(session,Version,run.requirement_version_id,actor)
    rows=(await session.scalars(select(Result).where(scope(Result,actor),Result.run_id==run.id,Result.student_id.in_(data.student_ids)))).all()
    if len(rows)!=len(set(data.student_ids)):raise HTTPException(404,'One or more results are unavailable')
    if any(r.outcome!='eligible' for r in rows):raise HTTPException(409,'Create the shortlist from eligible results first; add review/exception cases with a recorded reason')
    shortlist=Shortlist(institution_id=actor.institution_id,name=data.name,job_role_id=None,rule_version_id=version.rule_id,requirement_version_id=version.id,match_run_id=run.id,created_by=actor.id,record_version=1,finalized=False);session.add(shortlist);await session.flush()
    for r in rows:session.add(ShortlistMember(institution_id=actor.institution_id,shortlist_id=shortlist.id,student_id=r.student_id,evaluation_id=r.evaluation_id,removed=False,review_data={}))
    session.add(ShortlistEvent(institution_id=actor.institution_id,shortlist_id=shortlist.id,actor_id=actor.id,action='matching.created',detail={'run_id':run.id,'count':len(rows)}));await session.commit();return public(shortlist)

@router.get('/shortlists/{id}')
async def shortlist(id:str,actor=Depends(read),session=Depends(db)):
    row=await get(session,Shortlist,id,actor)
    if not row.match_run_id:raise HTTPException(404,'Use the existing recruitment shortlist workspace')
    run=await get(session,Run,row.match_run_id,actor)
    members=(await session.execute(select(ShortlistMember,Result).join(Result,(Result.student_id==ShortlistMember.student_id)&(Result.run_id==run.id)).where(scope(ShortlistMember,actor),scope(Result,actor),ShortlistMember.shortlist_id==row.id))).all()
    events=(await session.scalars(select(ShortlistEvent).where(scope(ShortlistEvent,actor),ShortlistEvent.shortlist_id==row.id).order_by(ShortlistEvent.created_at.desc()).limit(100))).all()
    return {**public(row),'members':[{'member':public(m),'result':public(r)} for m,r in members],'history':[public(e) for e in events],**await svc.stale(session,actor,run)}

@router.post('/shortlists/{id}/members')
async def members(id:str,data:Select,actor=Depends(require('companies.write')),session=Depends(db)):
    await svc.access(session,actor);row=await get(session,Shortlist,id,actor,True)
    if not row.match_run_id:raise HTTPException(404,'Use the recruitment shortlist workspace')
    run=await get(session,Run,row.match_run_id,actor)
    if (await svc.stale(session,actor,run))['stale']:raise HTTPException(409,'Shortlist inputs are stale; recompute and create a current shortlist before selection')
    if data.reviewer_id:await staff(session,actor,data.reviewer_id)
    results=(await session.scalars(select(Result).where(scope(Result,actor),Result.run_id==run.id,Result.student_id.in_(data.student_ids)))).all()
    if len(results)!=len(set(data.student_ids)):raise HTTPException(404,'One or more students are outside this matching run')
    exceptional=any(r.outcome!='eligible' for r in results)
    if (data.action in {'include','select','reject'} and exceptional or data.action in {'select','reject'}) and 'matching.approve' not in await permissions(session,actor):raise HTTPException(403,'An officer must record exception inclusion or a manual selection decision')
    await ops.version(session,row,data.expected_version)
    for r in results:
        member=await session.scalar(select(ShortlistMember).where(scope(ShortlistMember,actor),ShortlistMember.shortlist_id==row.id,ShortlistMember.student_id==r.student_id))
        if not member:member=ShortlistMember(institution_id=actor.institution_id,shortlist_id=row.id,student_id=r.student_id,evaluation_id=r.evaluation_id,removed=False);session.add(member)
        member.removed=data.action=='remove';member.removal_reason=data.reason if member.removed else None
        if r.outcome!='eligible' and data.action in {'include','select'}:member.override_reason=data.reason;member.override_by=actor.id
        member.review_data={'action':data.action,'reason':data.reason,'notes':data.notes,'reviewer_id':data.reviewer_id,'actor':actor.id,'at':now().isoformat()}
    session.add(ShortlistEvent(institution_id=actor.institution_id,shortlist_id=row.id,actor_id=actor.id,action='matching.'+data.action,detail={'student_ids':data.student_ids,'reason':data.reason,'notes':data.notes,'reviewer_id':data.reviewer_id}));await session.commit();return public(row)

EXPORT_FIELDS={'degree_cgpa','degree_percentage','skills','student_id','name','course_id','department','graduation_year','outcome','alignment','rule','required','student_value','state','skill','group','coverage','supported','unknown','requirement_version','matching_date','manual_selection','override_reason'}
class Export(Strict):
    kind:Literal['eligible','shortlist','rules','gaps']
    columns:list[str]=Field(min_length=1,max_length=22)
    format:Literal['csv','xlsx']='xlsx'
    shortlist_id:str|None=None
    confirmed:Literal[True]
@router.post('/runs/{id}/exports',status_code=202)
async def export(id:str,data:Export,request:Request,actor=Depends(require('matching.export')),session=Depends(db)):
    await svc.access(session,actor)
    if 'reports.read' not in await permissions(session,actor):raise HTTPException(403,'Existing export permission is also required')
    if set(data.columns)-EXPORT_FIELDS or not {'requirement_version','matching_date','outcome','manual_selection'}<=set(data.columns):raise HTTPException(422,'Choose permitted fields and retain requirement version, matching date, outcome and manual selection metadata')
    run=await get(session,Run,id,actor)
    if run.status!='complete' or (await svc.stale(session,actor,run))['stale']:raise HTTPException(409,'Recompute stale/incomplete matching before export')
    from ..operations.export_authorization import authorize
    await authorize(session,actor,data.columns,'placement-matching',actor.institution_id)
    version=await get(session,Version,run.requirement_version_id,actor)
    records=(await session.scalars(select(Result).where(scope(Result,actor),Result.run_id==run.id))).all();selected={}
    if data.kind=='shortlist':
        shortlist=await get(session,Shortlist,data.shortlist_id,actor)
        if shortlist.match_run_id!=run.id:raise HTTPException(422,'Choose a shortlist from this matching run')
        selected={r.student_id:r for r in (await session.scalars(select(ShortlistMember).where(scope(ShortlistMember,actor),ShortlistMember.shortlist_id==shortlist.id,ShortlistMember.removed==False))).all()}
    rows=[]
    for r in records:
        if data.kind=='eligible' and r.outcome!='eligible' or data.kind=='shortlist' and r.student_id not in selected:continue
        member=selected.get(r.student_id)
        common={**r.snapshot,'student_id':r.student_id,'outcome':r.outcome,'alignment':r.alignment.get('score'),'requirement_version':version.number,'matching_date':run.updated_at.isoformat(),'manual_selection':(member.review_data or {}).get('action','calculated only') if member else 'calculated only','override_reason':member.override_reason if member else None}
        if data.kind=='rules':
            rows.extend({**common,'rule':e['rule'],'required':json.dumps(e['required'],default=str),'student_value':json.dumps(e['student'],default=str),'state':e['state']} for e in r.explanation)
        elif data.kind!='gaps':rows.append(common)
    if data.kind=='gaps':
        report=await gaps(id,actor,session)
        rows=[{'skill':s['name'],'group':s['group'],'coverage':s['declared_or_better'],'supported':s['supported'],'unknown':s['unknown'],'requirement_version':version.number,'matching_date':run.updated_at.isoformat(),'outcome':'aggregate skill evidence','manual_selection':'not applicable'} for s in report['skills']]
    if len(rows)>50000:raise HTTPException(422,'Export up to 50,000 rows; narrow the cohort')
    job=ExportJob(institution_id=actor.institution_id,actor_id=actor.id,filename='placement-'+data.kind+'.'+data.format,status='queued',row_count=len(rows),progress_count=0,expires_at=now()+timedelta(hours=24),request_data={'grid_module':'placement-matching','fields':data.columns,'format':data.format,'rows':ops.jsonable([{k:r.get(k) for k in data.columns} for r in rows]),'source_match_run':run.id})
    session.add(job);await session.flush();svc.event(session,actor,'matching.export',version.requirement_id,{'fields':data.columns,'kind':data.kind,'count':len(rows)});ops.audit(session,request,actor,'matching.export',job,{'fields':data.columns,'count':len(rows)});await session.commit();svc.dispatch(job.id)
    return {'job_id':job.id,'fields':data.columns,'count':len(rows),'download':'/api/v1/operations/exports/'+job.id}

@router.get('/dashboard')
async def dashboard(actor=Depends(read),session=Depends(db)):
    requirements=(await session.scalars(select(Requirement).where(scope(Requirement,actor)))).all()
    runs=(await session.scalars(select(Run).where(scope(Run,actor)).order_by(Run.created_at.desc()).limit(10))).all()
    return {'counts':dict(Counter(r.status for r in requirements)),'active':[await requirement_public(session,actor,r) for r in requirements if r.status=='approved'][:10],'awaiting_review':[await requirement_public(session,actor,r) for r in requirements if r.status=='draft'][:10],'recent_runs':[public(r) for r in runs],'missing_data_alerts':[{'run_id':r.id,'needs_review':r.counts.get('needs_review',0),'stale':(await svc.stale(session,actor,r))['stale']} for r in runs if r.status=='complete'],'strong_alignment':[{'requirement_version_id':version,'matched_students':count} for version,count in (await session.execute(select(Run.requirement_version_id,func.count(Result.id)).join(Result,Result.run_id==Run.id).where(scope(Run,actor),scope(Result,actor),Run.status=='complete',Result.alignment['score'].as_float()>=70).group_by(Run.requirement_version_id))).all()],'notice':'Counts reflect stored requirement/run data. Alignment is not a placement probability; older runs are historical snapshots.'}

@router.post('/fit',status_code=202)
async def fit(data:Cohort,actor=Depends(require('matching.run')),session=Depends(db)):
    await svc.access(session,actor)
    await svc.cohort_check(session,actor,data);revision=await engine.revision(session,actor.institution_id);configuration=await svc.config(session,actor)
    source_revision=await svc.fit_revision(session,actor)
    fingerprint=engine.digest([revision,source_revision,configuration,data.model_dump(mode='json')])
    if session.bind.dialect.name=='postgresql':await session.execute(text('SELECT pg_advisory_xact_lock(:key)'),{'key':int(fingerprint[:15],16)})
    existing=await session.scalar(select(ExportJob).where(scope(ExportJob,actor),ExportJob.request_data['fit_fingerprint'].as_string()==fingerprint,ExportJob.expires_at>now()).order_by(ExportJob.created_at.desc()).limit(1))
    if existing and existing.status!='failed':return {'job_id':existing.id,'status':existing.status,'reused':True}
    job=ExportJob(institution_id=actor.institution_id,actor_id=actor.id,filename='company-fit-research',status='queued',request_data={'company_fit_query':data.model_dump(mode='json'),'fit_fingerprint':fingerprint,'revision':revision,'source_revision':source_revision,'configuration':configuration},expires_at=now()+timedelta(hours=24),row_count=0,progress_count=0)
    session.add(job);await session.flush();await session.commit();svc.dispatch(job.id);return {'job_id':job.id,'status':job.status,'reused':False}
@router.get('/fit/{id}')
async def fit_status(id:str,actor=Depends(read),session=Depends(db)):
    job=await get(session,ExportJob,id,actor)
    if 'company_fit_query' not in job.request_data:raise HTTPException(404,'Fit query unavailable')
    return {'job_id':job.id,'status':job.status,'error':job.error,'result':job.request_data.get('fit_result'),'stale':job.request_data['revision']!=await engine.revision(session,actor.institution_id) or job.request_data.get('source_revision')!=await svc.fit_revision(session,actor) or job.request_data['configuration']!=await svc.config(session,actor),'progress':job.progress_count}

class BriefRequest(Strict):
    company_id:str|None=None
    company_prospect_id:str|None=None
    use_ai:bool=False
    refresh:bool=False
class BriefSuggestions(Strict):
    suggestions:list[str]=Field(default_factory=list,max_length=15)
    questions:list[str]=Field(default_factory=list,max_length=15)
    evidence_ids:list[str]=Field(default_factory=list,max_length=30)

@router.post('/briefs')
async def brief(data:BriefRequest,actor=Depends(read),session=Depends(db)):
    if bool(data.company_id)==bool(data.company_prospect_id):raise HTTPException(422,'Choose one company or company prospect')
    if data.company_id:
        row=await get(session,Company,data.company_id,actor)
        linked_prospects=(await session.scalars(select(CompanyProspect.id).where(scope(CompanyProspect,actor),CompanyProspect.company_id==row.id))).all()
        if not settings().crunchbase_retention_allowed and linked_prospects and await session.scalar(select(CompanySource.id).where(scope(CompanySource,actor),CompanySource.prospect_id.in_(linked_prospects),CompanySource.provider=='crunchbase')):raise HTTPException(403,'Confirm licensed source retention rights before caching this company brief')
        facts={k:getattr(row,k,None) for k in ['name','industry','description','website','sector','hiring_preferences']};facts.pop('hiring_preferences',None)
        identity='company:'+row.id;source_date=row.updated_at.isoformat()
    else:
        row=await get(session,CompanyProspect,data.company_prospect_id,actor);p={**row.profile,**row.overrides}
        if not settings().crunchbase_retention_allowed and await session.scalar(select(CompanySource.id).where(scope(CompanySource,actor),CompanySource.prospect_id==row.id,CompanySource.provider=='crunchbase')):raise HTTPException(403,'Confirm provider retention rights before caching company briefs')
        facts={k:p.get(k) for k in ['name','industry','description','website','source_url']};identity='prospect:'+row.id;source_date=row.updated_at.isoformat()
    facts['sources']=[{'id':'company-record','url':facts.get('source_url') or facts.get('website'),'date':source_date,'attribution':'Stored source facts; officer corrections may apply'}]
    facts['unknowns']=['Current hiring demand, hiring plans, salaries and technology stacks are unknown unless explicitly documented in approved requirements.']
    fingerprint=engine.digest([facts,data.use_ai,ai.TEMPLATE]);cached=await session.scalar(select(Brief).where(scope(Brief,actor),Brief.identity==identity,Brief.fingerprint==fingerprint))
    if cached and not data.refresh:return public(cached)
    if cached and cached.suggestions.get('state')!='failed' and cached.updated_at.replace(tzinfo=timezone.utc)>now()-timedelta(hours=24):raise HTTPException(429,'Brief refresh is limited to once per day for unchanged facts',headers={'Retry-After':'86400'})
    if not cached:cached=Brief(institution_id=actor.institution_id,identity=identity,fingerprint=fingerprint,facts=facts,suggestions={'state':'generating'},actor_id=actor.id);session.add(cached)
    else:cached.suggestions={'state':'generating'}
    await session.commit()
    try:
        if data.use_ai:
            proposal=await ai.request(session,actor,'company_research_brief',facts,BriefSuggestions)
            if set(proposal.evidence_ids)-{'company-record'}:raise HTTPException(502,'Brief cited unavailable evidence')
            cached.suggestions={**proposal.model_dump(),'method':'AI suggestions · review required','state':'complete'}
        else:cached.suggestions={'state':'complete','method':'Source facts only · no AI call','questions':['Confirm current recruitment roles, required skills, academic units and grading conversions directly with the company.'],'suggestions':[]}
        await session.commit()
    except HTTPException:
        cached.suggestions={'state':'failed','method':'AI request failed; source facts retained. No automatic retry.'};await session.commit();raise
    return public(cached)

class Semantic(Strict):
    requirement_id:str
class SemanticPair(Strict):
    candidate:str=Field(max_length=120)
    canonical:str=Field(max_length=120)
    confidence:float=Field(ge=0,le=1)
    reason:str=Field(max_length=1000)
class SemanticProposal(Strict):
    suggestions:list[SemanticPair]=Field(max_length=50)
@router.post('/semantic-suggestions')
async def semantic(data:Semantic,actor=Depends(read),session=Depends(db)):
    requirement=await get(session,Requirement,data.requirement_id,actor);version=await svc.latest(session,actor,requirement)
    from ..models import SECTION_MODELS
    names=sorted(set((await session.scalars(select(SECTION_MODELS['skills'].name).where(scope(SECTION_MODELS['skills'],actor),SECTION_MODELS['skills'].archived_at.is_(None)).distinct().limit(200))).all()))
    role=[s['name'] for s in version.data['required_skills']+version.data['preferred_skills']]
    proposal=await ai.request(session,actor,'suggest_skill_aliases',{'role_skill_names':role,'declared_skill_names':names},SemanticProposal)
    if any(s.candidate not in names or s.canonical not in role or {s.candidate.casefold(),s.canonical.casefold()}=={'java','javascript'} for s in proposal.suggestions):raise HTTPException(502,'Semantic proposal referenced unsupported skills')
    return {**proposal.model_dump(),'applied':False,'notice':'Suggestions only. An administrator must review and approve explicit aliases in Matching Settings; confidence never changes eligibility or the scoring formula.'}

class Learning(Strict):
    suggestions:list[str]=Field(max_length=15)
    assessment_ideas:list[str]=Field(max_length=15)
@router.post('/runs/{id}/learning-suggestions')
async def learning(id:str,actor=Depends(read),session=Depends(db)):
    report=await gaps(id,actor,session)
    payload={'skills':[{k:v for k,v in s.items() if k!='student_ids'} for s in report['skills']]}
    proposal=await ai.request(session,actor,'suggest_learning_topics',payload,Learning)
    return {**proposal.model_dump(),'notice':'AI suggestions only; no course availability, enrollment or competence is asserted.'}

@router.post('/demo')
async def demo(request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    from .demo import seed
    return await seed(session,actor,request)
