from ..storage.service import generated as storage_generated
"""Staff directory: live SQL academics, scoped aggregates and frozen selections."""
import csv
import hashlib
import io
import json
import re
from datetime import timedelta
from decimal import Decimal
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request, BackgroundTasks
from fastapi.responses import StreamingResponse
from pydantic import Field, model_validator
from sqlalchemy import select, func, case, and_, or_, literal, cast, String, Numeric, Integer, union_all, text, Index
from sqlalchemy.orm import aliased
from ..core import db
from ..models import Student, Department, Course, Batch, Institution, Document, Audit, SECTION_MODELS, now, User
from ..security import require, permissions
from ..grids.models import GridView, GridToken
from .schemas import Strict, REGISTRY, Master
from .models import Degree, Semester, Subject, Attempt, GradingScheme, EXTRA_MODELS
from .placement_models import Application, Offer, Interview, Attendance
from ..operations.models import Evaluation, EligibilityRule, RuleSet, Shortlist, ShortlistMember
from . import service as svc

router = APIRouter(prefix='/api/v1/student-directory', tags=['Student directory'])
MODULE = 'student-directory'
# Keep disposable create_all schemas equivalent to migration 0018 as well.
for name,model,columns in [
    ('ix_directory_degree_lookup',Degree,['institution_id','student_id','created_at','id']),
    ('ix_directory_attempt_rank',Attempt,['institution_id','subject_id','attempt_number']),
    ('ix_directory_offer_status',Offer,['institution_id','student_id','status']),
    ('ix_directory_document_state',Document,['institution_id','student_id','verification']),
    ('ix_directory_application_status',Application,['institution_id','student_id','status']),
    ('ix_directory_evaluation_latest',Evaluation,['institution_id','rule_id','student_id','evaluated_at','id']),
]:
    Index(name,*[getattr(model,column) for column in columns])

MAX_SELECTION = 20000
COLUMNS = {'student','academics','skills','placement','linkedin','projects'}
FILTER_FIELDS={'email','phone','name','roll_number','registration_number','student_code','department','course','batch','graduation_year','cgpa','class10_percentage','class12_percentage','active_backlogs','historical_backlogs','documents','readiness','placement_status','completion','status','verification','application_count','interview_count','offer_count','created_at'}
EXPORT_FIELDS=['student_code','name','roll_number','department','course','batch','class10_percentage','class12_percentage','diploma_percentage','cgpa','cgpa_scale','active_backlogs','historical_backlogs','skills','placement_status']
CONTACT_EXPORT_FIELDS={'email','phone'}

MISSING_FIELDS={'branch','department_id','course_id','batch_id','graduation_year','study_year','semester','class10_percentage','class12_percentage','diploma_percentage','cgpa','photo','contacts','guardians','addresses','skills','documents'}

class DirectoryQuery(Strict):
    needs_verification: bool = False
    missing_fields: list[str] = Field(default_factory=list,max_length=20)
    missing_mode: str = 'any'
    q: str = Field(default='', max_length=200)
    department_ids: list[str] = Field(default_factory=list, max_length=30)
    course_ids: list[str] = Field(default_factory=list, max_length=30)
    branches: list[str] = Field(default_factory=list, max_length=30)
    batch_ids: list[str] = Field(default_factory=list, max_length=30)
    graduation_years: list[int] = Field(default_factory=list, max_length=30)
    study_years: list[int] = Field(default_factory=list, max_length=10)
    semesters: list[int] = Field(default_factory=list, max_length=20)
    min_cgpa: Decimal | None = Field(default=None, ge=0, le=100)
    max_cgpa: Decimal | None = Field(default=None, ge=0, le=100)
    min_class10: Decimal | None = Field(default=None, ge=0, le=100)
    min_class12: Decimal | None = Field(default=None, ge=0, le=100)
    min_diploma: Decimal | None = Field(default=None, ge=0, le=100)
    backlogs_min: int | None = Field(default=None, ge=0, le=1000)
    backlogs_max: int | None = Field(default=None, ge=0, le=1000)
    backlog_state: str = 'any'
    backlog_history: str = 'any'
    education_gap: str = 'any'
    skills: list[str] = Field(default_factory=list, max_length=30)
    skill_mode: str = 'any'
    certifications: list[str] = Field(default_factory=list, max_length=30)
    student_status: list[str] = Field(default_factory=list, max_length=3)
    placement_status: list[str] = Field(default_factory=list, max_length=10)
    preferred_roles: list[str] = Field(default_factory=list, max_length=30)
    preferred_locations: list[str] = Field(default_factory=list, max_length=30)
    cities: list[str] = Field(default_factory=list, max_length=30)
    relocation: str = 'any'
    internship: str = 'any'
    min_completion: int | None = Field(default=None, ge=0, le=100)
    max_completion: int | None = Field(default=None, ge=0, le=100)
    residence: list[str] = Field(default_factory=list, max_length=3)
    documents: str = 'any'
    readiness: str = 'any'
    cgpa_band: str = 'any'
    sort: str = 'name'
    page: int = Field(default=1, ge=1, le=100000)
    size: int = Field(default=25, ge=1, le=100)
    view: str = 'list'
    grid_layout: dict = Field(default_factory=dict)
    export_layout: dict = Field(default_factory=dict)
    academic_filters: dict | None = None
    filters: dict | None = None
    sorts: list[dict] = Field(default_factory=list,max_length=5)
    rule_version_id: UUID | None = None
    board_drive_id: UUID | None = None
    board_role_id: UUID | None = None
    columns: list[str] = Field(default_factory=lambda: ['student','academics','skills','placement','linkedin','projects'], max_length=6)

    @model_validator(mode='after')
    def constraints(self):
        if set(self.missing_fields)-MISSING_FIELDS or self.missing_mode not in {'any','all'}:raise ValueError('Invalid missing-data filter')
        if len(json.dumps(self.grid_layout))>20000:raise ValueError('Grid layout is too large')
        for sort in self.sorts:
            if set(sort)!={'field','direction'} or sort['field'] not in FILTER_FIELDS or sort['direction'] not in {'asc','desc'}:raise ValueError('Invalid directory sort')
        choices = {'backlog_state': {'any','none','active','unknown'}, 'backlog_history': {'any','none','has','unknown'},
            'education_gap': {'any','none','has','unknown'}, 'skill_mode': {'any','all'}, 'relocation': {'any','yes','no','unknown'},
            'internship': {'any','yes','none'}, 'documents': {'any','verified','pending','rejected','missing'},
            'readiness': {'any','ready','not_ready','unknown'}, 'view': {'list','cards','grid','compact','board','analytics','360'},
            'cgpa_band': {'any','9_10','8_9','7_5_8','below_7_5','other_scale','missing'}}
        for key, allowed in choices.items():
            if getattr(self,key) not in allowed: raise ValueError(f'Invalid {key}')
        for low, high in [('min_cgpa','max_cgpa'),('backlogs_min','backlogs_max'),('min_completion','max_completion')]:
            if getattr(self,low) is not None and getattr(self,high) is not None and getattr(self,low)>getattr(self,high):
                raise ValueError(f'{low} cannot exceed {high}')
        if self.sort.lstrip('-') not in {'name','cgpa','backlogs','completion','student_code','created_at'}: raise ValueError('Unsupported sort')
        if not set(self.columns)<=COLUMNS or 'student' not in self.columns: raise ValueError('Student column is required')
        for key in ['department_ids','course_ids','batch_ids']:
            for value in getattr(self,key):
                if value!='__missing__': UUID(value)
        if any(n<1 or n>20 for n in self.semesters) or any(n<1 or n>10 for n in self.study_years): raise ValueError('Invalid year or semester')
        if any(year < 1950 or year > 2200 for year in self.graduation_years): raise ValueError('Invalid graduation year')
        if not set(self.residence)<={'hosteller','day_scholar','__missing__'}: raise ValueError('Invalid residence')
        if not set(self.student_status) <= {'active','passed','discontinued'}: raise ValueError('Invalid student status')
        if not set(self.placement_status)<={'eligible','not_assessed','not_ready','shortlisted','interview','offered','placed'}: raise ValueError('Invalid placement status')
        for key in ['branches','skills','certifications','preferred_roles','preferred_locations','cities']:
            if any(not value.strip() or len(value)>200 for value in getattr(self,key)): raise ValueError('Invalid filter text')
        return self

class SavedInput(Strict):
    name: str = Field(min_length=1,max_length=100)
    state: DirectoryQuery
    shared: bool = False

class RenameInput(Strict):
    name: str = Field(min_length=1,max_length=100)

class Selection(Strict):
    student_ids: list[UUID] = Field(default_factory=list,max_length=500)
    snapshot_id: UUID | None = None
    excluded_ids: list[UUID] = Field(default_factory=list,max_length=500)
    @model_validator(mode='after')
    def choice(self):
        if bool(self.student_ids)==bool(self.snapshot_id): raise ValueError('Supply student IDs or one selection snapshot')
        if self.excluded_ids and not self.snapshot_id: raise ValueError('Exclusions require a snapshot')
        return self

class DirectoryShortlist(Strict):
    selection: Selection
    shortlist_id: UUID
    expected_version: int = Field(ge=1)
    override_reason: str = Field(default='',max_length=1000)

