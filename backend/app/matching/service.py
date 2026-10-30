import asyncio,uuid
from datetime import timedelta
from collections import Counter
from contextlib import asynccontextmanager
from fastapi import HTTPException
from sqlalchemy import select,insert,delete,text,func
from sqlalchemy.ext.asyncio import async_sessionmaker
from ..models import User,Company,Student,Department,Course,now
from ..core import settings,worker_engine
from ..security import permissions
from ..student360 import service as students
from ..operations import service as ops
from ..operations.models import ExportJob,RuleSet,EligibilityRule,Evaluation,Shortlist
from ..discovery.router import get,scope
from .models import Requirement,Version,Configuration,Run,Result,Activity
from .schemas import Criteria,Cohort,Config
from . import engine

DEFAULT=Config().model_dump(mode='json')
async def access(session,actor,student_data=True):
    allowed=await permissions(session,actor)
    if 'companies.read' not in allowed or student_data and 'students.read' not in allowed:raise HTTPException(403,'Authorized placement staff access required')
    if student_data and not await students.is_officer(session,actor):
        sections={'master','qualifications','degrees','semesters','backlogs','skills','projects','certifications','internships','placement-preferences'}
        sensitive_master={'full_name','first_name','middle_name','last_name','roll_number','student_code','course_id','department_id','expected_graduation_year'}
        if any(p.privacy=='confidential' and p.section in sections and (p.section!='master' or p.field in sensitive_master) for p in await students.policies(session,actor)):raise HTTPException(403,'Matching requires authorized access to its academic/professional input fields; confidential field policy prevents this view')

async def config(session,actor):
    row=await session.scalar(select(Configuration).where(scope(Configuration,actor)).order_by(Configuration.version.desc()).limit(1))
    return {**(row.data if row else DEFAULT),'configuration_version':row.version if row else 0,'formula_version':engine.SCORE_VERSION,'rules_version':engine.RULES_VERSION}

async def latest(session,actor,requirement,approved=False):
    query=select(Version).where(scope(Version,actor),Version.requirement_id==requirement.id)
    if approved:query=query.where(Version.approved_at.is_not(None))
    row=await session.scalar(query.order_by(Version.number.desc()).limit(1))
    if not row:raise HTTPException(409,'This requirement has no '+('approved ' if approved else '')+'version')
    return row

def event(session,actor,kind,requirement=None,detail=None):session.add(Activity(institution_id=actor.institution_id,actor_id=actor.id,requirement_id=requirement,kind=kind,detail=detail or {}))

async def cohort_check(session,actor,cohort):
    if cohort.course_id:await get(session,Course,cohort.course_id,actor)
    if cohort.department_id:await get(session,Department,cohort.department_id,actor)
    if cohort.student_ids is not None:
        ids=set(cohort.student_ids)
        found=set((await session.scalars(select(Student.id).where(scope(Student,actor),Student.id.in_(ids),Student.status=='active',Student.archived_at.is_(None)))).all())
        if found!=ids:raise HTTPException(404,'One or more cohort students are unavailable')

async def stale(session,actor,run):
    version=await get(session,Version,run.requirement_version_id,actor);req=await get(session,Requirement,version.requirement_id,actor)
    current=await latest(session,actor,req)
    reasons=[]
    if run.input_revision!=await engine.revision(session,actor.institution_id):reasons.append('Student academic/professional records changed')
    if current.id!=version.id:reasons.append('Requirement version changed')
    if (await config(session,actor))!=run.configuration:reasons.append('Scoring/taxonomy configuration changed')
    if req.status!='approved':reasons.append('Requirement is not currently approved')
    return {'stale':bool(reasons),'stale_reasons':reasons,'current_requirement_version':current.number,'run_requirement_version':version.number}

