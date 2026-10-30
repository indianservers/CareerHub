"""Minimal academic/professional snapshots; explicit three-valued rules and scores."""
import hashlib,json,re
from collections import defaultdict
from decimal import Decimal
from datetime import datetime,timezone
from sqlalchemy import select,func,literal,union_all
from ..models import Student,SECTION_MODELS
from ..student360.models import Degree,Semester,Subject,Attempt,GradingScheme,EXTRA_MODELS
from ..student360.placement_models import Assessment
from ..operations.eligibility import bulk_facts,evaluate
from .schemas import Criteria,Cohort,Config

RULES_VERSION='placement-rules-1'
SCORE_VERSION='skill-alignment-1'
SAFE_FACTS={'student_id','name','student_code','roll_number','department','department_id','course_id','graduation_year','degree_cgpa','degree_percentage','class10_percentage','class12_percentage','diploma_percentage','active_backlogs','historical_backlogs','backlog_attempts','internship_months','certifications','specialization_id','student_record_version'}
SOURCES=[Student,SECTION_MODELS['qualifications'],SECTION_MODELS['skills'],SECTION_MODELS['certifications'],SECTION_MODELS['projects'],SECTION_MODELS['internships'],Degree,Semester,Subject,Attempt,Assessment,GradingScheme,EXTRA_MODELS['placement-preferences']]

def digest(v):
    def stable(value):
        if isinstance(value,datetime):return value.replace(tzinfo=timezone.utc).isoformat() if value.tzinfo is None else value.astimezone(timezone.utc).isoformat()
        return str(value)
    return hashlib.sha256(json.dumps(v,sort_keys=True,default=stable).encode()).hexdigest()
def canonical(value,config):
    key=str(value).strip().casefold()
    return {k.strip().casefold():v.strip().casefold() for k,v in config.get('aliases',{}).items()}.get(key,key)

async def revision(session,tenant):
    # Reuse the established aggregate revision strategy, including all matching sources.
    parts=[]
    for m in SOURCES:
        ver=m.record_version if hasattr(m,'record_version') else literal(1)
        parts.append(select(literal(m.__tablename__),func.count(),func.coalesce(func.sum(ver),0),func.max(m.updated_at)).where(m.institution_id==tenant))
    return digest(sorted([list(row) for row in (await session.execute(union_all(*parts))).all()],key=lambda row:row[0]))