class DirectoryExport(Selection):
    full_profile: bool = False
    format: str = 'csv'
    columns: list[str] = Field(default_factory=lambda:list(EXPORT_FIELDS),min_length=1,max_length=30)
    @model_validator(mode='after')
    def export_constraints(self):
        if self.format not in {'csv','xlsx'} or set(self.columns)-(set(EXPORT_FIELDS)|CONTACT_EXPORT_FIELDS) or len(set(self.columns))!=len(self.columns):raise ValueError('Invalid export format or columns')
        return self

class DirectoryStatus(Strict):
    selection: Selection
    status: str

@router.post('/status/preview')
async def preview_status(data:DirectoryStatus,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    if 'students.read' not in await permissions(session,actor):raise HTTPException(403,'Staff directory access required')
    if data.status not in {'active','passed','discontinued'}:raise HTTPException(422,'Choose a supported student status')
    ids=await resolve(session,actor,data.selection,500)
    records=(await session.scalars(select(Student).where(Student.id.in_(ids),Student.institution_id==actor.institution_id))).all()
    from ..grids.router import preview_edits
    changed=[row for row in records if row.status!=data.status]
    if not changed:raise HTTPException(409,'All selected students already have this status')
    names={row.id:row.full_name for row in changed}
    skipped=len(records)-len(changed)
    result=await preview_edits('students',{'edits':[{'id':row.id,'expected_version':row.record_version or 1,'values':{'status':data.status}} for row in changed]},request,actor,session)
    result['changes']=[{**row,'name':names.get(row['id'],row['id'])} for row in result['changes']]
    result['skipped']=skipped
    return result

@router.post('/recipients')
async def recipients(selection:Selection,actor=Depends(require('companies.write')),session=Depends(db)):
    if 'students.read' not in await permissions(session,actor):raise HTTPException(403,'Staff directory access required')
    return {'student_ids':await resolve(session,actor,selection,2000)}

def scoped(model, institution):
    conditions=[model.institution_id==institution]
    if hasattr(model,'archived_at'): conditions.append(model.archived_at.is_(None))
    return conditions

def present(model, institution, *conditions):
    return select(model.id).where(*scoped(model,institution), model.student_id==Student.id,*conditions).correlate(Student).exists()

def projection(institution, dialect, readiness_rule=None):
    """One row per student; academical values never use stale summary caches."""
    q=SECTION_MODELS['qualifications']; skills=SECTION_MODELS['skills']; cert=SECTION_MODELS['certifications']
    ranked_attempt=select(Attempt.id.label('id'),Attempt.subject_id.label('subject_id'),Attempt.grade_points.label('points'),Attempt.result_status.label('result'),
        func.row_number().over(partition_by=Attempt.subject_id,order_by=Attempt.attempt_number.desc()).label('rn'),
        func.max(Attempt.grade_points).over(partition_by=Attempt.subject_id).label('best_points'),
        func.max(case((Attempt.result_status.in_(['failed','absent']),1),else_=0)).over(partition_by=Attempt.subject_id).label('failed')).where(*scoped(Attempt,institution)).cte('directory_attempts')
    # Fold the latest result, best points and backlog history into one row per
    # subject, avoiding a second scan/join of the full attempt history.
    ranked_attempt=select(ranked_attempt).where(ranked_attempt.c.rn==1).cte('directory_latest_attempt')
    resolved=ranked_attempt.c.result.in_(['passed','failed','absent'])
    points=case((GradingScheme.attempt_policy=='best',ranked_attempt.c.best_points),else_=ranked_attempt.c.points)
    aggregates=select(Semester.degree_enrollment_id.label('degree_id'),func.count(Subject.id).label('subjects'),
        func.sum(case((resolved,1),else_=0)).label('resolved'),
        func.sum(case((resolved,Subject.credits),else_=0)).label('credits'),
        func.sum(case((resolved,Subject.credits*points),else_=0)).label('weighted'),
        func.sum(case((ranked_attempt.c.result.in_(['failed','absent']),1),else_=0)).label('active'),
        func.sum(func.coalesce(ranked_attempt.c.failed,0)).label('history')).select_from(Subject).join(Semester,Semester.id==Subject.semester_id).join(
        Degree,Degree.id==Semester.degree_enrollment_id).join(GradingScheme,GradingScheme.id==Degree.grading_scheme_id).outerjoin(
        ranked_attempt,ranked_attempt.c.subject_id==Subject.id).where(
        *scoped(Subject,institution),*scoped(Semester,institution),*scoped(Degree,institution),GradingScheme.institution_id==institution).group_by(Semester.degree_enrollment_id).cte('directory_academics').prefix_with('MATERIALIZED',dialect='postgresql')
    known=and_(aggregates.c.subjects>0,aggregates.c.resolved==aggregates.c.subjects)
    cgpa=case((and_(known,aggregates.c.credits>0),aggregates.c.weighted/cast(aggregates.c.credits,Numeric)),else_=Semester.cgpa)
    active=case((known,aggregates.c.active),else_=None); history=case((known,aggregates.c.history),else_=None)
    def qualification(kinds):
        scheme=aliased(GradingScheme)
        return select(func.coalesce(q.percentage,q.cgpa*scheme.percentage_multiplier+scheme.percentage_offset)).outerjoin(
            scheme,and_(scheme.id==q.grading_scheme_id,scheme.institution_id==institution)).where(*scoped(q,institution),q.student_id==Student.id,
            q.qualification_type.in_(kinds)).order_by(q.passing_year.desc().nullslast(),q.created_at.desc(),q.id.desc()).limit(1).correlate(Student).scalar_subquery()
    scores=[Student.first_name,Student.date_of_birth,Student.department_id,Student.course_id,Student.batch_id,Student.admission_year,Student.expected_graduation_year]
    completion=sum(case((field.is_not(None),1),else_=0) for field in scores)
    completion+=sum(case((present(REGISTRY[section],institution),1),else_=0) for section in ['contacts','guardians','addresses','qualifications','degrees','skills','projects'])
    completion=cast(func.round(completion*100/14,0),Integer)
    doc_exists=present(Document,institution)
    doc_state=case((~doc_exists,'missing'),(present(Document,institution,Document.verification=='rejected'),'rejected'),
        (present(Document,institution,or_(Document.verification!='verified',Document.verification.is_(None))),'pending'),else_='verified')
    role_rules=select(EligibilityRule.id.label('id'),func.row_number().over(partition_by=EligibilityRule.rule_set_id,
        order_by=EligibilityRule.version.desc()).label('rn')).join(RuleSet,RuleSet.id==EligibilityRule.rule_set_id).where(
        EligibilityRule.institution_id==institution,RuleSet.institution_id==institution,RuleSet.archived_at.is_(None),
        EligibilityRule.draft==False,EligibilityRule.job_role_id.is_not(None))
    if readiness_rule: role_rules=role_rules.where(EligibilityRule.id==readiness_rule)
    rules=role_rules.cte('directory_rules')
    # Any source change after the evaluation makes it stale, including changes to another rule's source data.
    sources=[Student, q, Degree, Semester, Subject, Attempt, skills, cert, REGISTRY['internships'],EXTRA_MODELS['academic-gaps'],Application,Offer]
    current_rules=select(rules.c.id).where(rules.c.rn==1)
    evaluated_students=select(Evaluation.student_id).where(*scoped(Evaluation,institution),Evaluation.rule_id.in_(current_rules)).distinct()
    updates=union_all(*[select((model.id if model is Student else model.student_id).label('student_id'),model.updated_at.label('changed')).where(
        *scoped(model,institution),(model.id if model is Student else model.student_id).in_(evaluated_students)) for model in sources]).cte('directory_updates')
    latest_updates=select(updates.c.student_id,func.max(updates.c.changed).label('changed')).group_by(updates.c.student_id).cte('directory_latest_update')
    eval_rank=select(Evaluation.id.label('id'),func.row_number().over(partition_by=[Evaluation.student_id,Evaluation.rule_id],
        order_by=[Evaluation.evaluated_at.desc(),Evaluation.id.desc()]).label('rn')).where(*scoped(Evaluation,institution),Evaluation.rule_id.in_(current_rules)).cte('directory_evaluation_rank')
    readiness=select(Evaluation.student_id.label('student_id'),func.max(case((Evaluation.outcome=='eligible',1),else_=0)).label('ready'),
        func.max(case((Evaluation.outcome=='pending',1),else_=0)).label('pending')).join(eval_rank,and_(eval_rank.c.id==Evaluation.id,eval_rank.c.rn==1)).join(
        rules,and_(rules.c.id==Evaluation.rule_id,rules.c.rn==1)).join(latest_updates,latest_updates.c.student_id==Evaluation.student_id).where(
        *scoped(Evaluation,institution),Evaluation.evaluated_at>=latest_updates.c.changed).group_by(Evaluation.student_id).cte('directory_readiness').prefix_with('MATERIALIZED',dialect='postgresql')
    ready=case((readiness.c.ready==1,'ready'),(or_(readiness.c.student_id.is_(None),readiness.c.pending==1),'unknown'),else_='not_ready')
    offered=present(Offer,institution,Offer.status.in_(['released','viewed','accepted','joined']))
    placed=present(Offer,institution,Offer.status.in_(['accepted','joined']))
    shortlisted=present(ShortlistMember,institution,ShortlistMember.removed==False)
    status=case((placed,'placed'),(offered,'offered'),(present(Application,institution,Application.status.in_(['interview_scheduled','interviewing','interviewed','assessment_scheduled','assessment_completed'])),'interview'),
        (or_(shortlisted,present(Application,institution,Application.status=='shortlisted')),'shortlisted'),(ready=='ready','eligible'),(ready=='not_ready','not_ready'),else_='not_assessed')
    gap=EXTRA_MODELS['academic-gaps']
    gap_days=func.julianday(gap.end_date)-func.julianday(gap.start_date) if dialect=='sqlite' else gap.end_date-gap.start_date
    gap_months=select(func.coalesce(func.sum(func.floor((gap_days+29)/30)),0)).where(*scoped(gap,institution),gap.student_id==Student.id).correlate(Student).scalar_subquery()
    qual_missing=select(q.id).where(*scoped(q,institution),q.student_id==Student.id,q.education_gap_months.is_(None)).correlate(Student).exists()
    qual_gap=select(func.coalesce(func.sum(q.education_gap_months),0)).where(*scoped(q,institution),q.student_id==Student.id).correlate(Student).scalar_subquery()
    gap_value=case((and_(present(q,institution),~qual_missing),qual_gap+gap_months),else_=None)
    gap_has=or_(present(gap,institution),present(q,institution,q.education_gap_months>0))
    prefs=REGISTRY['placement-preferences']
    relocation=select(prefs.relocation_willing).where(*scoped(prefs,institution),prefs.student_id==Student.id).order_by(prefs.updated_at.desc(),prefs.id.desc()).limit(1).correlate(Student).scalar_subquery()
    from .contact_summary import contact_column
    cols={'email':contact_column(Student.id,institution,'email'),'phone':contact_column(Student.id,institution,'phone'),'id':Student.id,'record_version':func.coalesce(Student.record_version,1),'name':Student.full_name,'student_code':Student.student_code,'roll_number':Student.roll_number,
        'registration_number':Student.registration_number,'status':Student.status,'verification':Student.profile_verification_status,
        'application_count':select(func.count()).select_from(Application).where(Application.institution_id==institution,Application.student_id==Student.id).correlate(Student).scalar_subquery(),
        'interview_count':select(func.count()).select_from(Interview).where(Interview.institution_id==institution,Interview.student_id==Student.id,select(Attendance.id).where(Attendance.interview_id==Interview.id,Attendance.institution_id==institution,Attendance.status.in_(['present','late'])).exists()).correlate(Student).scalar_subquery(),
        'offer_count':select(func.count()).select_from(Offer).where(Offer.institution_id==institution,Offer.student_id==Student.id,Offer.status.in_(['released','viewed','accepted','joined'])).correlate(Student).scalar_subquery(),
        'department_id':Student.department_id,'department':Department.code,'course_id':Student.course_id,'course':Course.name,
        'batch_id':Student.batch_id,'batch':Batch.name,'graduation_year':Student.expected_graduation_year,
        'specialization_id':Student.specialization_id,'branch':Student.branch,'study_year':Student.current_year,'semester':Student.current_semester,
        'residence':Student.accommodation_type,'cgpa':cgpa,'cgpa_scale':GradingScheme.scale,'active_backlogs':active,'historical_backlogs':history,
        'class10_percentage':qualification(['class10']),'class12_percentage':qualification(['class12','intermediate']),'diploma_percentage':qualification(['diploma']),
        'completion':completion,'documents':doc_state,'readiness':ready,'placement_status':status,'has_offer':offered,'shortlisted':shortlisted,
        'internship':present(REGISTRY['internships'],institution),'relocation':relocation,'education_gap_months':gap_value,'has_gap':gap_has,
        'created_at':Student.created_at,'has_photo':Student.profile_photo_reference.is_not(None),'photo_version':func.coalesce(Student.record_version,1)}
    degree_lookup=aliased(Degree)
    degree_id=select(degree_lookup.id).where(*scoped(degree_lookup,institution),degree_lookup.student_id==Student.id).order_by(degree_lookup.created_at.desc(),degree_lookup.id.desc()).limit(1).correlate(Student).scalar_subquery()
    sem_lookup=aliased(Semester)
    sem_id=select(sem_lookup.id).where(*scoped(sem_lookup,institution),sem_lookup.degree_enrollment_id==Degree.id).order_by(sem_lookup.number.desc()).limit(1).correlate(Degree).scalar_subquery()
    return select(*[value.label(key) for key,value in cols.items()]).select_from(Student).outerjoin(Department,and_(Department.id==Student.department_id,Department.institution_id==institution)).outerjoin(
        Course,and_(Course.id==Student.course_id,Course.institution_id==institution)).outerjoin(Batch,and_(Batch.id==Student.batch_id,Batch.institution_id==institution)).outerjoin(
        Degree,Degree.id==degree_id).outerjoin(GradingScheme,and_(GradingScheme.id==Degree.grading_scheme_id,GradingScheme.institution_id==institution)).outerjoin(
        Semester,Semester.id==sem_id).outerjoin(aggregates,aggregates.c.degree_id==Degree.id).outerjoin(readiness,readiness.c.student_id==Student.id).where(
        Student.institution_id==institution,Student.archived_at.is_(None),Student.status!='archived')

READINESS = 'Ready = eligible in a current, non-stale saved evaluation for a published job rule. Pending, missing or stale assessments are Not assessed. Source changes invalidate readiness until reassessed. A configured directory_readiness_rule_version_id limits this to that published rule.'
COMPLETION = 'Data completeness: seven core identity/admission fields and seven populated profile sections, matching Student 360. This is not eligibility.'

def band_conditions(c):
    return {'9_10':and_(c.cgpa_scale==10,c.cgpa>=9,c.cgpa<=10),'8_9':and_(c.cgpa_scale==10,c.cgpa>=8,c.cgpa<9),
        '7_5_8':and_(c.cgpa_scale==10,c.cgpa>=Decimal('7.5'),c.cgpa<8),'below_7_5':and_(c.cgpa_scale==10,c.cgpa<Decimal('7.5')),
        'other_scale':and_(c.cgpa.is_not(None),or_(c.cgpa_scale!=10,c.cgpa_scale.is_(None))),'missing':c.cgpa.is_(None)}

def filtered_query(base, data, institution):
    b=base.subquery('directory_base') if hasattr(base,'subquery') else base.alias('directory_base'); query=select(b); c=b.c
    if data.filters:
        from ..grids.router import filter_sql
        query=query.where(filter_sql(data.filters,{key:c[key] for key in FILTER_FIELDS}))
    def relation(model,*conditions):
        return select(model.id).where(*scoped(model,institution),model.student_id==c.id,*conditions).correlate(b).exists()
    if data.needs_verification:
        pending=[c.verification=='pending',c.documents=='pending']
        pending.extend(relation(REGISTRY[section],REGISTRY[section].verification=='pending') for section in ['qualifications','degrees','semesters','skills','certifications'])
        query=query.where(or_(*pending))
    if data.missing_fields:
        missing=[]
        for field in data.missing_fields:
            if field=='photo': condition=c.has_photo.is_(False)
            elif field=='documents': condition=c.documents=='missing'
            elif field in {'contacts','guardians','addresses','skills'}: condition=~relation(REGISTRY[field])
            elif field=='branch': condition=and_(or_(c.branch.is_(None),func.trim(c.branch)==''),c.specialization_id.is_(None))
            else: condition=c[field].is_(None)
            missing.append(condition)
        query=query.where(and_(*missing) if data.missing_mode=='all' else or_(*missing))
    if data.q.strip():
        contacts=REGISTRY['contacts']; skills=REGISTRY['skills']
        def pattern(value):
            return '%'+value.replace('\\','\\\\').replace('%','\\%').replace('_','\\_')+'%'
        alternatives=[]
        for term in [v.strip() for v in re.split(r'[,;\n]+',data.q) if v.strip()]:
            value=pattern(term)
            compact=pattern(re.sub(r'\s+','',term).lower())
            names=[c.name, c.student_code, c.roll_number, c.registration_number]
            alternatives.append(or_(
                c.id.in_(select(Student.id).where(Student.institution_id==institution,cast(Student.identity['merged_profiles'].as_string(),String).ilike(value,escape='\\'))),
                func.replace(cast(c.id,String),'-','').ilike(pattern(term.replace('-','')),escape='\\'),
                *[column.ilike(value,escape='\\') for column in [*names,cast(c.id,String),c.department]],
                *[func.replace(func.lower(column),' ','').like(compact,escape='\\') for column in names],
                and_(*[c.name.ilike(pattern(word),escape='\\') for word in term.split()]),
                relation(contacts,contacts.value.ilike(value,escape='\\')),
                relation(skills,skills.name.ilike(value,escape='\\'))))
        if alternatives: query=query.where(or_(*alternatives))
    for key,column in [('department_ids',c.department_id),('course_ids',c.course_id),('batch_ids',c.batch_id),('residence',c.residence)]:
        values=getattr(data,key)
        if values: query=query.where(or_(column.in_([v for v in values if v!='__missing__']),column.is_(None) if '__missing__' in values else literal(False)))
    if data.graduation_years: query=query.where(c.graduation_year.in_(data.graduation_years))
    if data.branches:
        branch_ids=[]
        for value in data.branches:
            try:branch_ids.append(str(UUID(value)))
            except ValueError:pass
        query=query.where(or_(func.lower(c.branch).in_([x.lower() for x in data.branches]),c.specialization_id.in_(branch_ids),
            and_(c.branch.is_(None),c.specialization_id.is_(None)) if '__missing__' in data.branches else literal(False)))
    for values,col in [(data.study_years,c.study_year),(data.semesters,c.semester),(data.placement_status,c.placement_status),(data.student_status,c.status)]:
        if values: query=query.where(col.in_(values))
    for value,col,minimum in [(data.min_cgpa,c.cgpa,True),(data.max_cgpa,c.cgpa,False),(data.min_class10,c.class10_percentage,True),
        (data.min_class12,c.class12_percentage,True),(data.min_diploma,c.diploma_percentage,True),
        (data.backlogs_min,c.active_backlogs,True),(data.backlogs_max,c.active_backlogs,False),(data.min_completion,c.completion,True),(data.max_completion,c.completion,False)]:
        if value is not None: query=query.where(col>=value if minimum else col<=value)
    if data.backlog_state!='any':query=query.where(c.active_backlogs.is_(None) if data.backlog_state=='unknown' else c.active_backlogs==0 if data.backlog_state=='none' else c.active_backlogs>0)
    if data.backlog_history!='any':query=query.where(c.historical_backlogs.is_(None) if data.backlog_history=='unknown' else c.historical_backlogs==0 if data.backlog_history=='none' else c.historical_backlogs>0)
    if data.education_gap!='any':query=query.where(c.education_gap_months.is_(None) if data.education_gap=='unknown' else and_(~c.has_gap,c.education_gap_months==0) if data.education_gap=='none' else c.has_gap)
    if data.internship!='any':query=query.where(c.internship==(data.internship=='yes'))
    if data.relocation!='any':query=query.where(c.relocation.is_(None) if data.relocation=='unknown' else c.relocation==(data.relocation=='yes'))
    for value,col in [(data.documents,c.documents),(data.readiness,c.readiness)]:
        if value!='any':query=query.where(col==value)
    if data.cgpa_band!='any':query=query.where(band_conditions(c)[data.cgpa_band])
    for section,values,field in [('skills',data.skills,'name'),('certifications',data.certifications,'title')]:
        if values:
            model=REGISTRY[section]; col=func.lower(getattr(model,field)); folded=[v.casefold() for v in values]
            query=query.where(and_(*[relation(model,col==v) for v in folded]) if section=='skills' and data.skill_mode=='all' else relation(model,col.in_(folded)))
    prefs=REGISTRY['placement-preferences']
    if data.cities:
        addresses=REGISTRY['addresses']
        query=query.where(relation(addresses,addresses.address_type=='current',
            func.lower(func.trim(addresses.city)).in_([v.strip().lower() for v in data.cities])))
    for values,field in [(data.preferred_roles,prefs.preferred_roles),(data.preferred_locations,prefs.preferred_locations)]:
        if values:query=query.where(relation(prefs,or_(*[field.ilike('%'+v.replace('%','\\%').replace('_','\\_')+'%',escape='\\') for v in values])))
    return query

async def queries(session, actor, data):
    if session.bind.dialect.name=='postgresql':
        # Tenant sizes differ by four orders of magnitude in the same pool.
        # A generic prepared plan can turn indexed tenant queries into scans.
        await session.execute(text('SET LOCAL plan_cache_mode=force_custom_plan'))
    institution=await session.get(Institution,actor.institution_id)
    configured=str(data.rule_version_id) if data.rule_version_id else institution.config.get('directory_readiness_rule_version_id')
    if data.rule_version_id and 'companies.read' not in await permissions(session,actor):raise HTTPException(403,'Company eligibility access is required')
    if data.rule_version_id and not await session.scalar(select(EligibilityRule.id).join(RuleSet,RuleSet.id==EligibilityRule.rule_set_id).where(EligibilityRule.id==str(data.rule_version_id),EligibilityRule.institution_id==actor.institution_id,RuleSet.institution_id==actor.institution_id,RuleSet.archived_at.is_(None),EligibilityRule.draft.is_(False),EligibilityRule.job_role_id.is_not(None))):
        raise HTTPException(404,'Published eligibility rule unavailable')
    if configured:
        try:configured=str(UUID(str(configured)))
        except ValueError:raise HTTPException(422,'Institution readiness rule configuration is invalid')
    base=projection(actor.institution_id,session.bind.dialect.name,configured)
    if not await svc.is_officer(session,actor):
        confidential=[rule for rule in await svc.policies(session,actor) if rule.privacy=='confidential']
        if data.cities and any(rule.section=='addresses' and rule.field in {'city','address_type'} for rule in confidential):
            raise HTTPException(403,'Current city is confidential')
        if data.q and any(rule.section in {'contacts','skills'} and rule.field in {'value','name'} for rule in confidential):
            raise HTTPException(403,'Global search includes restricted fields; use authorized column filters')
        for section,values,field in [('skills',data.skills,'name'),('certifications',data.certifications,'title')]:
            if values and any(rule.section==section and rule.field==field for rule in confidential):raise HTTPException(403,'This filter field is confidential')
        if data.missing_fields and any(rule.section in set(data.missing_fields)|{'master','qualifications','semesters','degrees'} for rule in confidential):
            raise HTTPException(403,'Missing-data filters include restricted profile sections')
        private={rule.field for rule in confidential if rule.section in {'master','degrees','semesters','qualifications','contacts'}}
        aliases={'email':{'value','contact_type','privacy','college_email','personal_email'},'phone':{'value','contact_type','privacy','contact_number','mobile'},'name':{'first_name','middle_name','last_name','full_name'},'registration_number':{'university_registration_number'},'cgpa':{'degree_cgpa','cgpa'},'class10_percentage':{'percentage'},'class12_percentage':{'percentage'},'department':{'department_id'},'batch':{'academic_batch_id'},'skills':{'name','proficiency'}}
        blocked={key for key in FILTER_FIELDS if key in private or aliases.get(key,set())&private}
        if blocked:
            # Mask before filtering and aggregation, so charts/counts cannot leak it.
            base=base.with_only_columns(*[(literal('Restricted') if column.key=='name' else literal(None)).label(column.key) if column.key in blocked else column for column in base.selected_columns])
    query=filtered_query(base,data,actor.institution_id)
    from .academic_filters import internal_columns, compile_expression
    condition=await compile_expression(session,actor,data.academic_filters,internal_columns(query.selected_columns.id,actor.institution_id))
    if condition is not None:query=query.where(condition)
    return base,query

def ordered(query,data):
    b=query.subquery('directory_filtered') if hasattr(query,'subquery') else query.alias('directory_filtered'); col={'name':'name','cgpa':'cgpa','backlogs':'active_backlogs','completion':'completion','student_code':'student_code','created_at':'created_at'}[data.sort.lstrip('-')]
    ordering=[(b.c[item['field']].desc() if item['direction']=='desc' else b.c[item['field']].asc()).nullslast() for item in data.sorts]
    if not ordering:ordering=[(b.c[col].desc() if data.sort.startswith('-') else b.c[col]).nullslast()]
    return select(b).order_by(*ordering,b.c.id)

async def enrich(session, actor, rows):
    if not rows:return []
    ids=[row['id'] for row in rows]; skills=REGISTRY['skills']
    values=(await session.execute(select(skills.student_id,skills.name).where(*scoped(skills,actor.institution_id),skills.student_id.in_(ids)).order_by(skills.name))).all()
    by_id={id:[] for id in ids}
    for id,name in values:
        if name and name not in by_id[id]:by_id[id].append(name)
    if not await svc.is_officer(session,actor) and any(rule.section=='skills' and rule.field=='name' and rule.privacy=='confidential' for rule in await svc.policies(session,actor)):
        by_id={id:[] for id in ids}
    officer=await svc.is_officer(session,actor)
    rules=[] if officer else await svc.policies(session,actor)
    roles=set() if officer else await svc.role_names(session,actor)
    restricted=lambda section,field:any(r.section==section and r.field==field and (r.privacy=='confidential' or 'student' in roles and r.mask_for_student) for r in rules)
    preferences=REGISTRY['placement-preferences'];projects=REGISTRY['projects']
    linkedin={id:None for id in ids};project_rows={id:[] for id in ids};counts={id:0 for id in ids}
    if not restricted('placement-preferences','linkedin_url'):
        latest=select(preferences.student_id,preferences.linkedin_url,func.row_number().over(partition_by=preferences.student_id,order_by=[preferences.updated_at.desc(),preferences.id.desc()]).label('position')).where(*scoped(preferences,actor.institution_id),preferences.student_id.in_(ids)).subquery()
        for id,url in (await session.execute(select(latest.c.student_id,latest.c.linkedin_url).where(latest.c.position==1))).all():linkedin[id]=url
    fields=['title','description','technologies','contribution','repository_url','demo_url']
    visible=[field for field in fields if not restricted('projects',field)]
    if visible:
        ranked=select(projects.student_id,*[getattr(projects,field) for field in visible],func.row_number().over(partition_by=projects.student_id,order_by=[projects.updated_at.desc(),projects.id.desc()]).label('position'),func.count().over(partition_by=projects.student_id).label('total')).where(*scoped(projects,actor.institution_id),projects.student_id.in_(ids)).subquery()
        for record in (await session.execute(select(ranked).where(ranked.c.position<=3).order_by(ranked.c.student_id,ranked.c.position))).mappings():
            counts[record['student_id']]=record['total'];project_rows[record['student_id']].append({field:record[field] for field in visible})
    from .contact_summary import summaries
    contact_details=await summaries(session,actor,ids)
    hidden={'has_offer','relocation','has_gap'}
    return [{**{k:v for k,v in row.items() if k not in hidden},'skills':by_id[row['id']],**contact_details.get(row['id'],{}),
             'linkedin_url':linkedin[row['id']],'linkedin_restricted':restricted('placement-preferences','linkedin_url'),
             'projects':project_rows[row['id']],'project_count':counts[row['id']] if visible else None,
             'project_restricted_fields':[field for field in fields if field not in visible]} for row in rows]

@router.post('/query')
async def directory(data:DirectoryQuery,actor=Depends(require('students.read')),session=Depends(db)):
    base,query=await queries(session,actor,data)
    postgres=session.bind.dialect.name=='postgresql'
    deferred={}
    if postgres:
        needed={item['field'] for item in getattr(data,'sorts',[])}
        needed.update(data.missing_fields)
        needed.add({'backlogs':'active_backlogs'}.get(data.sort.lstrip('-'),data.sort.lstrip('-')))
        def filter_fields(node):
            if isinstance(node,dict):
                if node.get('field'):needed.add(node['field'])
                for value in node.values():filter_fields(value)
            elif isinstance(node,list):
                for value in node:filter_fields(value)
        filter_fields(getattr(data,'filters',{}))
        for flag,fields in [(data.min_class10 is not None,['class10_percentage']),(data.min_class12 is not None,['class12_percentage']),
            (data.min_diploma is not None,['diploma_percentage']),(data.min_completion is not None or data.max_completion is not None,['completion']),
            (data.documents!='any' or data.view=='analytics',['documents']),(data.relocation!='any',['relocation']),
            (data.education_gap!='any',['education_gap_months','has_gap']),(data.internship!='any',['internship'])]:
            if flag:needed.update(fields)
        row_only={'email','phone','class10_percentage','class12_percentage','diploma_percentage','completion','documents','relocation','education_gap_months','has_gap','internship','application_count','interview_count','offer_count'}-needed
        deferred={column.key:column for column in base.selected_columns if column.key in row_only}
        base=base.with_only_columns(*[literal(None).label(column.key) if column.key in deferred else column for column in base.selected_columns])
        # Share the academic/readiness CTEs across summaries and page results,
        # while allowing PostgreSQL to prune row-only expressions in counts.
        base=base.cte('directory_base_shared').prefix_with('NOT MATERIALIZED')
        query=filtered_query(base,data,actor.institution_id)
        from .academic_filters import internal_columns, compile_expression
        condition=await compile_expression(session,actor,data.academic_filters,internal_columns(query.selected_columns.id,actor.institution_id))
        if condition is not None:query=query.where(condition)
        query=query.cte('directory_matches').prefix_with('MATERIALIZED')
        all_rows=base;matches=query
    else:
        all_rows=base.subquery('directory_overall');matches=query.subquery('directory_matches')
    overall_query=select(func.count().label('total'),
        func.coalesce(func.sum(case((all_rows.c.status=='active',1),else_=0)),0).label('active'),
        func.count(func.distinct(all_rows.c.department_id)).label('departments'),
        func.count(func.distinct(all_rows.c.batch_id)).label('batches'),
        func.coalesce(func.sum(case((all_rows.c.readiness=='ready',1),else_=0)),0).label('ready'),
        func.coalesce(func.sum(case((all_rows.c.active_backlogs>0,1),else_=0)),0).label('backlogs'),
        func.coalesce(func.sum(case((all_rows.c.has_offer,1),else_=0)),0).label('placed'))
    aggregate_query=select(func.count().label('total'),
        func.coalesce(func.sum(case((matches.c.status=='active',1),else_=0)),0).label('active'),
        func.coalesce(func.sum(case((matches.c.active_backlogs>0,1),else_=0)),0).label('with_backlogs'),
        func.coalesce(func.sum(case((or_(matches.c.cgpa.is_(None),matches.c.active_backlogs.is_(None)),1),else_=0)),0).label('incomplete'),
        func.coalesce(func.sum(case((matches.c.has_offer,1),else_=0)),0).label('placed'),
        *[func.coalesce(func.sum(case((condition,1),else_=0)),0).label('cgpa_'+key) for key,condition in band_conditions(matches.c).items()],
        *[func.coalesce(func.sum(case((matches.c.readiness==state,1),else_=0)),0).label(state) for state in ['ready','not_ready','unknown']])
    skills=REGISTRY['skills']
    top_query=select(func.min(skills.name).label('name'),func.count(func.distinct(skills.student_id)).label('count')).join(
        matches,matches.c.id==skills.student_id).where(*scoped(skills,actor.institution_id),skills.name.is_not(None)).group_by(func.lower(skills.name)).order_by(
        func.count(func.distinct(skills.student_id)).desc(),func.lower(skills.name)).limit(5)
    page_query=ordered(query,data).offset((data.page-1)*data.size).limit(data.size)
    breakdown_queries={}
    for field in (['department_id','batch_id','placement_status','documents'] if data.view=='analytics' else []):
        label={'department_id':'department','batch_id':'batch'}.get(field,field)
        breakdown_queries[field]=select(matches.c[field].label('key'),func.min(matches.c[label]).label('label'),func.count().label('count')).group_by(matches.c[field]).order_by(func.count().desc()).limit(100)
    if postgres:
        def json_row(statement,name):
            table=statement.subquery(name)
            return select(func.row_to_json(table.table_valued())).select_from(table).scalar_subquery()
        def json_rows(statement,name):
            table=statement.subquery(name)
            return select(func.json_agg(func.row_to_json(table.table_valued()))).select_from(table).scalar_subquery()
        payload=(await session.execute(select(json_row(overall_query,'overall_stats').label('overall'),json_row(aggregate_query,'filtered_stats').label('metrics'),
            json_rows(top_query,'top_skills').label('skills'),json_rows(page_query,'result_page').label('items'),
            *[json_rows(statement,'chart_'+field).label('chart_'+field) for field,statement in breakdown_queries.items()]))).mappings().one()
        overall=payload['overall'];aggregates=payload['metrics'];top=payload['skills'] or [];rows=payload['items'] or []
        breakdowns={field:payload['chart_'+field] or [] for field in breakdown_queries}
    else:
        overall=dict((await session.execute(overall_query)).mappings().one())
        aggregates=dict((await session.execute(aggregate_query)).mappings().one())
        top=[dict(r) for r in (await session.execute(top_query)).mappings().all()]
        rows=(await session.execute(page_query)).mappings().all()
        breakdowns={field:[dict(r) for r in (await session.execute(statement)).mappings().all()] for field,statement in breakdown_queries.items()}
    if postgres and rows and deferred:
        values=(await session.execute(select(Student.id.label('id'),*deferred.values()).select_from(Student).where(
            Student.institution_id==actor.institution_id,Student.id.in_([row['id'] for row in rows])))).mappings().all()
        by_id={row['id']:row for row in values};rows=[{**row,**by_id.get(row['id'],{})} for row in rows]
    return {'overall':overall,'summary':{key:aggregates[key] for key in ['total','active','with_backlogs','incomplete','placed','ready']},'total':aggregates['total'],'page':data.page,'size':data.size,'items':await enrich(session,actor,rows),
        'insights':{'breakdowns':breakdowns,'cgpa':[{'key':key,'count':aggregates['cgpa_'+key]} for key in band_conditions(matches.c)],
            'readiness':{key:aggregates[key] for key in ['ready','not_ready','unknown']},'skills':top},
        'definitions':{'readiness':READINESS,'completion':COMPLETION,'placed':'Overall placed = students with released, viewed, accepted or joined offers, as in placement reports.','backlogs':'Subject-level latest resolved attempts for the latest degree; incomplete results are unknown.'}}

@router.get('/options')
async def options(actor=Depends(require('students.read')),session=Depends(db)):
    result={}
    hidden=set() if await svc.is_officer(session,actor) else {(rule.section,rule.field) for rule in await svc.policies(session,actor) if rule.privacy=='confidential'}
    for key,model,column in [('skills',REGISTRY['skills'],'name'),('certifications',REGISTRY['certifications'],'title'),('branches',Student,'branch'),
        ('preferred_roles',REGISTRY['placement-preferences'],'preferred_roles'),('preferred_locations',REGISTRY['placement-preferences'],'preferred_locations'),
        ('cities',REGISTRY['addresses'],'city')]:
        section='addresses' if key=='cities' else 'placement-preferences' if key.startswith('preferred') else key
        if (section,column) in hidden or (key=='cities' and ('addresses','address_type') in hidden):result[key]=[];continue
        col=getattr(model,column)
        values=(await session.scalars(select(col).where(*scoped(model,actor.institution_id),col.is_not(None),col!='',
            *([model.address_type=='current'] if key=='cities' else [])).distinct().order_by(col).limit(500))).all()
        result[key]=sorted(set(item.strip() for value in values for item in (value.split(',') if key.startswith('preferred') else [value]) if item.strip()))[:500]
    result['graduation_years']=list((await session.scalars(select(Student.expected_graduation_year).where(*scoped(Student,actor.institution_id),Student.expected_graduation_year.is_not(None)).distinct().order_by(Student.expected_graduation_year))).all())
    result['options_limit']=500
    if 'companies.read' not in await permissions(session,actor):result['eligibility_rules']=[];return result
    from .placement_models import Drive,JobRole
    from ..models import Company
    rules=(await session.execute(select(EligibilityRule.id,Company.name,Drive.title,JobRole.title,EligibilityRule.version).join(JobRole,JobRole.id==EligibilityRule.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).where(EligibilityRule.institution_id==actor.institution_id,JobRole.institution_id==actor.institution_id,Drive.institution_id==actor.institution_id,Company.institution_id==actor.institution_id,EligibilityRule.draft.is_(False)).order_by(Company.name,EligibilityRule.version.desc()).limit(500))).all()
    result['eligibility_rules']=[{'id':id,'label':f'{company} · {drive} · {role} · v{version}'} for id,company,drive,role,version in rules]
    return result

class BoardQuery(DirectoryQuery):
    drive_id: UUID
    job_role_id: UUID | None = None

@router.post('/board')
async def recruitment_board(data:BoardQuery,actor=Depends(require('students.read')),session=Depends(db)):
    """Bounded cards and SQL counts over the same filtered directory cohort.

    This is a read model only. Moves use lifecycle/application status services;
    offer release and joining cannot be manufactured by moving a card.
    """
    from .placement_models import Drive, JobRole
    from ..lifecycle.service import APPLICATION_TRANSITIONS
    drive=await session.scalar(select(Drive).where(Drive.id==str(data.drive_id),Drive.institution_id==actor.institution_id))
    if not drive:raise HTTPException(404,'Recruitment drive unavailable')
    if data.job_role_id and not await session.scalar(select(JobRole.id).where(JobRole.id==str(data.job_role_id),JobRole.drive_id==drive.id,JobRole.institution_id==actor.institution_id)):
        raise HTTPException(404,'Job role unavailable for this drive')
    _,query=await queries(session,actor,data)
    cohort=query.subquery('board_cohort')
    offered=select(Offer.id).where(Offer.institution_id==actor.institution_id,Offer.application_id==Application.id,Offer.status.in_(['released','viewed','accepted','joined'])).exists()
    joined=select(Offer.id).where(Offer.institution_id==actor.institution_id,Offer.application_id==Application.id,Offer.status=='joined').exists()
    stage=case((joined,'placed'),(offered,'offer_released'),(Application.status=='selected','selected'),
        (Application.status.in_(['interview_scheduled','interviewing','interviewed']),'interview_scheduled'),
        (Application.status.in_(['shortlisted','assessment_scheduled','assessment_completed']),'shortlisted'),else_='applied')
    applications=select(cohort.c.id.label('student_id'),cohort.c.name,cohort.c.roll_number,cohort.c.email,cohort.c.phone,Application.id.label('application_id'),Application.status,Application.record_version,stage.label('stage')).join(
        Application,and_(Application.student_id==cohort.c.id,Application.institution_id==actor.institution_id)).join(
        JobRole,and_(JobRole.id==Application.job_role_id,JobRole.institution_id==actor.institution_id,JobRole.drive_id==drive.id)).where(Application.status.not_in(['withdrawn','rejected']),JobRole.id==str(data.job_role_id) if data.job_role_id else literal(True)).subquery('board_applications')
    counts=dict((await session.execute(select(applications.c.stage,func.count()).group_by(applications.c.stage))).all())
    columns=[]
    applied=select(Application.id).join(JobRole,JobRole.id==Application.job_role_id).where(Application.institution_id==actor.institution_id,Application.student_id==cohort.c.id,JobRole.drive_id==drive.id,JobRole.id==str(data.job_role_id) if data.job_role_id else literal(True)).exists()
    not_applied=select(cohort.c.id.label('student_id'),cohort.c.name,cohort.c.roll_number,cohort.c.email,cohort.c.phone).where(~applied)
    pending_count=await session.scalar(select(func.count()).select_from(not_applied.subquery()))
    pending=(await session.execute(not_applied.order_by(cohort.c.name,cohort.c.id).limit(25))).mappings().all()
    columns.append({'title':'Not applied','target':None,'total':pending_count,'items':[{**dict(r),'allowed_transitions':[]} for r in pending]})
    for key,title in [('applied','Applied'),('shortlisted','Shortlisted'),('interview_scheduled','Interview scheduled'),('selected','Selected'),('offer_released','Offer released'),('placed','Placed')]:
        rows=(await session.execute(select(applications).where(applications.c.stage==key).order_by(applications.c.name,applications.c.application_id).limit(25))).mappings().all()
        columns.append({'title':title,'target':{'applied':'under_review','shortlisted':'shortlisted','interview_scheduled':'interview_scheduled','selected':'selected'}.get(key),'total':counts.get(key,0),
            'items':[{**dict(r),'allowed_transitions':sorted(APPLICATION_TRANSITIONS.get(r['status'],set()))} for r in rows]})
    return {'drive_id':drive.id,'columns':columns,'definition':'Counts are applications in the filtered cohort; a student may apply to multiple roles. Rejected and withdrawn applications are excluded. Placed requires a joined offer.'}

@router.post('/snapshots',status_code=201)
async def snapshot(data:DirectoryQuery,actor=Depends(require('students.read')),session=Depends(db)):
    _,query=await queries(session,actor,data)
    b=query.subquery(); ids=list((await session.scalars(select(b.c.id).order_by(b.c.id).limit(MAX_SELECTION+1))).all())
    if len(ids)>MAX_SELECTION:raise HTTPException(422,'All-matching selection is limited to 20,000 students; narrow the filters')
    if not ids:raise HTTPException(422,'No matching students to select')
    token=GridToken(institution_id=actor.institution_id,user_id=actor.id,module=MODULE,kind='selection',
        payload={'ids':ids,'state':data.model_dump(mode='json')},fingerprint=hashlib.sha256(json.dumps(ids).encode()).hexdigest(),expires_at=now()+timedelta(minutes=30),used=False)
    session.add(token);await session.commit()
    return {'id':token.id,'count':len(ids),'expires_at':token.expires_at,'definition':'Frozen membership. Only this user may use it. Current access is rechecked for every action.'}

async def resolve(session,actor,selection,limit):
    if selection.snapshot_id:
        token=await session.scalar(select(GridToken).where(GridToken.id==str(selection.snapshot_id),GridToken.user_id==actor.id,
            GridToken.institution_id==actor.institution_id,GridToken.module==MODULE,GridToken.kind=='selection',GridToken.expires_at>now()))
        if not token:raise HTTPException(404,'Selection expired or unavailable; select the results again')
        excluded=set(map(str,selection.excluded_ids));ids=[id for id in token.payload['ids'] if id not in excluded]
    else:ids=list(dict.fromkeys(map(str,selection.student_ids)))
    if not ids or len(ids)>limit:raise HTTPException(422,f'Select 1–{limit} students for this action')
    allowed=set((await session.scalars(select(Student.id).where(Student.id.in_(ids),Student.institution_id==actor.institution_id,Student.archived_at.is_(None),Student.status!='archived'))).all())
    if set(ids)!=allowed:raise HTTPException(404,'Some selected students are no longer available in this institution')
    return ids

@router.post('/compare')
async def compare(selection:Selection,actor=Depends(require('students.read')),session=Depends(db)):
    ids=await resolve(session,actor,selection,6)
    if len(ids)<2:raise HTTPException(422,'Select 2–6 students to compare')
    base,_=await queries(session,actor,DirectoryQuery());b=base.subquery()
    rows=(await session.execute(select(b).where(b.c.id.in_(ids)).order_by(b.c.name))).mappings().all()
    result=await enrich(session,actor,rows);indexed={r['id']:r for r in result}
    # Deliberately narrow whitelist; identity and family data never enter comparison.
    fields={'qualifications':['qualification_type','institution_name','percentage','cgpa','cgpa_scale','passing_year','verification'],
        'semesters':['number','sgpa','cgpa','percentage','total_credits','earned_credits','result_status'],
        'skills':['name','proficiency','verification'],'certifications':['title','issuer','verification'],
        'projects':['title','technologies','contribution'],'internships':['employer','position','start_date','end_date'],
        'placement-preferences':['preferred_roles','preferred_locations','relocation_willing','work_arrangement']}
    for section,keys in fields.items():
        model=REGISTRY[section]
        for record in result:record[section]=[]
        records=(await session.execute(select(model.student_id,*[getattr(model,key) for key in keys]).where(*scoped(model,actor.institution_id),model.student_id.in_(ids)).order_by(model.created_at))).all()
        for record in records:indexed[record[0]][section].append(dict(zip(keys,record[1:])))
    subjects=(await session.execute(select(Subject.student_id,Subject.id,Subject.subject_code,Subject.subject_name,Semester.number).join(
        Semester,Semester.id==Subject.semester_id).where(*scoped(Subject,actor.institution_id),*scoped(Semester,actor.institution_id),Subject.student_id.in_(ids)))).all()
    attempts=(await session.execute(select(Attempt.subject_id,Attempt.attempt_number,Attempt.exam_date,Attempt.result_status,Attempt.internal_marks,Attempt.external_marks,Attempt.grade).where(
        *scoped(Attempt,actor.institution_id),Attempt.student_id.in_(ids)).order_by(Attempt.attempt_number))).all()
    by_subject={}
    for row in attempts:by_subject.setdefault(row[0],[]).append(dict(zip(['attempt','exam_date','result','internal_marks','external_marks','grade'],row[1:])))
    for item in result:item['backlog_history']=[]
    for owner,id,code,name,number in subjects:
        history=by_subject.get(id,[])
        if any(a['result'] in {'failed','absent'} for a in history):
            resolved=[a for a in history if a['result'] in {'failed','absent','passed'}]
            indexed[owner]['backlog_history'].append({'semester':number,'subject_code':code,'subject':name,'attempts':history,
                'status':'cleared' if resolved and resolved[-1]['result']=='passed' else 'active',
                'clearance_date':resolved[-1]['exam_date'] if resolved and resolved[-1]['result']=='passed' else None})
    return {'items':result,'definitions':{'readiness':READINESS,'completion':COMPLETION}}

@router.post('/export')
async def export(selection:DirectoryExport,request:Request,actor=Depends(require('reports.read')),session=Depends(db)):
    if 'students.read' not in await permissions(session,actor):raise HTTPException(403,'Staff directory access is required')
    ids=await resolve(session,actor,selection,20000)
    if selection.full_profile:
        if selection.format != 'xlsx': raise HTTPException(422, 'Full Student 360 exports use Excel with separate sheets')
        if not ids: raise HTTPException(422, 'Select at least one student')
        from .exchange import export as profile_export
        return await profile_export({'student_ids': ids, 'full_profile': True, 'format': 'xlsx'},request,actor,session)
    from ..operations.export_authorization import authorize
    await authorize(session,actor,[{'cgpa':'degree_cgpa','email':'college_email','phone':'contact_number'}.get(key,key) for key in selection.columns])
    base,_=await queries(session,actor,DirectoryQuery());b=base.subquery()
    rows=(await session.execute(select(b).where(b.c.id.in_(ids)).order_by(b.c.name,b.c.id))).mappings().all()
    rows=await enrich(session,actor,rows)
    if CONTACT_EXPORT_FIELDS & set(selection.columns):
        contacts=REGISTRY['contacts']
        records=(await session.scalars(select(contacts).where(*scoped(contacts,actor.institution_id),
            contacts.student_id.in_(ids),contacts.contact_type.in_(['email','phone']))
            .order_by(contacts.is_primary.desc().nullslast(),contacts.updated_at.desc(),contacts.id))).all()
        chosen={}
        for contact in records:chosen.setdefault((contact.student_id,contact.contact_type),contact.value)
        rows=[{**row,**{key:chosen.get((row['id'],key)) for key in CONTACT_EXPORT_FIELDS}} for row in rows]
    columns=selection.columns
    output=io.StringIO();writer=csv.writer(output);writer.writerow(columns)
    def safe(value):
        text='' if value is None else ', '.join(value) if isinstance(value,list) else str(value)
        return "'"+text if text.lstrip().startswith(('=','+','-','@','\t','\r','\n')) else text
    for row in rows:writer.writerow([safe(row.get(key)) for key in columns])
    session.add(Audit(institution_id=actor.institution_id,actor_id=actor.id,action='directory.export',entity='students',entity_id=str(__import__('uuid').uuid4()),
        correlation_id=request.state.correlation_id,summary={'count':len(rows),'fields':columns,'format':selection.format,'selection':str(selection.snapshot_id) if selection.snapshot_id else 'explicit'}))
    await session.commit()
    if selection.format=='xlsx':
        from openpyxl import Workbook
        workbook=Workbook(write_only=True);sheet=workbook.create_sheet('Students');sheet.append(columns)
        for row in rows:sheet.append([float(row[key]) if isinstance(row.get(key),Decimal) else row[key] if isinstance(row.get(key),(int,float)) else safe(row.get(key)) for key in columns])
        binary=io.BytesIO();workbook.save(binary)
        return await storage_generated(StreamingResponse(iter([binary.getvalue()]),media_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',headers={'Content-Disposition':'attachment; filename="career-hub-students.xlsx"','X-Export-Count':str(len(rows))}), actor, 'exports')
    return await storage_generated(StreamingResponse(iter([output.getvalue().encode('utf-8-sig')]),media_type='text/csv',headers={'Content-Disposition':'attachment; filename="career-hub-students.csv"','X-Export-Count':str(len(rows))}), actor, 'exports')

@router.post('/shortlist')
async def shortlist(data:DirectoryShortlist,request:Request,actor=Depends(require('companies.write')),session=Depends(db)):
    if 'students.read' not in await permissions(session,actor):raise HTTPException(403,'Staff directory access is required')
    ids=await resolve(session,actor,data.selection,2000)
    from ..operations.selection import add_members, Members
    return await add_members(data.shortlist_id,Members(expected_version=data.expected_version,student_ids=ids,override_reason=data.override_reason),request,actor,session)

@router.get('/saved-searches')
async def saved_searches(actor=Depends(require('students.read')),session=Depends(db)):
    rows=(await session.scalars(select(GridView).where(GridView.institution_id==actor.institution_id,or_(GridView.user_id==actor.id,GridView.shared.is_(True)),GridView.module==MODULE).order_by(GridView.updated_at.desc()).limit(100))).all()
    return {'items':[{'id':r.id,'name':r.name,'state':r.layout,'shared':r.shared,'owned':r.user_id==actor.id} for r in rows]}

@router.post('/saved-searches',status_code=201)
async def save_search(data:SavedInput,actor=Depends(require('students.read')),session=Depends(db)):
    from sqlalchemy.exc import IntegrityError
    if data.shared and 'admin.write' not in await permissions(session,actor):raise HTTPException(403,'Only officers may share institution views')
    count=await session.scalar(select(func.count()).select_from(GridView).where(GridView.user_id==actor.id,GridView.institution_id==actor.institution_id,GridView.module==MODULE))
    if count>=100:raise HTTPException(422,'Keep up to 100 saved searches')
    row=GridView(institution_id=actor.institution_id,user_id=actor.id,module=MODULE,name=data.name,shared=data.shared,layout=data.state.model_dump(mode='json'),record_version=1)
    session.add(row)
    try:await session.commit()
    except IntegrityError:
        await session.rollback();raise HTTPException(409,'A saved search with this name already exists')
    return {'id':row.id,'name':row.name,'state':row.layout}

async def own_search(session,actor,id):
    row=await session.scalar(select(GridView).where(GridView.id==str(id),GridView.institution_id==actor.institution_id,GridView.user_id==actor.id,GridView.module==MODULE))
    if not row:raise HTTPException(404,'Saved search unavailable')
    return row

@router.patch('/saved-searches/{id}')
async def rename_search(id:UUID,data:RenameInput,actor=Depends(require('students.read')),session=Depends(db)):
    from sqlalchemy.exc import IntegrityError
    row=await own_search(session,actor,id);row.name=data.name
    try:await session.commit()
    except IntegrityError:
        await session.rollback();raise HTTPException(409,'That saved search name is already used')
    return {'id':row.id,'name':row.name}

@router.delete('/saved-searches/{id}')
async def delete_search(id:UUID,actor=Depends(require('students.read')),session=Depends(db)):
    row=await own_search(session,actor,id);await session.delete(row);await session.commit();return {'deleted':True}

class VerificationReview(Strict):
    section: str = Field(pattern=r'^(master|qualifications|degrees|semesters|attempts|skills|certifications)$')
    selection: Selection

class VerificationConfirm(Strict):
    record_ids: list[UUID] = Field(min_length=1,max_length=200)

@router.post('/verification/preview')
async def verification_preview(data:VerificationReview,actor=Depends(require('admin.write')),session=Depends(db)):
    if 'students.read' not in await permissions(session,actor):raise HTTPException(403,'Staff directory access required')
    ids=await resolve(session,actor,data.selection,50)
    model=Student if data.section=='master' else REGISTRY[data.section]
    owner=model.id if data.section=='master' else model.student_id
    status=model.profile_verification_status if data.section=='master' else model.verification
    rows=(await session.scalars(select(model).where(*scoped(model,actor.institution_id),owner.in_(ids),func.coalesce(status,'pending')!='verified').order_by(owner,model.id).limit(201))).all()
    if len(rows)>200:raise HTTPException(422,'Review at most 200 records; narrow the student selection')
    names=dict((await session.execute(select(Student.id,Student.full_name).where(Student.id.in_(ids),Student.institution_id==actor.institution_id))).all())
    fields={'subject_code','subject_name','credits','maximum_internal_marks','maximum_external_marks','attempt_number','exam_date','internal_marks','external_marks','grade','grade_points','full_name','roll_number','registration_number','university','qualification_type','institution_name','board_or_university','passing_year','percentage','cgpa','sgpa','number','academic_year','result_status','total_credits','earned_credits','name','title','issuer','proficiency','assessment_score'}
    records=[{'id':row.id,'student_id':row.id if data.section=='master' else row.student_id,'expected_version':row.record_version or 1} for row in rows]
    token=GridToken(institution_id=actor.institution_id,user_id=actor.id,module=MODULE,kind='verification_review',payload={'section':data.section,'records':records},fingerprint=hashlib.sha256(json.dumps(records,sort_keys=True).encode()).hexdigest(),expires_at=now()+timedelta(minutes=5),used=False)
    session.add(token);await session.commit()
    return {'token':token.id,'items':[{**record,'student_name':names[record['student_id']],'values':{key:value for key,value in svc.raw(row).items() if key in fields}} for record,row in zip(records,rows)],'count':len(rows)}

@router.post('/verification/{id}/confirm')
async def verification_confirm(id:UUID,data:VerificationConfirm,request:Request,actor=Depends(require('admin.write')),session=Depends(db)):
    if 'students.read' not in await permissions(session,actor):raise HTTPException(403,'Staff directory access required')
    token=await session.scalar(select(GridToken).where(GridToken.id==str(id),GridToken.institution_id==actor.institution_id,GridToken.user_id==actor.id,GridToken.module==MODULE,GridToken.kind=='verification_review',GridToken.expires_at>now()).with_for_update())
    if not token:raise HTTPException(404,'Verification review expired or unavailable')
    selected=sorted(set(map(str,data.record_ids)))
    if token.used:
        if token.payload.get('confirmed_ids')!=selected:raise HTTPException(409,'This review was already confirmed with a different selection')
        return {'verified':len(selected),'already_committed':True}
    expected={record['id']:record for record in token.payload['records']}
    if set(selected)-set(expected):raise HTTPException(422,'Select only records included in this review')
    await resolve(session,actor,Selection(student_ids=list({expected[id]['student_id'] for id in selected})),50)
    section=token.payload['section'];model=Student if section=='master' else REGISTRY[section]
    for record_id in selected:
        row=await svc.get(session,model,record_id,actor,True)
        if (row.id if section=='master' else row.student_id)!=expected[record_id]['student_id']:raise HTTPException(409,'Record ownership changed; review it again')
        await svc.verify_reviewed_record(session,actor,row,section,expected[record_id]['expected_version'],request)
    token.payload={**token.payload,'confirmed_ids':selected};token.used=True
    await session.commit()
    return {'verified':len(selected),'already_committed':False}


@router.post('/count')
async def directory_count(data:DirectoryQuery,actor=Depends(require('students.read')),session=Depends(db)):
    _,query=await queries(session,actor,data)
    return {'total':await session.scalar(select(func.count()).select_from(query.subquery()))}

@router.get('/work-queues')
async def work_queues(actor=Depends(require('students.read')),session=Depends(db)):
    presets={
        'unplaced':{'placement_status':['eligible','not_assessed','not_ready','shortlisted','interview','offered']},
        'missing_documents':{'documents':'missing'},
        'verification':{'needs_verification':True},
        'incomplete':{'max_completion':99},
    }
    counts={}
    for key,values in presets.items():
        _,query=await queries(session,actor,DirectoryQuery(**values))
        counts[key]=await session.scalar(select(func.count()).select_from(query.subquery()))
    return {'counts':counts}

@router.post('/selection-review')
async def selection_review(data:Selection,page:int=1,actor=Depends(require('students.read')),session=Depends(db)):
    if page<1:raise HTTPException(422,'Page must be positive')
    ids=await resolve(session,actor,data,MAX_SELECTION)
    base,_=await queries(session,actor,DirectoryQuery())
    page_ids=sorted(ids)[(page-1)*50:page*50]
    rows=(await session.execute(base.where(Student.id.in_(page_ids)))).mappings().all() if page_ids else []
    return {'total':len(ids),'items':await enrich(session,actor,rows)}


@router.get('/eligibility-explanation/{student_id}')
async def eligibility_explanation(student_id:UUID,rule_id:UUID,actor=Depends(require('students.read')),session=Depends(db)):
    if 'companies.read' not in await permissions(session,actor):raise HTTPException(403,'Company eligibility access required')
    await svc.get(session,Student,str(student_id),actor)
    await queries(session,actor,DirectoryQuery(rule_version_id=rule_id))
    evaluation=await session.scalar(select(Evaluation).where(Evaluation.institution_id==actor.institution_id,Evaluation.student_id==str(student_id),Evaluation.rule_id==str(rule_id)).order_by(Evaluation.evaluated_at.desc(),Evaluation.id).limit(1))
    if not evaluation:return {'outcome':'not_assessed','reasons':['No assessment recorded for this rule. Run eligibility evaluation from the company hiring drive.']}
    if not await svc.is_officer(session,actor) and any(rule.privacy=='confidential' for rule in await svc.policies(session,actor)):
        return {'outcome':evaluation.outcome,'reasons':['Detailed assessment reasons are restricted by the current profile privacy policy.'],'evaluated_at':evaluation.evaluated_at}
    return {'outcome':evaluation.outcome,'reasons':evaluation.reasons,'evaluated_at':evaluation.evaluated_at,'student_record_version':evaluation.student_record_version}


def export_job_public(job):
    return {'id':job.id,'created_at':job.created_at,'expires_at':job.expires_at,**{key:value for key,value in job.payload.items() if key not in {'selection','content','storage_key'}}}

async def prepare_export_job(engine,job_id,actor_id,correlation_id):
    import base64
    from sqlalchemy.ext.asyncio import async_sessionmaker
    from types import SimpleNamespace
    from ..storage.sessions import BusinessSession
    async with async_sessionmaker(engine,class_=BusinessSession,expire_on_commit=False)() as session:
        job=await session.get(GridToken,job_id)
        if not job:return
        try:
            actor=await session.get(User,actor_id)
            if not actor or not {'reports.read','students.read'}<=await permissions(session,actor):raise HTTPException(403,'Export access changed')
            spec=DirectoryExport(**job.payload['selection'])
            response=await export(spec,SimpleNamespace(state=SimpleNamespace(correlation_id=correlation_id)),actor,session)
            job.payload={**job.payload,'status':'ready','storage_key':'cf:'+response.headers['X-File-ID'],'mime':response.media_type}
            from ..storage.service import bind
            bind(session,job.payload['storage_key'],'exports','grid_tokens',job.id,actor.id,actor.institution_id)

        except Exception as error:
            await session.rollback()
            job=await session.get(GridToken,job_id)
            job.payload={**job.payload,'status':'failed','error':str(error.detail) if isinstance(error,HTTPException) else 'Export could not finish. Retry with a smaller selection.'}
        await session.commit()

@router.post('/export-jobs',status_code=202)
async def create_export_job(data:DirectoryExport,background:BackgroundTasks,request:Request,actor=Depends(require('reports.read')),session=Depends(db)):
    access=await permissions(session,actor)
    if 'students.read' not in access:raise HTTPException(403,'Staff directory access required')
    if (data.full_profile or set(data.columns)&CONTACT_EXPORT_FIELDS) and not await svc.is_officer(session,actor):raise HTTPException(403,'Contact and full-profile exports require officer permission')
    await resolve(session,actor,data,1000 if data.full_profile else MAX_SELECTION)
    jobs=(await session.scalars(select(GridToken).where(GridToken.institution_id==actor.institution_id,GridToken.user_id==actor.id,GridToken.kind=='export_job').order_by(GridToken.created_at.desc()))).all()
    if sum(job.payload.get('status')=='preparing' and job.expires_at.replace(tzinfo=__import__('datetime').timezone.utc)>now() for job in jobs)>=2:raise HTTPException(409,'Wait for an existing export to finish')
    for old in jobs[9:]:await session.delete(old)
    job=GridToken(institution_id=actor.institution_id,user_id=actor.id,module=MODULE,kind='export_job',payload={'status':'preparing','filename':'students-'+now().strftime('%Y%m%d-%H%M%S')+'.'+data.format,'selection':data.model_dump(mode='json')},fingerprint=hashlib.sha256(data.model_dump_json().encode()).hexdigest(),expires_at=now()+timedelta(hours=24))
    session.add(job);await session.commit()
    background.add_task(prepare_export_job,session.bind,job.id,actor.id,request.state.correlation_id)
    return export_job_public(job)

@router.get('/export-jobs')
async def export_jobs(actor=Depends(require('reports.read')),session=Depends(db)):
    if 'students.read' not in await permissions(session,actor):raise HTTPException(403,'Staff directory access required')
    rows=(await session.scalars(select(GridToken).where(GridToken.institution_id==actor.institution_id,GridToken.user_id==actor.id,GridToken.kind=='export_job',GridToken.expires_at>now()).order_by(GridToken.created_at.desc()).limit(10))).all()
    return {'items':[export_job_public(job) for job in rows]}

@router.get('/export-jobs/{id}/download')
async def download_export_job(id:UUID,actor=Depends(require('reports.read')),session=Depends(db)):
    import base64
    if 'students.read' not in await permissions(session,actor):raise HTTPException(403,'Staff directory access required')
    job=await session.scalar(select(GridToken).where(GridToken.id==str(id),GridToken.institution_id==actor.institution_id,GridToken.user_id==actor.id,GridToken.kind=='export_job',GridToken.expires_at>now()))
    if not job:raise HTTPException(404,'Export expired or unavailable')
    if job.payload['status']!='ready':raise HTTPException(409,'Export is not ready')
    spec=DirectoryExport(**job.payload['selection'])
    await resolve(session,actor,spec,MAX_SELECTION)
    if (spec.full_profile or set(spec.columns)&CONTACT_EXPORT_FIELDS) and not await svc.is_officer(session,actor):raise HTTPException(403,'Export permissions changed')
    # Revalidate privacy policies at download time as well as generation time.
    if spec.full_profile:
        if not await svc.is_officer(session,actor):raise HTTPException(403,'Full profiles require officer permission')
    else:
        base,_=await queries(session,actor,DirectoryQuery())
        if not await svc.is_officer(session,actor):
            private=await svc.policies(session,actor)
            if any(rule.privacy=='confidential' for rule in private):
                raise HTTPException(409,'Privacy policies may have changed; create a fresh export')
    if job.payload.get('storage_key'):
        from ..storage.service import file_response
        return await file_response(job.payload['storage_key'],actor.institution_id,job.payload['filename'],job.payload['mime'])
    return StreamingResponse(iter([base64.b64decode(job.payload['content'])]),media_type=job.payload['mime'],headers={'Content-Disposition':'attachment; filename="'+job.payload['filename']+'"'})