async def enqueue(session,actor,requirement,cohort):
    await access(session,actor);await cohort_check(session,actor,cohort)
    if requirement.status!='approved':raise HTTPException(409,'Approve the current requirement before matching')
    version=await latest(session,actor,requirement,True);current=await latest(session,actor,requirement)
    if current.id!=version.id:raise HTTPException(409,'Approve the edited version before matching')
    revision=await engine.revision(session,actor.institution_id);configuration=await config(session,actor)
    fingerprint=engine.digest([version.id,revision,configuration,cohort.model_dump(mode='json')])
    if session.bind.dialect.name=='postgresql':await session.execute(text('SELECT pg_advisory_xact_lock(:key)'),{'key':int(fingerprint[:15],16)})
    previous=await session.scalar(select(Run).where(scope(Run,actor),Run.fingerprint==fingerprint))
    if previous:
        if previous.status=='failed':
            previous.status='queued';previous.error=None;previous.actor_id=actor.id
            job=await get(session,ExportJob,previous.job_id,actor,True);job.status='queued';job.error=None;job.actor_id=actor.id;job.progress_count=0;job.expires_at=now()+timedelta(days=7);job.request_data={'matching_run_id':previous.id}
            svc_detail={'run_id':previous.id,'reason':'Explicit recomputation requested after a failed attempt'}
            event(session,actor,'matching.retry_requested',requirement.id,svc_detail);await session.commit();return previous,True
        return previous,False
    run=Run(institution_id=actor.institution_id,requirement_version_id=version.id,actor_id=actor.id,fingerprint=fingerprint,input_revision=revision,cohort=cohort.model_dump(mode='json'),configuration=configuration)
    session.add(run);await session.flush()
    job=ExportJob(institution_id=actor.institution_id,actor_id=actor.id,filename='placement-match-'+run.id,status='queued',request_data={'matching_run_id':run.id},expires_at=now()+timedelta(days=7),row_count=0,progress_count=0)
    session.add(job);await session.flush();run.job_id=job.id;event(session,actor,'matching.queued',requirement.id,{'run_id':run.id});await session.commit()
    return run,True

_tasks=set()
def dispatch(job_id,bind=None):
    from ..operations.exports import run_export
    task=asyncio.create_task(run_export(job_id,bind or worker_engine));_tasks.add(task);task.add_done_callback(_tasks.discard)

async def worker(job_id,bind):
    # Reuse ExportJob dispatch/recovery. A dedicated advisory transaction prevents
    # duplicate processing across workers without holding business-row locks.
    async with bind.connect() as lane:
        async with lane.begin():
            if bind.dialect.name=='postgresql' and not await lane.scalar(text('SELECT pg_try_advisory_xact_lock(:key)'),{'key':int(engine.digest('match-job:'+job_id)[:15],16)}):return
            await _work(job_id,bind)