async def inputs(session,tenant,cohort:dict,config:dict):
    from ..core import settings
    before=await revision(session,tenant)
    c=Cohort.model_validate(cohort);q=select(Student.id).where(Student.institution_id==tenant,Student.status=='active',Student.archived_at.is_(None))
    if c.student_ids is not None:q=q.where(Student.id.in_(c.student_ids))
    if c.course_id:q=q.where(Student.course_id==c.course_id)
    if c.department_id:q=q.where(Student.department_id==c.department_id)
    ids=list((await session.scalars(q)).all())
    if len(ids)>settings().matching_max_students:
        from fastapi import HTTPException
        raise HTTPException(422,'Narrow this cohort to the configured matching limit')
    # Existing fact service is authoritative for verified academics/backlog history.
    # Slice its input query to bounded cohorts to avoid backend parameter limits.
    facts={}
    for start in range(0,len(ids),1000):facts.update(await bulk_facts(session,tenant,ids[start:start+1000]))
    result={id:{k:r.get(k) for k in SAFE_FACTS} for id,r in facts.items() if c.graduation_year is None or r.get('graduation_year')==c.graduation_year}
    ids=list(result)
    schemes={r.id:r for r in (await session.scalars(select(GradingScheme).where(GradingScheme.institution_id==tenant))).all()}
    async def rows(model,fields):
        out=[]
        for start in range(0,len(ids),1000):
            query=select(*[getattr(model,k) for k in fields]).where(model.institution_id==tenant,model.student_id.in_(ids[start:start+1000]))
            if hasattr(model,'archived_at'):query=query.where(model.archived_at.is_(None))
            out.extend((await session.execute(query)).mappings().all())
        return out
    degree_rows=await rows(Degree,['id','student_id','grading_scheme_id','verification','created_at','semester_count','entry_semester'])
    degrees={}
    for row in sorted(degree_rows,key=lambda r:r['created_at']):degrees[row['student_id']]=row
    semesters=await rows(Semester,['id','student_id','degree_enrollment_id','number','cgpa','sgpa','percentage','verification','grading_scheme_id'])
    for id,r in result.items():r['academics']=[];r['semester_numbers']=[];r['skill_evidence']=[];r['preferences']={}
    def academic(owner,level,value,unit,scale,scheme=None,semester=None):
        result[owner]['academics'].append({'level':level,'value':str(value) if value is not None else None,'unit':unit,'scale':str(scale) if scale else None,'semester':semester,'conversion_source':scheme})
    for id,r in result.items():
        degree=degrees.get(id);scheme=schemes.get(degree['grading_scheme_id']) if degree else None
        academic(id,'degree',r.get('degree_cgpa'),'cgpa',scheme.scale if scheme else None)
        academic(id,'degree',r.get('degree_percentage'),'percentage',100,'grading_schemes:'+scheme.id if scheme and scheme.percentage_multiplier is not None and scheme.percentage_offset is not None else None)
    for s in semesters:
        degree=degrees.get(s['student_id'])
        if not degree or s['degree_enrollment_id']!=degree['id']:continue
        if s['verification']!='verified':continue
        result[s['student_id']]['semester_numbers'].append(s['number'])
        scheme=schemes.get(s['grading_scheme_id'] or degree['grading_scheme_id'])
        value=s['sgpa'] if s['sgpa'] is not None else s['cgpa']
        academic(s['student_id'],'semester',value,'cgpa',scheme.scale if scheme else None,semester=s['number'])
        if s['percentage'] is not None:academic(s['student_id'],'semester',s['percentage'],'percentage',100,semester=s['number'])
        elif value is not None and scheme and scheme.percentage_multiplier is not None and scheme.percentage_offset is not None:
            pct=value*scheme.percentage_multiplier+scheme.percentage_offset
            if 0<=pct<=100:academic(s['student_id'],'semester',pct,'percentage',100,'grading_schemes:'+scheme.id,s['number'])
    qualifications=await rows(SECTION_MODELS['qualifications'],['id','student_id','qualification_type','percentage','cgpa','cgpa_scale','grading_scheme_id','verification','passing_year','created_at'])
    chosen={}
    for row in sorted(qualifications,key=lambda r:(r['passing_year'] or 0,r['created_at'])):
        level='class12' if row['qualification_type']=='intermediate' else row['qualification_type']
        chosen[(row['student_id'],level)]=row
    for (id,level),row in chosen.items():
        if level not in {'class10','class12','diploma'} or row['verification']!='verified':continue
        scheme=schemes.get(row['grading_scheme_id']);scale=scheme.scale if scheme else row['cgpa_scale']
        academic(id,level,row['cgpa'],'cgpa',scale)
        value=row['percentage'];source=None
        if value is None and row['cgpa'] is not None and scheme and scheme.percentage_multiplier is not None and scheme.percentage_offset is not None:
            value=row['cgpa']*scheme.percentage_multiplier+scheme.percentage_offset;source='grading_schemes:'+scheme.id
        if value is not None and 0<=value<=100:academic(id,level,value,'percentage',100,source)
    current_semesters={}
    for start in range(0,len(ids),1000):current_semesters.update(dict((await session.execute(select(Student.id,Student.current_semester).where(Student.institution_id==tenant,Student.id.in_(ids[start:start+1000])))).all()))
    for id,record in result.items():
        degree=degrees.get(id);current=current_semesters.get(id)
        expected=set(range(degree['entry_semester'],min(current-1,degree['semester_count'])+1)) if degree and current else set()
        if expected-set(record['semester_numbers']):
            record['academic_data_gaps']=['Required prior-semester results are missing or unverified']
            for a in record['academics']:
                if a['level']=='degree':a['value']=None
            for key in ['degree_cgpa','degree_percentage','active_backlogs','historical_backlogs','backlog_attempts']:record[key]=None
    for row in await rows(SECTION_MODELS['skills'],['id','student_id','name','proficiency','verification','verified_by','evidence_url']):
        kind='officer_reviewed' if row['verification']=='verified' and row['verified_by'] else 'declared'
        result[row['student_id']]['skill_evidence'].append({'name':row['name'],'canonical':canonical(row['name'],config),'proficiency':row['proficiency'] or 'unknown','kind':kind,'source_type':'skill','source_id':str(row['id'])})
    for row in await rows(SECTION_MODELS['projects'],['id','student_id','technologies','verification','verified_by']):
        for name in re.split(r'[,;\n]',row['technologies'] or ''):
            if not name.strip():continue
            kind='officer_reviewed' if row['verification']=='verified' and row['verified_by'] else 'declared'
            result[row['student_id']]['skill_evidence'].append({'name':name.strip(),'canonical':canonical(name,config),'proficiency':'unknown','kind':kind,'source_type':'project','source_id':str(row['id'])})
    for row in await rows(SECTION_MODELS['certifications'],['id','student_id','title','verification','evidence_document_id','verified_by']):
        if row['verification']!='verified':continue
        for skill,titles in config.get('certification_skills',{}).items():
            if row['title'].casefold() in {x.casefold() for x in titles}:
                result[row['student_id']]['skill_evidence'].append({'name':skill,'canonical':canonical(skill,config),'proficiency':'unknown','kind':'document_supported' if row['evidence_document_id'] else 'officer_reviewed','source_type':'certification','source_id':str(row['id'])})
    for row in await rows(Assessment,['id','student_id','title','score','maximum_score']):
        if row['score'] is not None and row['maximum_score'] and row['score']/row['maximum_score']*100>=config.get('assessment_pass_percent',60):
            result[row['student_id']]['skill_evidence'].append({'name':row['title'],'canonical':canonical(row['title'],config),'proficiency':'unknown','kind':'assessment_supported','source_type':'assessment','source_id':str(row['id'])})
    # Preferences are professional declarations, never home addresses.
    pref=EXTRA_MODELS['placement-preferences']
    columns={'preferred_locations','work_arrangement'}
    for row in await rows(pref,['student_id',*sorted(columns)]):result[row['student_id']]['preferences']={k:row[k] for k in columns}
    wanted={canonical(x,config) for x in c.skills}
    result={id:r for id,r in result.items() if (not wanted or wanted<={e['canonical'] for e in r['skill_evidence']}) and (not c.preferred_location or c.preferred_location.casefold() in str(r['preferences']).casefold()) and (not c.work_mode or c.work_mode.casefold() in str(r['preferences']).casefold())}
    if before!=await revision(session,tenant):
        from fastapi import HTTPException
        raise HTTPException(409,'Academic/professional data changed; recompute against a consistent snapshot')
    return result,before

