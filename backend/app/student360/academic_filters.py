"""Whitelisted, tenant-scoped academic expressions shared by student workspaces."""
import json
from fastapi import HTTPException
from sqlalchemy import select, func, case, cast, Numeric, or_, union_all
from sqlalchemy.orm import aliased
from ..models import Student, Department, Course, Batch, SECTION_MODELS
from .models import Degree, Semester

SEMESTER_FIELDS = {f'semester_{n}_{metric}' for n in range(1, 21) for metric in ['sgpa', 'cgpa']}
ACADEMIC_FIELDS = {'department', 'course', 'batch', 'branch', 'graduation_year', 'current_semester',
    'class10_percentage', 'class12_percentage', 'diploma_percentage', 'cgpa',
    'all_semesters_min_sgpa', 'recorded_semesters', 'semester_verification'} | SEMESTER_FIELDS


def parse_expression(value):
    if value is None or value == '' or value == {}:
        return None
    if isinstance(value, str):
        if len(value) > 16000:
            raise HTTPException(422, 'Academic filters are too large')
        try:
            value = json.loads(value)
        except ValueError:
            raise HTTPException(422, 'Invalid academic filter JSON')
    if not isinstance(value, dict):
        raise HTTPException(422, 'Academic filters must be a condition or AND/OR group')
    if value.get('op') in {'and','or'} and value.get('children') == []:
        return None
    return value


def internal_columns(student_id, institution):
    owner = aliased(Student)
    def master(column):
        return select(getattr(owner, column)).where(owner.id == student_id, owner.institution_id == institution).correlate_except(owner).scalar_subquery()
    degree = select(Degree.id).where(Degree.student_id == student_id, Degree.institution_id == institution,
        Degree.archived_at.is_(None)).order_by(Degree.created_at.desc(), Degree.id.desc()).limit(1).correlate_except(Degree).scalar_subquery()
    def semester(*columns):
        return select(*columns).where(Semester.student_id == student_id, Semester.institution_id == institution,
            Semester.archived_at.is_(None), or_(Semester.degree_enrollment_id == degree,
                (degree.is_(None)) & Semester.degree_enrollment_id.is_(None)))
    def latest(column, number=None):
        query = semester(column)
        if number is not None:
            query = query.where(Semester.number == number)
        return query.order_by(Semester.number.desc(), Semester.updated_at.desc(), Semester.id.desc()).limit(1).correlate_except(Semester).scalar_subquery()
    def reference(model, field):
        return select(model.name if model != Department else model.code).where(model.id == master(field),
            model.institution_id == institution).correlate_except(model).scalar_subquery()
    qualification = SECTION_MODELS['qualifications']
    def school(kinds):
        percentage = func.coalesce(qualification.percentage,
            qualification.marks_obtained * 100 / func.nullif(qualification.maximum_marks, 0))
        return select(percentage).where(qualification.student_id == student_id,
            qualification.institution_id == institution, qualification.archived_at.is_(None),
            qualification.qualification_type.in_(kinds)).order_by(qualification.passing_year.desc().nulls_last(),
                qualification.updated_at.desc(), qualification.id.desc()).limit(1).correlate_except(qualification).scalar_subquery()
    columns = {'department': reference(Department, 'department_id'), 'course': reference(Course, 'course_id'),
        'batch': reference(Batch, 'batch_id'), 'branch': master('branch'), 'graduation_year': master('expected_graduation_year'),
        'current_semester': func.coalesce(master('current_semester'), latest(Semester.number)), 'cgpa': latest(Semester.cgpa),
        'semester_verification': latest(Semester.verification), 'class10_percentage': school(['class10']),
        'class12_percentage': school(['class12', 'intermediate']), 'diploma_percentage': school(['diploma']),
        'recorded_semesters': semester(func.count(Semester.id)).correlate_except(Semester).scalar_subquery(),
        'all_semesters_min_sgpa': semester(case((func.count(Semester.sgpa) == func.count(Semester.id),
            func.min(Semester.sgpa)), else_=None)).correlate_except(Semester).scalar_subquery()}
    for n in range(1, 21):
        for metric in ['sgpa', 'cgpa']:
            columns[f'semester_{n}_{metric}'] = latest(getattr(Semester, metric), n)
    from ..models import Backlog
    from .models import Subject, Attempt
    result=select(Attempt.result_status).where(Attempt.subject_id==Subject.id,Attempt.institution_id==institution,
        Attempt.archived_at.is_(None)).order_by(Attempt.attempt_number.desc(),Attempt.id.desc()).limit(1).correlate_except(Attempt).scalar_subquery()
    def subjects(value):
        return select(value).select_from(Subject).join(Semester,Semester.id==Subject.semester_id).where(
            Subject.institution_id==institution,Subject.student_id==student_id,Subject.archived_at.is_(None),
            Semester.institution_id==institution,Semester.archived_at.is_(None),Semester.degree_enrollment_id==degree).correlate_except(Subject,Semester).scalar_subquery()
    total=subjects(func.count(Subject.id))
    resolved=subjects(func.sum(case((result.in_(['passed','failed','absent']),1),else_=0)))
    active=subjects(func.sum(case((result.in_(['failed','absent']),1),else_=0)))
    def backlog(*conditions):
        return select(func.count(Backlog.id)).where(Backlog.student_id==student_id,Backlog.institution_id==institution,*conditions).correlate_except(Backlog).scalar_subquery()
    legacy=backlog()
    columns['active_backlogs']=case(((total>0)&(total==resolved),active),(legacy>0,backlog(Backlog.cleared_at.is_(None))),else_=None)
    historical=select(func.count(func.distinct(Attempt.subject_id))).where(Attempt.student_id==student_id,
        Attempt.institution_id==institution,Attempt.archived_at.is_(None),Attempt.result_status.in_(['failed','absent'])).correlate_except(Attempt).scalar_subquery()
    columns['historical_backlogs']=case((total>0,historical),(legacy>0,legacy),else_=None)
    return columns