async def _work(job_id,bind):
    sessions=async_sessionmaker(bind,expire_on_commit=False)
    async with sessions() as session:
        job=await session.get(ExportJob,job_id)
        if not job or job.status not in {'queued','processing'}:return
        if 'company_fit_query' in job.request_data:return await _fit_work(session,job)
        run=await session.get(Run,job.request_data.get('matching_run_id'))
        run_id=run.id if run else None
        try:
            actor=await session.get(User,job.actor_id)
            if not actor or not actor.active or actor.institution_id!=job.institution_id or not run or run.institution_id!=actor.institution_id or 'matching.run' not in await permissions(session,actor):raise ValueError()
            await access(session,actor)
            version=await get(session,Version,run.requirement_version_id,actor);requirement=await get(session,Requirement,version.requirement_id,actor)
            if not version.approved_at or requirement.status!='approved':raise ValueError()
            state=await stale(session,actor,run)
            if state['stale']:raise HTTPException(409,'Matching inputs changed before the job started: '+', '.join(state['stale_reasons'])+'; create a new run')
            job.status='processing';run.status='running';await session.commit()
            facts,revision=await engine.inputs(session,actor.institution_id,run.cohort,run.configuration)
            if revision!=run.input_revision:raise HTTPException(409,'Student information changed; create a new matching run')
            await session.execute(delete(Result).where(Result.run_id==run.id,Result.institution_id==actor.institution_id))
            counts=Counter();entries=list(facts.items())
            def compute(chunk):return [(id,facts,engine.match(version.data,facts,run.configuration)) for id,facts in chunk]
            for offset in range(0,len(entries),250):
                calculated=await asyncio.to_thread(compute,entries[offset:offset+250]);evaluations=[];matches=[]
                for student_id,snapshot,result in calculated:
                    stamp=now();evaluation_id=str(uuid.uuid4());counts[result['outcome']]+=1
                    evaluations.append({'id':evaluation_id,'institution_id':actor.institution_id,'student_id':student_id,'rule_id':version.rule_id,'outcome':'pending' if result['outcome']=='needs_review' else result['outcome'],'reasons':result['explanation'],'facts':snapshot,'student_record_version':snapshot.get('student_record_version') or 1,'evaluated_at':stamp,'record_version':1,'created_at':stamp,'updated_at':stamp})
                    matches.append({'id':str(uuid.uuid4()),'institution_id':actor.institution_id,'run_id':run.id,'student_id':student_id,'evaluation_id':evaluation_id,'outcome':result['outcome'],'snapshot':snapshot,'input_hash':engine.digest(snapshot),'explanation':result['explanation'],'alignment':result['alignment'],'created_at':stamp,'updated_at':stamp})
                if evaluations:await session.execute(insert(Evaluation),evaluations);await session.execute(insert(Result),matches)
                job.progress_count=min(offset+250,len(entries));await session.commit();await asyncio.sleep(0)
            if revision!=await engine.revision(session,actor.institution_id):raise HTTPException(409,'Matching inputs changed during the run; stored partial results are not current')
            session.info.clear();await session.refresh(actor)
            if not actor.active or 'matching.run' not in await permissions(session,actor):raise HTTPException(403,'Matching permission was revoked during execution')
            await access(session,actor)
            await get(session,Requirement,requirement.id,actor,True)
            if (await stale(session,actor,run))['stale']:raise HTTPException(409,'Requirement, scoring configuration or student inputs changed; recompute explicitly')
            run.status='complete';run.counts={k:counts[k] for k in ['eligible','needs_review','ineligible']};job.status='ready';job.row_count=len(entries)
            event(session,actor,'matching.completed',requirement.id,{'run_id':run.id,'counts':run.counts});await session.commit()
        except Exception as error:
            await session.rollback();job=await session.get(ExportJob,job_id)
            if run_id:run=await session.get(Run,run_id)
            message=error.detail if isinstance(error,HTTPException) and isinstance(error.detail,str) else 'Matching failed; check permissions and input data, then explicitly recompute'
            job.status='failed';job.error=message
            if run:run.status='failed';run.error=message
            await session.commit()

async def fit_revision(session,actor):
    from ..discovery.models import Prospect
    from ..operations.models import JobOpening
    records=[]
    for model in (Company,Prospect,Requirement,Version,JobOpening,Run):
        records.append(list((await session.execute(select(func.count(),func.max(model.updated_at)).where(scope(model,actor)))).one()))
    return engine.digest(records)