def match(criteria:dict,facts:dict,config:dict):
    c=Criteria.model_validate(criteria);checks=[]
    def check(key,expected,actual,state,reason,source=None):checks.append({'rule':key,'required':expected,'student':actual,'state':'pass' if state is True else 'fail' if state is False else 'unknown','reason':reason,'source':source})
    for key,expected in [('graduation_year',c.graduation_years),('course_id',c.course_ids),('department_id',c.department_ids)]:
        if not expected:continue
        actual=facts.get(key);accepted=list(expected)
        if key=='course_id':
            for course in expected:accepted+=config.get('approved_course_equivalents',{}).get(course,[])
        state=None if actual is None else actual in accepted
        check(key,accepted,actual,state,'Approved course equivalents included' if key=='course_id' else 'Explicit requirement comparison')
    for a in c.academics:
        rows=[r for r in facts.get('academics',[]) if r['level']==a.level and r['unit']==a.unit and r.get('semester')==a.semester and (a.unit!='cgpa' or r.get('scale') is not None and Decimal(r['scale'])==a.scale)]
        row=next((r for r in rows if r['value'] is not None),None);actual=Decimal(row['value']) if row else None
        check('academic.'+a.level+('.'+str(a.semester) if a.semester else ''),a.model_dump(mode='json'),row,actual>=a.minimum if actual is not None else None,'Verified academic comparison' if row else 'Missing/unverified result or incompatible scale; no universal grade conversion',row.get('conversion_source') if row else None)
    for number in c.required_semesters:check('semester.'+str(number),'Verified semester result',facts.get('semester_numbers'),True if number in facts.get('semester_numbers',[]) else None,'Missing semester results require review')
    for key,limit in [('active_backlogs',c.active_backlog_limit),('historical_backlogs',c.historical_backlog_limit)]:
        if limit is not None:
            actual=facts.get(key);check(key,limit,actual,None if actual is None else actual<=limit,'Active and historical backlog counts are evaluated separately')
    if c.additional_rules:
        state,details=evaluate(c.additional_rules,facts)
        def walk(node,path='0'):
            if 'op' in node:
                for i,ch in enumerate(node['children']):walk(ch,path+'.'+str(i))
            else:
                answer,why=evaluate(node,facts);check('additional.'+path,node,facts.get(node['field']),answer,why[0]['explanation'])
        # Keep the group outcome authoritative (OR children can legitimately fail).
        check('additional.group',c.additional_rules,None,state,'Approved AND/OR rule group');walk(c.additional_rules)
    aligned=[];levels={'beginner':1,'intermediate':2,'advanced':3,'expert':4}
    for group,skills in [('required',c.required_skills),('preferred',c.preferred_skills)]:
        for skill in skills:
            evidence=[e for e in facts.get('skill_evidence',[]) if e['canonical']==canonical(skill.name,config)]
            known=[levels[e['proficiency'].casefold()] for e in evidence if e['proficiency'].casefold() in levels]
            proficiency=None if not known else max(known)
            proven=any(e['kind']==skill.evidence for e in evidence)
            state=None if not evidence or skill.minimum_proficiency!='any' and proficiency is None or skill.evidence!='declared' and not proven else (proficiency>=levels[skill.minimum_proficiency] if skill.minimum_proficiency!='any' else True)
            aligned.append({'name':skill.name,'group':group,'present':bool(evidence),'satisfies':state is True,'supported':any(e['kind']!='declared' for e in evidence),'state':'pass' if state is True else 'fail' if state is False else 'unknown','evidence':evidence})
            if group=='required':check('skill.'+skill.name,skill.model_dump(),evidence,state,'No evidence/unknown proficiency requires review; a keyword is not proof of competence')
    if c.ambiguities:check('ambiguities','Officer clarification',c.ambiguities,None,'Unresolved requirement ambiguity')
    mandatory=[x['state'] for x in checks if not x['rule'].startswith('additional.') or x['rule']=='additional.group']
    if not mandatory and not c.open_eligibility:check('criteria','Approved mandatory criteria',None,None,'No mandatory eligibility criteria were provided');mandatory=['unknown']
    outcome='ineligible' if 'fail' in mandatory else 'needs_review' if 'unknown' in mandatory else 'eligible'
    components={};numerator=Decimal(0);denominator=0
    for name,weight,subset,flag in [('required',config.get('required_weight',60),[r for r in aligned if r['group']=='required'],'satisfies'),('preferred',config.get('preferred_weight',25),[r for r in aligned if r['group']=='preferred'],'satisfies'),('evidence',config.get('evidence_weight',15),aligned,'supported')]:
        hits=sum(bool(r[flag]) for r in subset);total=len(subset)
        components[name]={'weight':weight,'matched':hits,'total':total,'fraction':str(Decimal(hits)/total) if total else None}
        if total:denominator+=weight;numerator+=Decimal(weight)*Decimal(hits)/total
    score=float((100*numerator/denominator).quantize(Decimal('.01'))) if denominator else None
    return {'outcome':outcome,'explanation':checks,'alignment':{'formula_version':SCORE_VERSION,'rules_version':RULES_VERSION,'score':score,'components':components,'denominator':denominator,'skills':aligned,'unknown':[r['name'] for r in aligned if r['state']=='unknown'],'notice':'Skill alignment index, not a hiring probability. Unknown inputs count as zero; only absent criteria categories are excluded from the denominator. Eligibility is independent.'}}
