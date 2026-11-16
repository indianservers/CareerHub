"""Whitelisted SQL projections. Hidden UI columns never confer data access."""
from dataclasses import dataclass,field
from sqlalchemy import select,func,and_,cast,String,literal,case,exists,Numeric
from ..models import Student,Company,Department,Batch,User,Audit,SECTION_MODELS
from ..student360.models import AcademicSummary,Semester,Attempt,Subject,Degree,GradingScheme
from ..student360.placement_models import Application,Interview,Attendance,Offer,JobRole,Drive,Assessment,Evaluation
from ..operations.models import HR,JobOpening,Shortlist,CRMFollowUp
from ..student360.contact_summary import contact_column
@dataclass
class Definition:
    model:object
    query:object
    columns:dict
    permission:str
    student:object=None
    editable:dict=field(default_factory=dict)
    title:str=''
    workflow:str=''
def projection(model,columns,permission,title,workflow='',query=None,student=None,editable=None):
    cols={'id':model.id,'record_version':getattr(model,'record_version',literal(1)),'updated_at':model.updated_at,**columns}
    query=(query if query is not None else select()).add_columns(*[col.label(key)for key,col in cols.items()]).select_from(model).where(model.institution_id==__import__('sqlalchemy').bindparam('institution_id'))
    if hasattr(model,'archived_at'):query=query.where(model.archived_at.is_(None))
    return Definition(model,query,cols,permission,student,editable or {},title,workflow)

def semester_scores():
    """Live credit-weighted semester/cumulative scores, matching profile policy."""
    institution=__import__('sqlalchemy').bindparam('institution_id')
    ranked=select(Subject.semester_id.label('semester_id'),Subject.credits.label('credits'),
        Attempt.grade_points.label('points'),func.row_number().over(partition_by=Subject.id,
            order_by=[case((GradingScheme.attempt_policy=='best',Attempt.grade_points),else_=0).desc(),Attempt.attempt_number.desc()]).label('rank')).select_from(Attempt).join(
        Subject,Subject.id==Attempt.subject_id).join(Semester,Semester.id==Subject.semester_id).join(
        Degree,Degree.id==Semester.degree_enrollment_id).join(GradingScheme,GradingScheme.id==Degree.grading_scheme_id).where(
        *[model.institution_id==institution for model in [Attempt,Subject,Semester,Degree,GradingScheme]],
        *[model.archived_at.is_(None) for model in [Attempt,Subject,Semester,Degree]]).subquery()
    totals=select(ranked.c.semester_id,func.sum(ranked.c.credits).label('credits'),
        func.sum(ranked.c.credits*ranked.c.points).label('weighted')).where(ranked.c.rank==1).group_by(ranked.c.semester_id).subquery()
    semesters=select(Semester.id.label('semester_id'),Semester.degree_enrollment_id.label('degree_id'),Semester.number.label('number'),
        func.coalesce(totals.c.credits,0).label('credits'),func.coalesce(totals.c.weighted,0).label('weighted')).outerjoin(
        totals,totals.c.semester_id==Semester.id).where(Semester.institution_id==institution,Semester.archived_at.is_(None)).subquery()
    window={'partition_by':semesters.c.degree_id,'order_by':semesters.c.number,'rows':(None,0)}
    cumulative_credits=func.sum(semesters.c.credits).over(**window)
    cumulative_weighted=func.sum(semesters.c.weighted).over(**window)
    return select(semesters.c.semester_id,
        func.round(cast(semesters.c.weighted/func.nullif(semesters.c.credits,0),Numeric),3).label('sgpa'),
        case((semesters.c.degree_id.is_not(None),func.round(cast(cumulative_weighted/func.nullif(cumulative_credits,0),Numeric),3)),else_=None).label('cgpa')).subquery()

