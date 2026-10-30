"""Validated rules and bulk, deterministic three-valued eligibility evaluation."""
from collections import defaultdict
from datetime import date
from decimal import Decimal, InvalidOperation
from fastapi import HTTPException
from sqlalchemy import select,func,literal,union_all
from ..models import Student, Department, Batch, SECTION_MODELS
from ..student360.models import Degree, Semester, Subject, Attempt, GradingScheme, AcademicSummary, EXTRA_MODELS
from ..student360.placement_models import Application, Offer, JobRole, Drive

FIELDS = {'department':'text','department_id':'text','course_id':'text','specialization_id':'text','graduation_year':'number',
 'class10_percentage':'number','class12_percentage':'number','diploma_percentage':'number','degree_cgpa':'number','degree_percentage':'number',
 'backlog_attempts':'number','active_backlogs':'number','historical_backlogs':'number','education_gap_months':'number','skills':'list','certifications':'list',
 'internship_months':'number','placed':'bool','previous_participation':'number','previous_rejections':'number',
 'existing_offers':'number','accepted_offers':'number','application_count':'number','application_status':'text'}
OPERATORS = {'eq','ne','gt','gte','lt','lte','between','in','not_in','contains','exists','not_exists'}
ACADEMIC = {'class10_percentage','class12_percentage','diploma_percentage','degree_cgpa','degree_percentage','active_backlogs','historical_backlogs','backlog_attempts','education_gap_months'}


def validate_rule(node, allow_rejections=False, depth=0, counter=None):
    counter = counter if counter is not None else [0]
    counter[0] += 1
    if depth > 8 or counter[0] > 100 or not isinstance(node, dict):
        raise HTTPException(422,'Rules allow at most 100 nodes and 8 levels')
    if 'op' in node:
        if set(node) != {'op','children'} or node['op'] not in {'and','or'} or not isinstance(node['children'],list) or not 1 <= len(node['children']) <= 30:
            raise HTTPException(422,'A rule group needs AND/OR and 1–30 child conditions')
        return {'op':node['op'],'children':[validate_rule(child,allow_rejections,depth+1,counter) for child in node['children']]}
    if not isinstance(node.get('field'),str)or not isinstance(node.get('operator'),str):raise HTTPException(422,'Eligibility field and operator must be text')
    if set(node)-{'field','operator','value'} or node.get('field') not in FIELDS or node.get('operator') not in OPERATORS:
        raise HTTPException(422,'Unknown eligibility field or operator')
    field,operator,value=node['field'],node['operator'],node.get('value')
    if isinstance(value,dict)or isinstance(value,list)and any(isinstance(item,(dict,list))for item in value):
        raise HTTPException(422,'Criterion values must be scalar values or a flat list')
    if isinstance(value,str)and len(value)>500 or isinstance(value,list)and any(isinstance(item,str)and len(item)>500 for item in value):
        raise HTTPException(422,'Eligibility comparison text is too long')
    if field=='previous_rejections' and not allow_rejections:
        raise HTTPException(403,'Institution policy does not permit previous-rejection filtering')
    if operator not in {'exists','not_exists'} and value is None:
        raise HTTPException(422,'This operator requires a comparison value')
    if operator in {'in','not_in','between'} and (not isinstance(value,list) or not value or (operator=='between' and len(value)!=2) or len(value)>100):
        raise HTTPException(422,'List operators require a bounded nonempty list; Between requires two values')
    if FIELDS[field]in {'text','list'}and operator not in {'exists','not_exists'}and any(not isinstance(item,str)for item in (value if isinstance(value,list)else[value])):raise HTTPException(422,'Text and list criteria require text values')
    if FIELDS[field]=='number' and operator not in {'exists','not_exists'}:
        if operator=='contains':raise HTTPException(422,'Contains requires a list or text field')
        try:
            for item in value if isinstance(value,list) else [value]:
                if not Decimal(str(item)).is_finite():
                    raise ValueError()
        except (InvalidOperation,ValueError):
            raise HTTPException(422,'Numeric eligibility criteria require finite decimal values')
    if FIELDS[field] != 'number' and operator in {'gt','gte','lt','lte','between'}:
        raise HTTPException(422,'Ordered comparisons require numeric criteria')
    if FIELDS[field]=='bool' and operator not in {'eq','ne','exists','not_exists'}:
        raise HTTPException(422,'Invalid boolean comparison')
    if FIELDS[field]=='bool' and operator in {'eq','ne'} and not isinstance(value,bool):
        raise HTTPException(422,'Placement status comparison must be true or false')
    return {'field':field,'operator':operator,**({'value':value} if value is not None else {})}