def external_columns(candidate):
    profile = candidate.profile
    columns = {field: cast(profile[key].as_float(),Numeric) for field, key in {
        'class10_percentage':'tenth', 'class12_percentage':'twelfth', 'diploma_percentage':'diploma',
        'cgpa':'cgpa', 'graduation_year':'graduation_year', 'current_semester':'current_semester',
        'active_backlogs':'active_backlogs', 'historical_backlogs':'historical_backlogs'}.items()}
    columns.update({field: profile[key].as_string() for field, key in {
        'department':'department', 'course':'degree', 'batch':'batch', 'branch':'branch'}.items()})
    for n in range(1, 21):
        for metric in ['sgpa', 'cgpa']:
            columns[f'semester_{n}_{metric}'] = cast(profile['semesters'][str(n)][metric].as_float(),Numeric)
    columns['department']=func.coalesce(func.nullif(columns['department'],''),columns['branch'])
    columns['cgpa']=func.coalesce(columns['cgpa'],*[columns[f'semester_{n}_cgpa'] for n in range(20,0,-1)])
    values = [columns[f'semester_{n}_sgpa'] for n in range(1, 21)]
    # Explicit semester entries are required; an absent result never counts as zero.
    columns['recorded_semesters'] = sum(case((or_(columns[f'semester_{n}_sgpa'].is_not(None),columns[f'semester_{n}_cgpa'].is_not(None)),1),else_=0) for n in range(1,21))
    graded_semesters=sum(case((value.is_not(None),1),else_=0) for value in values)
    recorded=union_all(*[select(value.label('score')).correlate(candidate) for value in values]).subquery()
    minimum=select(func.min(recorded.c.score)).scalar_subquery()
    columns['all_semesters_min_sgpa'] = case(((columns['recorded_semesters']>0)&(columns['recorded_semesters']==graded_semesters),minimum),else_=None)
    return columns


async def compile_expression(session, actor, expression, columns):
    from . import service as svc
    from ..grids.router import filter_sql
    expression = parse_expression(expression)
    if expression is None:
        return None
    if not await svc.is_officer(session, actor):
        private = {rule.field for rule in await svc.policies(session, actor) if rule.privacy == 'confidential' or rule.mask_for_student and 'student' in await svc.role_names(session, actor)}
        restricted = set()
        if private & {'percentage','marks_obtained','maximum_marks'}:
            restricted |= {'class10_percentage','class12_percentage','diploma_percentage'}
        if private & {'cgpa','sgpa','grade_points','number','verification'}:
            restricted |= SEMESTER_FIELDS | {'cgpa','all_semesters_min_sgpa','recorded_semesters','semester_verification'}
        for field, source in [('department','department_id'),('course','course_id'),('batch','academic_batch_id'),('branch','branch'),('graduation_year','expected_graduation_year')]:
            if source in private:
                restricted.add(field)
        columns = {key:value for key,value in columns.items() if key not in restricted}
    def validate(node, depth=0):
        if not isinstance(node,dict) or depth > 8:
            raise HTTPException(422,'Use at most 8 nested academic filter groups')
        if 'op' in node:
            if node['op'] not in {'and','or'} or not isinstance(node.get('children'),list):
                raise HTTPException(422,'Choose an AND or OR group of conditions')
            for child in node.get('children',[]):validate(child,depth+1)
            return
        field = node.get('field','')
        if node.get('operator') in {'empty','not_empty'}:
            return
        raw = node.get('value')
        values = raw if isinstance(raw,list) else [raw]
        if not values or any(value is None or isinstance(value,str) and not value.strip() for value in values):
            raise HTTPException(422,'Enter a filter value, or choose Is empty / Is not empty')
        if node.get('operator') == 'between':
            try:
                if len(values)!=2 or float(values[0])>float(values[1]):raise ValueError()
            except (ValueError,TypeError):raise HTTPException(422,'Enter a valid minimum and maximum range')
        limit = 100 if field.endswith('_percentage') else 10 if field in {'cgpa','all_semesters_min_sgpa'} or field in SEMESTER_FIELDS else 20 if field in {'current_semester','recorded_semesters'} else None
        if limit is not None:
            try:
                if any(not 0 <= float(value) <= limit for value in values):raise ValueError()
            except (ValueError,TypeError):raise HTTPException(422,f'{field} must be between 0 and {limit}')
    validate(expression)
    return filter_sql(expression,columns)