def registry():
    d={}
    fresh=and_(Degree.verification=='verified',AcademicSummary.attempted_credits>0,*[~exists(select(model.id).where(model.student_id==Degree.student_id,model.updated_at>AcademicSummary.computed_at).correlate(Degree,AcademicSummary))for model in [Semester,Subject,Attempt]])
    # A correlated latest-degree lookup lets PostgreSQL use the student search
    # index before reading academic summaries. No full-institution window scan.
    latest_degree=select(Degree.id).where(Degree.student_id==Student.id,Degree.institution_id==__import__('sqlalchemy').bindparam('institution_id'),Degree.archived_at.is_(None)).order_by(Degree.created_at.desc(),Degree.id).limit(1).correlate(Student).scalar_subquery()
    d['students']=projection(Student,{'name':Student.full_name,'roll_number':Student.roll_number,'registration_number':Student.registration_number,'student_id':Student.id,'department':Department.code,'batch':Batch.name,'status':Student.status,'cgpa':AcademicSummary.cgpa,'active_backlogs':AcademicSummary.active_backlogs},'students.read','Students','/workflows/students',select().outerjoin(Department,Department.id==Student.department_id).outerjoin(Batch,Batch.id==Student.batch_id).outerjoin(Degree,Degree.id==latest_degree).outerjoin(AcademicSummary,and_(AcademicSummary.degree_enrollment_id==Degree.id,fresh)),Student.id)
    for key,model,columns,title in [
      ('academics',Semester,{'semester':Semester.number,'academic_year':Semester.academic_year,'cgpa':Semester.cgpa,'sgpa':Semester.sgpa,'verification':Semester.verification},'Academic records'),
      ('backlogs',Attempt,{'subject':Subject.subject_name,'attempt':Attempt.attempt_number,'result':Attempt.result_status,'exam_date':Attempt.exam_date,'verification':Attempt.verification},'Backlog history'),
      ('skills',SECTION_MODELS['skills'],{'skill':SECTION_MODELS['skills'].name,'proficiency':SECTION_MODELS['skills'].proficiency,'verification':SECTION_MODELS['skills'].verification},'Student skills'),
      ('certifications',SECTION_MODELS['certifications'],{'title':SECTION_MODELS['certifications'].title,'issuer':SECTION_MODELS['certifications'].issuer,'expiry_date':SECTION_MODELS['certifications'].expiry_date,'verification':SECTION_MODELS['certifications'].verification},'Certifications')]:
        query=select().join(Student,Student.id==model.student_id).outerjoin(Department,Department.id==Student.department_id)
        if key=='academics':
            scores=semester_scores()
            query=query.outerjoin(scores,scores.c.semester_id==Semester.id)
            columns={**columns,'sgpa':func.coalesce(scores.c.sgpa,Semester.sgpa),'cgpa':func.coalesce(scores.c.cgpa,Semester.cgpa)}
        if key=='backlogs':query=query.join(Subject,Subject.id==Attempt.subject_id).where(Attempt.result_status.in_(['failed','absent']))
        d[key]=projection(model,{'student_id':model.student_id,'name':Student.full_name,'roll_number':Student.roll_number,'department':Department.code,**columns},'students.read',title,'/workflows/academics',query,model.student_id)
    d['companies']=projection(Company,{'name':Company.name,'industry':Company.industry,'website':Company.website,'headquarters':Company.headquarters,'status':Company.status},'companies.read','Companies','/workflows/companies',editable={'status':['prospect','contacted','interested','confirmed','active','completed']})
    d['contacts']=projection(HR,{'name':HR.full_name,'company_id':Company.id,'company':Company.name,'designation':HR.designation,'department':HR.department,'status':HR.contact_status},'companies.read','HR contacts','/workflows/contacts',select().join(Company,Company.id==HR.company_id),editable={'designation':None})
    d['follow-ups']=projection(CRMFollowUp,{'title':CRMFollowUp.title,'company':Company.name,'company_id':Company.id,'contact_id':CRMFollowUp.contact_id,'due_at':CRMFollowUp.due_at,'status':CRMFollowUp.status,'priority':CRMFollowUp.priority,'assigned_to':CRMFollowUp.assigned_to},'companies.read','Follow-ups','/follow-ups',select().join(Company,Company.id==CRMFollowUp.company_id).where(Company.institution_id==__import__('sqlalchemy').bindparam('institution_id')))
    from ..communications.models import MessageDelivery
    d['communications']=projection(MessageDelivery,{'student_id':MessageDelivery.student_id,'name':Student.full_name,'roll_number':Student.roll_number,'channel':MessageDelivery.channel,'category':MessageDelivery.category,'status':MessageDelivery.status,'attempts':MessageDelivery.attempts,'error_code':MessageDelivery.error_code,'read_at':MessageDelivery.read_at},'reports.read','Communication delivery','/communications',select().join(Student,Student.id==MessageDelivery.student_id).where(Student.institution_id==__import__('sqlalchemy').bindparam('institution_id')),MessageDelivery.student_id)
    d['jobs']=projection(JobOpening,{'title':JobOpening.job_title,'company_id':Company.id,'company':Company.name,'employment_type':JobOpening.employment_type,'vacancies':JobOpening.vacancies,'fixed_compensation':JobOpening.fixed_compensation,'currency':JobOpening.currency,'deadline':JobOpening.application_deadline,'status':JobOpening.status},'companies.read','Job openings','/workflows/jobs',select().join(Company,Company.id==JobOpening.company_id))
    d['drives']=projection(Drive,{'title':Drive.title,'company_id':Company.id,'company':Company.name,'academic_year':Drive.academic_year,'scheduled_at':Drive.scheduled_at,'deadline':Drive.application_end,'status':Drive.status},'companies.read','Recruitment drives','/workflows/drives',select().join(Company,Company.id==Drive.company_id))
    app_query=select().join(Student,Student.id==Application.student_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id)
    d['applications']=projection(Application,{'student_id':Application.student_id,'name':Student.full_name,'roll_number':Student.roll_number,'company_id':Company.id,'company':Company.name,'job_role':JobRole.title,'drive':Drive.title,'drive_id':Drive.id,'applied_at':Application.applied_at,'status':Application.status},'companies.read','Applications','/workflows/applications',app_query,Application.student_id,{'status':['under_review','shortlisted','rejected','withdrawn']})
    int_query=select().join(Student,Student.id==Interview.student_id).join(Application,Application.id==Interview.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id)
    int_cols={'student_id':Interview.student_id,'name':Student.full_name,'roll_number':Student.roll_number,'company_id':Company.id,'company':Company.name,'drive':Drive.title,'drive_id':Drive.id,'round_id':Interview.round_id,'scheduled_at':Interview.scheduled_at,'venue':Interview.venue,'status':Interview.status,'result':Interview.result}
    d['interviews']=projection(Interview,int_cols,'companies.read','Interview schedule','/workflows/interviews',int_query,Interview.student_id)
    d['attendance']=projection(Attendance,{'interview_id':Interview.id,**int_cols,'status':Attendance.status},'companies.write','Interview attendance','/workflows/attendance',select().join(Interview,Interview.id==Attendance.interview_id).join(Student,Student.id==Interview.student_id).join(Application,Application.id==Interview.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id),Interview.student_id,{'status':['present','late','absent','excused']})
    d['results']=projection(Assessment,{'student_id':Assessment.student_id,'name':Student.full_name,'roll_number':Student.roll_number,'title':Assessment.title,'score':Assessment.score,'maximum_score':Assessment.maximum_score,'result':Assessment.result},'companies.read','Assessment results','/workflows/interviews',select().join(Student,Student.id==Assessment.student_id),Assessment.student_id)
    offer_query=select().join(Student,Student.id==Offer.student_id).join(Application,Application.id==Offer.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id)
    offer_cols={'student_id':Offer.student_id,'name':Student.full_name,'roll_number':Student.roll_number,'company_id':Company.id,'company':Company.name,'drive':Drive.title,'drive_id':Drive.id,'annual_ctc':Offer.annual_ctc,'currency':Offer.currency,'status':Offer.status,'offered_at':Offer.offered_at,'joining_date':Offer.joining_date,'deadline':Offer.acceptance_deadline}
    for key,title in [('offers','Offers'),('joining','Joining status'),('reports','Placement records')]:d[key]=projection(Offer,offer_cols,'companies.read'if key!='reports'else'reports.read',title,'/workflows/offers'if key!='reports'else'/workflows/reports',offer_query,Offer.student_id,{'status':['approved','released','withdrawn','expired']}if key=='offers'else{})
    d['shortlists']=projection(Shortlist,{'name':Shortlist.name,'job_role':JobRole.title,'drive':Drive.title,'finalized':Shortlist.finalized,'approved_at':Shortlist.approved_at,'rule_version_id':Shortlist.rule_version_id},'companies.write','Shortlists','/workflows/shortlists',select().join(JobRole,JobRole.id==Shortlist.job_role_id).join(Drive,Drive.id==JobRole.drive_id))
    latest=select(Evaluation.id.label('latest_id'),func.row_number().over(partition_by=[Evaluation.rule_id,Evaluation.student_id],order_by=Evaluation.evaluated_at.desc()).label('rank')).subquery()
    d['eligible']=projection(Evaluation,{'student_id':Evaluation.student_id,'name':Evaluation.facts['name'].as_string(),'roll_number':Evaluation.facts['roll_number'].as_string(),'department':Evaluation.facts['department'].as_string(),'cgpa':cast(Evaluation.facts['degree_cgpa'].as_string(),__import__('sqlalchemy').Numeric),'class10_percentage':cast(Evaluation.facts['class10_percentage'].as_string(),__import__('sqlalchemy').Numeric),'class12_percentage':cast(Evaluation.facts['class12_percentage'].as_string(),__import__('sqlalchemy').Numeric),'active_backlogs':cast(Evaluation.facts['active_backlogs'].as_string(),__import__('sqlalchemy').Numeric),'status':Evaluation.outcome,'rule_version_id':Evaluation.rule_id},'students.read','Eligibility results','/criteria',select().join(latest,and_(latest.c.latest_id==Evaluation.id,latest.c.rank==1)),Evaluation.student_id)
    d['audit']=projection(Audit,{'actor':User.name,'action':Audit.action,'entity':Audit.entity,'entity_id':Audit.entity_id,'occurred_at':Audit.created_at},'audit.read','Audit logs','/settings',select().join(User,User.id==Audit.actor_id))
    d['users']=projection(User,{'name':User.name,'email':User.email,'active':User.active,'created_at':User.created_at},'users.write','User management','/settings')
    institution = __import__('sqlalchemy').bindparam('institution_id')
    for key, definition in d.items():
        if definition.student is not None:
            added = {kind: contact_column(definition.student, institution, kind) for kind in ['email', 'phone']}
        elif key == 'contacts':
            added = {'email': HR.official_email, 'phone': HR.business_phone}
        elif key == 'companies':
            def primary(field):
                return select(getattr(HR, field)).where(HR.company_id == Company.id,
                    HR.institution_id == institution, HR.archived_at.is_(None)).order_by(
                    HR.is_primary.desc().nulls_last(), HR.updated_at.desc(), HR.id).limit(1).correlate(Company).scalar_subquery()
            added = {'primary_hr': primary('full_name'), 'email': primary('official_email'), 'phone': primary('business_phone')}
        else:
            continue
        definition.columns.update(added)
        ordered={}
        for field,column in definition.columns.items():
            if field not in added:
                ordered[field]=column
            if field == 'name':
                ordered.update(added)
        definition.columns=ordered
        definition.query = definition.query.with_only_columns(*[column.label(field) for field,column in ordered.items()])
    return d