def evaluate(node,facts,path='0'):
    if 'op' in node:
        children=[evaluate(child,facts,path+'.'+str(i)) for i,child in enumerate(node['children'])]
        results=[item[0] for item in children]
        if node['op']=='and':
            result=False if False in results else None if None in results else True
        else:
            result=True if True in results else None if None in results else False
        return result,[detail for _,details in children for detail in details]
    field,operator=node['field'],node['operator']; actual=facts.get(field); expected=node.get('value')
    if actual is None:
        state='verification_pending'if field in facts.get('verification_pending_fields',[])else'data_incomplete'
        return None,[{'path':path,'outcome':'pending','data_state':state,'explanation':f'{field}: '+('record exists but verification is pending'if state=='verification_pending'else'required information is missing or incomplete')}]
    def normalize(value):
        if FIELDS[field]=='number':
            return Decimal(str(value))
        if isinstance(value,str):
            return value.casefold()
        return value
    left=normalize(actual) if not isinstance(actual,list) else [normalize(value) for value in actual]
    right=[normalize(value) for value in expected] if isinstance(expected,list) else normalize(expected) if expected is not None else None
    if operator=='exists': result=actual not in ('',[])
    elif operator=='not_exists': result=actual in ('',[])
    elif operator=='eq': result=left==right
    elif operator=='ne': result=left!=right
    elif operator=='gt': result=left>right
    elif operator=='gte': result=left>=right
    elif operator=='lt': result=left<right
    elif operator=='lte': result=left<=right
    elif operator=='between': result=right[0]<=left<=right[1]
    elif operator=='in': result=left in right
    elif operator=='not_in': result=left not in right
    elif operator=='contains': result=all(item in left for item in right) if isinstance(right,list) else right in left
    else: raise ValueError('Unvalidated operator')
    return bool(result),[{'path':path,'outcome':'eligible' if result else 'ineligible','explanation':f'{field}: {actual} {operator} {expected if expected is not None else ""}'}]