async def _fit_work(session,job):
    from ..discovery.models import Prospect as CompanyProspect
    from ..operations.models import JobOpening
    job_id=job.id;actor=await session.get(User,job.actor_id)
    try:
        if not actor or not actor.active or actor.institution_id!=job.institution_id:raise ValueError()
        await access(session,actor)
        if 'matching.run' not in await permissions(session,actor):raise ValueError()
        job.status='processing';await session.commit()
        data=job.request_data;facts,rev=await engine.inputs(session,actor.institution_id,data['company_fit_query'],data['configuration'])
        if rev!=data['revision'] or data.get('source_revision')!=await fit_revision(session,actor):raise ValueError()
        companies=(await session.scalars(select(Company).where(scope(Company,actor),Company.archived_at.is_(None),Company.status!='archived'))).all()
        prospects=(await session.scalars(select(CompanyProspect).where(scope(CompanyProspect,actor),CompanyProspect.company_id.is_(None),CompanyProspect.status!='archived'))).all()
        requirements=(await session.scalars(select(Requirement).where(scope(Requirement,actor)))).all()
        openings=(await session.scalars(select(JobOpening).where(scope(JobOpening,actor)))).all()
        output=[];skill_owners={}
        for student_id,record in facts.items():
            for evidence in record['skill_evidence']:skill_owners.setdefault(evidence['canonical'],set()).add(student_id)
        for company in [*companies,*prospects]:
            prospect=isinstance(company,CompanyProspect)
            associated=[r for r in requirements if (r.company_prospect_id if prospect else r.company_id)==company.id]
            approved=[r for r in associated if r.status=='approved'];skill_names=set();roles=[];sources=[];known=set();has_current_result=False;evaluated_requirements=0
            for req in associated:
                v=await latest(session,actor,req);roles.append({'title':req.title,'status':req.status,'requirement_id':req.id})
                skill_names.update(s['name'] for s in v.data['required_skills']+v.data['preferred_skills'])
                sources.append({'source':'Hiring requirement '+req.id,'date':v.created_at.isoformat(),'url':v.data.get('source_url')})
                if req.status=='approved':
                    run=await session.scalar(select(Run).where(scope(Run,actor),Run.requirement_version_id==v.id,Run.status=='complete').order_by(Run.created_at.desc()).limit(1))
                    if run and run.input_revision==rev and run.cohort==data['company_fit_query'] and run.configuration==data['configuration']:
                        has_current_result=True;evaluated_requirements+=1
                        known.update((await session.scalars(select(Result.student_id).where(scope(Result,actor),Result.run_id==run.id,Result.outcome=='eligible'))).all())
            if not prospect:
                for opening in openings:
                    if opening.company_id!=company.id:continue
                    roles.append({'title':opening.job_title,'status':opening.status,'source':'Stored job opening'})
                    skill_names.update((opening.requirements or {}).get('required_skills',[]));sources.append({'source':'Job opening '+opening.id,'date':opening.updated_at.isoformat()})
            wanted={engine.canonical(s,data['configuration']) for s in skill_names}
            relevant=set().union(*(skill_owners.get(skill,set()) for skill in wanted)) if wanted else set()
            profile={**company.profile,**company.overrides} if prospect else {'industry':company.industry,'description':company.description,'website':company.website}
            output.append({'id':company.id,'company_prospect':prospect,'name':company.name,'fit_type':'requirement_based' if approved else 'exploratory','sector':profile.get('industry'),'roles':roles,'relevant_skills':sorted(skill_names),'students_with_relevant_skills':len(relevant) if wanted else None,'eligible_count':len(known) if has_current_result else None,'cohort_size':len(facts),'approved_requirement_count':len(approved),'evaluated_requirement_count':evaluated_requirements,'missing_evidence':[f'{len(approved)-evaluated_requirements} approved requirements lack current matching results for this cohort; eligibility remains unknown for those roles.'] if evaluated_requirements<len(approved) else [] if approved else ['Approved hiring criteria/activity are unknown.'],'explanation':f'{len(relevant)} students share source-backed role skills; eligibility is '+('available only from approved matching results' if has_current_result else 'unknown') if wanted else 'Only stored sector/company evidence is available; no technology stack or student skill count is inferred.','sources':sources or [{'source':'Stored company profile','date':company.updated_at.isoformat(),'url':profile.get('website')}]})
            job.progress_count+=1
            if job.progress_count%20==0:await session.commit();await asyncio.sleep(0)
        session.info.clear();await session.refresh(actor)
        if not actor.active or 'matching.run' not in await permissions(session,actor):raise ValueError()
        await access(session,actor)
        if rev!=await engine.revision(session,actor.institution_id) or data.get('source_revision')!=await fit_revision(session,actor) or data['configuration']!=await config(session,actor):raise ValueError()
        output.sort(key=lambda item:(item['fit_type']!='requirement_based',-(item['students_with_relevant_skills'] or 0),item['name'].casefold()))
        job.request_data={**job.request_data,'fit_result':{'items':output,'cohort_size':len(facts),'generated_at':now().isoformat(),'notice':'Exploratory skill overlap does not establish hiring, eligibility or a recruitment relationship.'}};job.status='ready';job.row_count=len(output);await session.commit()
    except Exception:
        await session.rollback();job=await session.get(ExportJob,job_id);job.status='failed';job.error='Company fit inputs changed or access was revoked; explicitly request a fresh fit query';await session.commit()
