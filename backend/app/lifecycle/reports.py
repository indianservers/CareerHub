from ..storage.service import generated as storage_generated
"""Scoped SQL reports; distinct student counts prevent multiple-offer inflation."""
import csv, io
from datetime import datetime
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException, Request, Query
from fastapi.responses import StreamingResponse
from openpyxl import Workbook
from sqlalchemy import select, func, distinct, case, cast, String
from ..core import db
from ..security import require
from ..models import Student, Company, Department, Batch, Audit, now
from ..student360.placement_models import Application, JobRole, Drive, Interview, Attendance, Offer, Evaluation
from ..operations.models import Shortlist, ShortlistMember
from .models import InterviewEvaluation, NotificationEvent

router=APIRouter(prefix='/api/v1/lifecycle',tags=['Placement reports and metrics'])
REPORTS={'company','department','batch','eligible_applied','conversion','attendance','round_results','selection','offers_issued','offers_accepted','placed','not_placed','packages'}
LIVE_OFFERS={'released','viewed','accepted','joined'}

def base_queries(actor,academic_year,company_id,department_id,batch_id,date_from,date_to):
    students=select(Student.id).where(Student.institution_id==actor.institution_id,Student.status!='archived')
    if department_id:students=students.where(Student.department_id==str(department_id))
    if batch_id:students=students.where(Student.batch_id==str(batch_id))
    applications=select(Application.id).join(Student,Student.id==Application.student_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(Application.institution_id==actor.institution_id,Student.id.in_(students))
    if academic_year:applications=applications.where(Drive.academic_year==academic_year)
    if company_id:applications=applications.where(Drive.company_id==str(company_id))
    if date_from:applications=applications.where(Application.applied_at>=date_from)
    if date_to:applications=applications.where(Application.applied_at<=date_to)
    offers=select(Offer.id).where(Offer.institution_id==actor.institution_id,Offer.application_id.in_(applications))
    interviews=select(Interview.id).where(Interview.institution_id==actor.institution_id,Interview.application_id.in_(applications))
    return students,applications,offers,interviews

async def dataset(session,actor,kind,academic_year='',company_id=None,department_id=None,batch_id=None,date_from=None,date_to=None):
    students,applications,offers,interviews=base_queries(actor,academic_year,company_id,department_id,batch_id,date_from,date_to)
    offer_condition=(Offer.id.in_(offers))&(Offer.status.in_(LIVE_OFFERS))
    if kind=='packages':
        best=select(Offer.student_id,Offer.currency,func.max(Offer.annual_ctc).label('ctc')).where(offer_condition).group_by(Offer.student_id,Offer.currency).subquery()
        band=case((best.c.ctc<300000,'Below 300000'),(best.c.ctc<500000,'300000–499999'),(best.c.ctc<700000,'500000–699999'),(best.c.ctc<1000000,'700000–999999'),(best.c.ctc<1500000,'1000000–1499999'),else_='1500000 and above')
        return select(best.c.currency,band.label('annual_package_band'),func.count(distinct(best.c.student_id)).label('students')).group_by(best.c.currency,band)
    if kind in {'company','department','batch'}:
        if kind=='company':
            best=select(Drive.company_id,Offer.student_id,Offer.currency,func.max(Offer.annual_ctc).label('ctc')).select_from(Offer).join(Application,Application.id==Offer.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(offer_condition).group_by(Drive.company_id,Offer.student_id,Offer.currency).subquery()
            applicants=select(Drive.company_id,func.count(distinct(Application.student_id)).label('applicants')).select_from(Application).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(Application.id.in_(applications)).group_by(Drive.company_id).subquery()
            drive_rows=select(Drive.company_id,func.max(Drive.scheduled_at).label('drive_date'),case((func.max(case((Drive.status.in_(['in_progress','applications_open','applications_closed']),1),else_=0))==1,'Ongoing'),(func.max(case((Drive.status.in_(['published','draft']),1),else_=0))==1,'Upcoming'),else_='Completed').label('status')).where(Drive.institution_id==actor.institution_id)
            if academic_year:drive_rows=drive_rows.where(Drive.academic_year==academic_year)
            drive_rows=drive_rows.group_by(Drive.company_id).subquery()
            placed_count=func.count(distinct(best.c.student_id))
            applicant_count=func.coalesce(applicants.c.applicants,0)
            query=select(Company.id.label('company_id'),Company.name.label('group'),Company.industry,applicant_count.label('applicants'),placed_count.label('placed_students'),case((applicant_count>0,100.0*placed_count/applicant_count),else_=None).label('placement_rate'),case((func.count(distinct(best.c.currency))==1,func.avg(best.c.ctc)),else_=None).label('average_package'),case((func.count(distinct(best.c.currency))==1,func.max(best.c.currency)),else_='Mixed / no offers').label('currency'),drive_rows.c.drive_date,drive_rows.c.status).select_from(Company).outerjoin(applicants,applicants.c.company_id==Company.id).outerjoin(best,best.c.company_id==Company.id).outerjoin(drive_rows,drive_rows.c.company_id==Company.id).where(Company.institution_id==actor.institution_id).group_by(Company.id,Company.name,Company.industry,applicants.c.applicants,drive_rows.c.drive_date,drive_rows.c.status)
            if company_id:query=query.where(Company.id==str(company_id))
        else:
            model=Department if kind=='department'else Batch;column=Student.department_id if kind=='department'else Student.batch_id
            best=select(Offer.student_id,Offer.currency,func.max(Offer.annual_ctc).label('ctc')).where(offer_condition).group_by(Offer.student_id,Offer.currency).subquery()
            query=select(model.name.label('group'),func.count(distinct(Student.id)).label('students'),func.count(distinct(best.c.student_id)).label('placed_students'),case((func.count(distinct(best.c.currency))==1,func.avg(best.c.ctc)),else_=None).label('average_package'),case((func.count(distinct(best.c.currency))==1,func.max(best.c.currency)),else_='Mixed / no offers').label('currency')).select_from(Student).outerjoin(model,model.id==column).outerjoin(best,best.c.student_id==Student.id).where(Student.id.in_(students)).group_by(model.name)
        return query
    if kind in {'offers_issued','offers_accepted','placed','packages'}:
        query=select(Offer.id.label('offer_id'),Student.full_name.label('student'),Student.roll_number,Company.name.label('company'),JobRole.title.label('job_role'),Offer.status,Offer.annual_ctc,Offer.currency,Offer.offered_at).join(Student,Student.id==Offer.student_id).join(Application,Application.id==Offer.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).where(offer_condition)
        if kind=='offers_accepted':query=query.where(Offer.status.in_(['accepted','joined']))
        if kind=='placed':
            ranked=select(Offer.id.label('id'),func.row_number().over(partition_by=Offer.student_id,order_by=Offer.annual_ctc.desc()).label('rank')).where(offer_condition).subquery()
            query=query.join(ranked,ranked.c.id==Offer.id).where(ranked.c.rank==1)
        return query
    if kind=='not_placed':
        placed=select(Offer.student_id).where(offer_condition)
        return select(Student.id.label('student_id'),Student.full_name.label('student'),Student.roll_number,Department.name.label('department')).outerjoin(Department,Department.id==Student.department_id).where(Student.id.in_(students),Student.id.not_in(placed))
    if kind=='attendance':
        return select(Student.full_name.label('student'),Student.roll_number,Interview.scheduled_at,Attendance.status).select_from(Interview).join(Student,Student.id==Interview.student_id).outerjoin(Attendance,Attendance.interview_id==Interview.id).where(Interview.id.in_(interviews))
    if kind=='round_results':
        from ..student360.placement_models import InterviewRound
        latest=select(InterviewEvaluation.id.label('id'),func.row_number().over(partition_by=InterviewEvaluation.interview_id,order_by=InterviewEvaluation.created_at.desc()).label('rank')).where(InterviewEvaluation.institution_id==actor.institution_id).subquery()
        return select(Student.full_name.label('student'),Student.roll_number,InterviewRound.name.label('round'),InterviewEvaluation.total_score,InterviewEvaluation.recommendation).select_from(InterviewEvaluation).join(latest,latest.c.id==InterviewEvaluation.id).join(Interview,Interview.id==InterviewEvaluation.interview_id).join(Student,Student.id==Interview.student_id).join(InterviewRound,InterviewRound.id==Interview.round_id).where(latest.c.rank==1,Interview.id.in_(interviews))
    if kind in {'conversion','selection'}:
        return select(Application.status,func.count(Application.id).label('applications'),func.count(distinct(Application.student_id)).label('students')).where(Application.id.in_(applications)).group_by(Application.status)
    # Eligibility snapshots are scoped by their role's drive, with latest outcome per student and rule.
    from ..student360.placement_models import EligibilityRule
    ranked=select(Evaluation.id.label('id'),func.row_number().over(partition_by=[Evaluation.rule_id,Evaluation.student_id],order_by=Evaluation.evaluated_at.desc()).label('rank')).where(Evaluation.institution_id==actor.institution_id).subquery()
    applied=select(func.count(Application.id)).where(Application.job_role_id==JobRole.id,Application.id.in_(applications)).correlate(JobRole).scalar_subquery()
    query=select(Drive.title.label('drive'),JobRole.title.label('job_role'),func.count(distinct(case((Evaluation.outcome=='eligible',Evaluation.student_id)))).label('eligible_students'),func.count(distinct(case((Evaluation.outcome=='pending',Evaluation.student_id)))).label('unverified_students'),applied.label('applications')).join(ranked,ranked.c.id==Evaluation.id).join(EligibilityRule,EligibilityRule.id==Evaluation.rule_id).join(JobRole,JobRole.id==EligibilityRule.job_role_id).join(Drive,Drive.id==JobRole.drive_id).where(ranked.c.rank==1,Evaluation.student_id.in_(students))
    if academic_year:query=query.where(Drive.academic_year==academic_year)
    if company_id:query=query.where(Drive.company_id==str(company_id))
    if date_from:query=query.where(Evaluation.evaluated_at>=date_from)
    if date_to:query=query.where(Evaluation.evaluated_at<=date_to)
    return query.group_by(Drive.title,JobRole.title,JobRole.id)

@router.get('/reports/{kind}')
async def report(kind:str,request:Request,academic_year:str='',company_id:UUID|None=None,department_id:UUID|None=None,batch_id:UUID|None=None,date_from:datetime|None=None,date_to:datetime|None=None,page:int=Query(1,ge=1),size:int=Query(20,ge=1,le=100),format:str='',actor=Depends(require('reports.read')),session=Depends(db)):
    if kind not in REPORTS:raise HTTPException(404,'Unknown placement report')
    if any(value is not None and value.tzinfo is None for value in [date_from,date_to]):raise HTTPException(422,'Report date filters need timezone offsets')
    # The legacy report endpoint shares the same confidential-field projection as grids.
    from ..grids.router import definition
    scope={'academic_year':academic_year,**{key:str(value)for key,value in [('company_id',company_id),('department_id',department_id),('batch_id',batch_id)]if value},**{key:value.isoformat()for key,value in [('date_from',date_from),('date_to',date_to)]if value}}
    projection,query,_=await definition(session,actor,'report_'+kind,scope)
    source=query.subquery()
    visible=[column for column in source.c if column.key not in {'id','record_version','updated_at'}]
    if not visible:raise HTTPException(403,'No report columns are authorized')
    query=select(*visible)
    total=await session.scalar(select(func.count()).select_from(query.subquery()))
    if format and format not in {'csv','xlsx'}:raise HTTPException(422,'Choose CSV or XLSX')
    if format and total>50000:raise HTTPException(422,'Narrow report filters to at most 50000 rows')
    rows=(await session.execute(query if format else query.offset((page-1)*size).limit(size))).mappings().all()
    if not format:return {'items':[dict(row)for row in rows],'columns':[column.key for column in visible],'total':total,'page':page,'report':kind,'definition':'Placed = distinct students with a released, viewed, accepted or joined offer; packages are annual CTC in the reported currency.'}
    def safe(value):
        value=''if value is None else str(value)
        return "'"+value if value.startswith(('=','+','-','@','\t','\r'))else value
    columns=list(rows[0])if rows else list(query.selected_columns.keys())
    values=[[safe(row.get(column))for column in columns]for row in rows]
    if format=='csv':
        output=io.StringIO();writer=csv.writer(output);writer.writerow(columns);writer.writerows(values);content=output.getvalue().encode('utf-8-sig');mime='text/csv'
    else:
        book=Workbook();sheet=book.active;sheet.title='Placement report';sheet.append(columns)
        for row in values:sheet.append(row)
        sheet.freeze_panes='A2';sheet.auto_filter.ref=sheet.dimensions;buffer=io.BytesIO();book.save(buffer);content=buffer.getvalue();mime='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    session.add(Audit(institution_id=actor.institution_id,actor_id=actor.id,action='placement.report_export',entity='reports',entity_id=str(__import__('uuid').uuid4()),correlation_id=request.state.correlation_id,summary={'kind':kind,'rows':total,'filters':dict(request.query_params)}));await session.commit()
    return await storage_generated(StreamingResponse(iter([content]),media_type=mime,headers={'Content-Disposition':f'attachment; filename="placement-{kind}.{format}"'}), actor, 'reports')

@router.get('/report-insights')
async def report_insights(academic_year:str='',company_id:UUID|None=None,department_id:UUID|None=None,batch_id:UUID|None=None,date_from:datetime|None=None,date_to:datetime|None=None,actor=Depends(require('reports.read')),session=Depends(db)):
    if any(value is not None and value.tzinfo is None for value in [date_from,date_to]):raise HTTPException(422,'Report date filters need timezone offsets')
    if date_from and date_to and date_from>date_to:raise HTTPException(422,'Start date must precede end date')
    students,applications,offers,interviews=base_queries(actor,academic_year,company_id,department_id,batch_id,date_from,date_to)
    applicant_ids=select(Application.student_id).where(Application.id.in_(applications)).distinct()
    placed_ids=select(Offer.student_id).where(Offer.id.in_(offers),Offer.status.in_(LIVE_OFFERS)).distinct()
    total=await session.scalar(select(func.count()).select_from(applicant_ids.subquery()))or 0
    placed=await session.scalar(select(func.count()).select_from(placed_ids.subquery()))or 0
    active_ids=select(Application.student_id).where(Application.id.in_(applications),Application.student_id.not_in(placed_ids),Application.status.in_(svc_active())).distinct()
    in_progress=await session.scalar(select(func.count()).select_from(active_ids.subquery()))or 0
    offer_count=await session.scalar(select(func.count()).select_from(Offer).where(Offer.id.in_(offers),Offer.status.in_(LIVE_OFFERS)))or 0
    best=select(Offer.student_id,Offer.currency,func.max(Offer.annual_ctc).label('ctc')).where(Offer.id.in_(offers),Offer.status.in_(LIVE_OFFERS)).group_by(Offer.student_id,Offer.currency).subquery()
    packages=(await session.execute(select(best.c.currency,func.avg(best.c.ctc).label('average'),func.max(best.c.ctc).label('highest')).group_by(best.c.currency))).all()
    from ..grids.router import definition
    report_scope={'academic_year':academic_year,**{key:str(value) for key,value in [('company_id',company_id),('department_id',department_id),('batch_id',batch_id)] if value},**{key:value.isoformat() for key,value in [('date_from',date_from),('date_to',date_to)] if value}}
    projection,company_query,_=await definition(session,actor,'report_company',report_scope)
    financial='average_package' in projection.columns
    from ..student360 import service as student_service
    if not await student_service.is_officer(session,actor):
        private={rule.field for rule in await student_service.policies(session,actor) if rule.privacy=='confidential'}
        financial=financial and not private.intersection({'annual_ctc','average_package','fixed_compensation','variable_compensation','joining_bonus'})
    source=company_query.subquery();company_rows=[]
    if 'group' in source.c and 'applicants' in source.c and 'placed_students' in source.c:
        company_rows=[dict(row) for row in (await session.execute(select(*[source.c[k] for k in ['group','applicants','placed_students','average_package','currency'] if k in source.c]))).mappings().all()]
    top=max((row for row in company_rows if row['applicants']>0),key=lambda row:row['placed_students']/row['applicants'],default=None)
    highest=None
    if financial and 'group' in projection.columns:
        top_offer=(await session.execute(select(Company.name,Offer.annual_ctc,Offer.currency).select_from(Offer).join(Application,Application.id==Offer.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).where(Offer.id.in_(offers),Offer.status.in_(LIVE_OFFERS),Company.institution_id==actor.institution_id).order_by(Offer.annual_ctc.desc()).limit(1))).first() if len(packages)==1 else None
        if top_offer:highest={'company':top_offer[0],'package':str(top_offer[1]),'currency':top_offer[2]}
    most_offers=None
    if 'group' in projection.columns:
        row=(await session.execute(select(Company.name,func.count()).select_from(Offer).join(Application,Application.id==Offer.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).where(Offer.id.in_(offers),Offer.status.in_(LIVE_OFFERS),Company.institution_id==actor.institution_id).group_by(Company.id,Company.name).order_by(func.count().desc()).limit(1))).first()
        if row:most_offers={'company':row[0],'count':row[1]}
    month=func.substr(cast(Offer.offered_at,String),1,7)
    monthly_best=select(Offer.student_id,Offer.currency,month.label('month'),func.max(Offer.annual_ctc).label('ctc')).where(Offer.id.in_(offers),Offer.status.in_(LIVE_OFFERS)).group_by(Offer.student_id,Offer.currency,month).subquery()
    monthly=(await session.execute(select(monthly_best.c.month,func.count(distinct(monthly_best.c.student_id)),case((func.count(distinct(monthly_best.c.currency))==1,func.avg(monthly_best.c.ctc)),else_=None),func.max(monthly_best.c.currency)).group_by(monthly_best.c.month).order_by(monthly_best.c.month.desc()).limit(24))).all()
    app_month=func.substr(cast(Application.applied_at,String),1,7)
    app_counts=dict((await session.execute(select(app_month,func.count(distinct(Application.student_id))).where(Application.id.in_(applications)).group_by(app_month))).all())
    offer_counts=dict((await session.execute(select(month,func.count()).where(Offer.id.in_(offers),Offer.status.in_(LIVE_OFFERS)).group_by(month))).all())
    trend=[{'month':key,'offers':offer_counts.get(key,0),'placed':count,'average_package':str(average) if financial and average is not None else None,'currency':currency if financial else None,'applicants':app_counts.pop(key,0)} for key,count,average,currency in monthly]
    trend.extend({'month':key,'offers':0,'placed':0,'average_package':None,'currency':None,'applicants':count} for key,count in app_counts.items())
    return {'metrics':{'total_applicants':total,'placed_students':placed,'placement_rate':round(100*placed/total,2) if total else None,'offers_released':offer_count,'in_progress':in_progress,'not_placed':max(0,total-placed-in_progress)},'packages':[{'currency':currency,'average_package':str(average),'highest_package':str(highest)} for currency,average,highest in packages] if financial else [],'trend':sorted(trend,key=lambda row:row['month'])[-24:],'quick':{'top_company':{'company':top['group'],'placement_rate':round(100*top['placed_students']/top['applicants'],2)} if top else None,'highest_package':highest,'most_offers':most_offers},'definition':'Distinct applicants in the selected application cohort. Placement uses released, viewed, accepted or joined offers; average package uses each student’s highest offer per currency.'}


@router.get('/dashboard')
async def dashboard(actor=Depends(require('companies.read')),session=Depends(db)):
    async def count(model,*conditions,column=None):
        return await session.scalar(select(func.count(distinct(column))if column is not None else func.count()).select_from(model).where(model.institution_id==actor.institution_id,*conditions))or 0
    total=await count(Student,Student.status!='archived')
    placed=await count(Offer,Offer.status.in_(LIVE_OFFERS),column=Offer.student_id)
    ranked=select(Evaluation.student_id.label('student_id'),Evaluation.outcome.label('outcome'),func.row_number().over(partition_by=[Evaluation.student_id,Evaluation.rule_id],order_by=Evaluation.evaluated_at.desc()).label('rank')).where(Evaluation.institution_id==actor.institution_id).subquery()
    eligible=await session.scalar(select(func.count(distinct(ranked.c.student_id))).where(ranked.c.rank==1,ranked.c.outcome=='eligible'))or 0
    # Highest package per student, grouped by currency: do not average incompatible currencies.
    best=select(Offer.student_id,Offer.currency,func.max(Offer.annual_ctc).label('ctc')).where(Offer.institution_id==actor.institution_id,Offer.status.in_(LIVE_OFFERS)).group_by(Offer.student_id,Offer.currency).subquery()
    packages=(await session.execute(select(best.c.currency,func.avg(best.c.ctc),func.max(best.c.ctc)).group_by(best.c.currency))).all()
    metrics={'total_students':total,'eligible_students':eligible,'registered_companies':await count(Company,Company.status!='archived'),'active_drives':await count(Drive,Drive.status.in_(['published','applications_open','applications_closed','in_progress'])),'open_applications':await count(Application,Application.status.in_(svc_active())),'upcoming_interviews':await count(Interview,Interview.status=='scheduled',Interview.scheduled_at>=now()),'students_shortlisted':await count(Application,Application.status=='shortlisted',column=Application.student_id),'students_selected':await count(Application,Application.status.in_(['selected','offer_released']),column=Application.student_id),'offers_released':await count(Offer,Offer.status.in_(LIVE_OFFERS)),'offers_accepted':await count(Offer,Offer.status.in_(['accepted','joined'])),'students_placed':placed,'students_not_placed':max(0,total-placed)}
    recent=(await session.scalars(select(Audit).where(Audit.institution_id==actor.institution_id,Audit.action.like('operations.%')).order_by(Audit.created_at.desc()).limit(10))).all()
    pending={'offer_drafts':await count(Offer,Offer.status=='draft'),'offers_awaiting_release':await count(Offer,Offer.status=='approved'),'unmarked_attendance':await count(Attendance,Attendance.status=='not_marked')}
    return {'metrics':metrics,'packages':[{'currency':currency,'average_package':str(avg),'highest_package':str(high)}for currency,avg,high in packages],'pending_actions':pending,'recent_activity':[{'action':row.action,'created_at':row.created_at,'entity_id':row.entity_id}for row in recent],'definition':'Student placement counts are distinct; package averages use each student’s highest released offer per currency.'}

def svc_active():
    from .service import ACTIVE_APPLICATIONS
    return ACTIVE_APPLICATIONS-{'selected','offer_released'}