async def bulk_facts(session,institution_id,student_ids=None,company_id=None):
    query=select(Student).where(Student.institution_id==institution_id,Student.status=='active')
    if student_ids is not None:
        query=query.where(Student.id.in_(student_ids))
    scope=query.with_only_columns(Student.id).cte('eligibility_profile_scope')
    async def revision():
        # A single aggregate statement sees one DB snapshot. Compare all fact
        # sources before/after loading without locking 20,000 students or editors.
        models=[Student,SECTION_MODELS['qualifications'],SECTION_MODELS['skills'],SECTION_MODELS['certifications'],SECTION_MODELS['internships'],Degree,Semester,Subject,Attempt,EXTRA_MODELS['academic-gaps'],Application,Offer]
        parts=[]
        for model in models:
            owner=model.id if model is Student else model.student_id
            parts.append(select(literal(model.__tablename__),func.count(),func.coalesce(func.sum(func.coalesce(model.record_version,1)),0),func.max(model.updated_at)).where(model.institution_id==institution_id,owner.in_(select(scope.c.id))))
        session.info['eligibility_revision_check']=True
        try:return tuple((str(name),int(count),int(version),str(updated))for name,count,version,updated in(await session.execute(union_all(*parts))).all())
        finally:session.info.pop('eligibility_revision_check',None)
    before=await revision()
    students=list((await session.scalars(query.order_by(Student.id).execution_options(populate_existing=True))).all())
    ids=[s.id for s in students]
    if not ids: return {}
    departments={r.id:r.code for r in (await session.scalars(select(Department).where(Department.institution_id==institution_id))).all()}
    batches={r.id:r.graduation_year for r in (await session.scalars(select(Batch).where(Batch.institution_id==institution_id))).all()}
    async def rows(model):
        needed={
          'student_qualifications':['student_id','qualification_type','passing_year','created_at','percentage','cgpa','grading_scheme_id','verification','education_gap_months'],
          'student_skills':['student_id','name'], 'student_certifications':['student_id','title','verification'],
          'student_internships':['student_id','start_date','end_date','verification'],
          'student_degree_enrollments':['id','student_id','grading_scheme_id','verification','created_at'],
          'student_semesters':['id','student_id','degree_enrollment_id','number','verification','cgpa'],
          'student_subjects':['id','student_id','semester_id','credits'],
          'student_subject_attempts':['id','student_id','subject_id','attempt_number','verification','grade_points','result_status'],
          'student_applications':['student_id','job_role_id','status','applied_at'], 'student_offers':['id','student_id','status','annual_ctc'],
          'student_academic_gaps':['student_id','start_date','end_date','verification'],
        }[model.__tablename__]
        query=select(*[getattr(model,key)for key in needed]).where(model.institution_id==institution_id,model.student_id.in_(ids))
        if hasattr(model,'archived_at'): query=query.where(model.archived_at.is_(None))
        return list((await session.execute(query)).all())
    qualifications=await rows(SECTION_MODELS['qualifications']); skills=await rows(SECTION_MODELS['skills']); certifications=await rows(SECTION_MODELS['certifications']); internships=await rows(SECTION_MODELS['internships'])
    degrees=await rows(Degree); semesters=await rows(Semester); subjects=await rows(Subject); attempts=await rows(Attempt)
    applications=await rows(Application); offers=await rows(Offer)
    gaps=await rows(EXTRA_MODELS['academic-gaps'])
    schemes={r.id:r for r in (await session.scalars(select(GradingScheme).where(GradingScheme.institution_id==institution_id))).all()}
    job_roles={r.id:r.drive_id for r in (await session.scalars(select(JobRole).where(JobRole.institution_id==institution_id))).all()}
    drives={r.id:r.company_id for r in (await session.scalars(select(Drive).where(Drive.institution_id==institution_id))).all()}
    buckets={}
    for name,items in [('qualifications',qualifications),('skills',skills),('certifications',certifications),('internships',internships),('degrees',degrees),('semesters',semesters),('subjects',subjects),('applications',applications),('offers',offers),('gaps',gaps)]:
        bucket=defaultdict(list)
        for item in items: bucket[item.student_id].append(item)
        buckets[name]=bucket
    by_subject=defaultdict(list)
    for attempt in attempts: by_subject[attempt.subject_id].append(attempt)
    result={}
    for student in students:
        facts={field:None for field in FIELDS}
        facts['verification_pending_fields']=[]
        facts.update(student_id=student.id,name=student.full_name,student_code=student.student_code,roll_number=student.roll_number,
            department=departments.get(student.department_id),department_id=student.department_id,course_id=student.course_id,specialization_id=student.specialization_id,
            graduation_year=student.expected_graduation_year or batches.get(student.batch_id),academic_batch_id=student.batch_id,
            has_photo=bool(student.profile_photo_reference),student_record_version=student.record_version or 1)
        student_quals=sorted(buckets['qualifications'][student.id],key=lambda r:(r.passing_year or 0,r.created_at))
        for kinds,field in [({'class10'},'class10_percentage'),({'class12','intermediate'},'class12_percentage'),({'diploma'},'diploma_percentage')]:
            matching=[row for row in student_quals if row.qualification_type in kinds]
            if matching:
                row=matching[-1]
                value=row.percentage
                if value is None and row.cgpa is not None and row.grading_scheme_id in schemes:
                    scheme=schemes[row.grading_scheme_id]
                    if scheme.percentage_multiplier is not None and scheme.percentage_offset is not None:
                        value=row.cgpa*scheme.percentage_multiplier+scheme.percentage_offset
                if row.verification!='verified':facts['verification_pending_fields'].append(field)
                facts[field]=str(value) if row.verification=='verified' and value is not None else None
        if student_quals and all(row.education_gap_months is not None and row.verification=='verified' for row in student_quals):
            facts['education_gap_months']=sum(row.education_gap_months for row in student_quals)
            if any(gap.verification!='verified'or not gap.start_date or not gap.end_date for gap in buckets['gaps'][student.id]):facts['education_gap_months']=None
            else:facts['education_gap_months']+=sum(((gap.end_date-gap.start_date).days+29)//30 for gap in buckets['gaps'][student.id])
        student_degrees=sorted(buckets['degrees'][student.id],key=lambda row:row.created_at)
        if student_degrees:
            degree=student_degrees[-1]; scheme=schemes.get(degree.grading_scheme_id)
            selected_semesters=[row for row in buckets['semesters'][student.id] if row.degree_enrollment_id==degree.id]
            sem_ids={row.id for row in selected_semesters}
            student_subjects=[row for row in buckets['subjects'][student.id] if row.semester_id in sem_ids]
            known=bool(student_subjects) and degree.verification=='verified'
            weighted=Decimal(0); credits=Decimal(0); active=historical=backlog_attempts=0
            for subject in student_subjects:
                items=sorted(by_subject[subject.id],key=lambda row:row.attempt_number)
                if not items or any(row.verification!='verified' for row in items):
                    known=False; continue
                if items[-1].result_status not in {'passed','failed','absent'}:known=False;continue
                chosen=max(items,key=lambda row:(row.grade_points,row.attempt_number)) if scheme and scheme.attempt_policy=='best' else items[-1]
                credits+=subject.credits; weighted+=subject.credits*chosen.grade_points
                resolved=[item for item in items if item.result_status in {'passed','failed','absent'}]
                active+=int(bool(resolved)and resolved[-1].result_status!='passed')
                backlog_attempts+=sum(item.result_status in {'failed','absent'}for item in items)
                historical+=int(any(row.result_status in {'failed','absent'} for row in items))
            cgpa=None
            if known and credits: cgpa=(weighted/credits).quantize(Decimal('.001'))
            elif degree.verification=='verified' and selected_semesters:
                latest=max(selected_semesters,key=lambda row:row.number)
                if latest.verification=='verified': cgpa=latest.cgpa
            if cgpa is not None:
                facts['degree_cgpa']=str(cgpa)
                if scheme and scheme.percentage_multiplier is not None and scheme.percentage_offset is not None:
                    percentage=cgpa*scheme.percentage_multiplier+scheme.percentage_offset
                    if 0<=percentage<=100: facts['degree_percentage']=str(percentage.quantize(Decimal('.001')))
            if degree.verification!='verified'or any(at.verification!='verified'for sub in student_subjects for at in by_subject[sub.id]):
                facts['verification_pending_fields'].extend(['degree_cgpa','degree_percentage','active_backlogs','historical_backlogs','backlog_attempts'])
            if known: facts['active_backlogs'],facts['historical_backlogs'],facts['backlog_attempts']=active,historical,backlog_attempts
        facts['skills']=sorted({row.name for row in buckets['skills'][student.id] if row.name})
        facts['certifications']=sorted({row.title for row in buckets['certifications'][student.id] if row.title and row.verification=='verified'})
        if any(row.verification!='verified'for row in buckets['certifications'][student.id]):
            facts['certifications']=None;facts['verification_pending_fields'].append('certifications')
        facts['internship_months']=sum(max(0,((row.end_date or date.today())-row.start_date).days//30) for row in buckets['internships'][student.id] if row.start_date and row.verification=='verified')
        if any(row.verification!='verified'for row in buckets['internships'][student.id]):
            facts['internship_months']=None;facts['verification_pending_fields'].append('internship_months')
        available_offers=[offer for offer in buckets['offers'][student.id]if offer.status in {'released','viewed','accepted','joined'}]
        facts['placed']=bool(available_offers)
        facts['existing_offers']=len(available_offers)
        facts['accepted_offers']=sum(offer.status in {'accepted','joined'}for offer in available_offers)
        facts['highest_offer_ctc']=str(max((offer.annual_ctc for offer in available_offers),default=Decimal(0)))
        facts['active_application_count']=sum(row.status not in {'rejected','withdrawn'}for row in buckets['applications'][student.id])
        facts['application_count']=len(buckets['applications'][student.id])
        previous=sorted([row for row in buckets['applications'][student.id] if drives.get(job_roles.get(row.job_role_id))==company_id],key=lambda row:row.applied_at)
        facts['previous_participation']=len(previous); facts['previous_rejections']=sum(row.status=='rejected' for row in previous)
        facts['application_status']=previous[-1].status if previous else 'not_applied'
        facts['previous_application_at']=previous[-1].applied_at.isoformat()if previous else None
        result[student.id]=facts
    if before!=await revision():raise HTTPException(409,'Student data changed during eligibility evaluation. Apply the criteria again to use a consistent snapshot.')
    return result
