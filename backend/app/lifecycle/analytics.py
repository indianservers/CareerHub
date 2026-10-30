"""Period-aware analytics with distinct-student numerators and explicit coverage."""
from datetime import date
from uuid import UUID
from fastapi import APIRouter,Depends,HTTPException
from sqlalchemy import select,func,distinct,case,text
from ..core import db
from ..security import require
from ..models import Student,Department,Batch,Company,now
from ..student360.placement_models import Offer,Application,Interview,Attendance,JobRole,Drive,Evaluation
from .models import PolicyException
from .reports import LIVE_OFFERS
router=APIRouter(prefix='/api/v1/analytics',tags=['Placement analytics'])

@router.get('')
async def analytics(date_from:date|None=None,date_to:date|None=None,department_id:UUID|None=None,batch_id:UUID|None=None,actor=Depends(require('reports.read')),session=Depends(db)):
    # Institution sizes are highly skewed (the local 20k fixture versus tiny QA cohorts).
    # PostgreSQL's reused generic prepared plan can select a pathological nested loop.
    # This read-only transaction needs a plan using the actual cohort parameters.
    if session.bind.dialect.name=='postgresql':await session.execute(text('SET LOCAL plan_cache_mode = force_custom_plan'))
    if date_from and date_to and date_from>date_to:raise HTTPException(422,'Start date must precede end date')
    cohort=select(Student.id).where(Student.institution_id==actor.institution_id,Student.status!='archived')
    if department_id:cohort=cohort.where(Student.department_id==str(department_id))
    if batch_id:cohort=cohort.where(Student.batch_id==str(batch_id))
    def period(column):
        return [condition for condition in [(func.date(column)>=date_from)if date_from else None,(func.date(column)<=date_to)if date_to else None]if condition is not None]
    applications=[Application.institution_id==actor.institution_id,Application.student_id.in_(cohort),*period(Application.applied_at)]
    offers=[Offer.institution_id==actor.institution_id,Offer.student_id.in_(cohort),*period(Offer.offered_at)]
    interviews=[Interview.institution_id==actor.institution_id,Interview.student_id.in_(cohort),*period(Interview.scheduled_at)]
    async def count(model,conditions,column=None):return await session.scalar(select(func.count(distinct(column))if column is not None else func.count()).select_from(model).where(*conditions))or 0
    total=await session.scalar(select(func.count()).select_from(cohort.subquery()))or 0
    placed=await count(Offer,[*offers,Offer.status.in_(LIVE_OFFERS)],Offer.student_id)
    attended=await session.scalar(select(func.count(distinct(Interview.student_id))).join(Attendance,Attendance.interview_id==Interview.id).where(*interviews,Attendance.institution_id==actor.institution_id,Attendance.status.in_(['present','late'])))or 0
    latest=select(Evaluation.student_id,Evaluation.outcome,func.row_number().over(partition_by=[Evaluation.rule_id,Evaluation.student_id],order_by=[Evaluation.evaluated_at.desc(),Evaluation.id]).label('rank')).where(Evaluation.institution_id==actor.institution_id,*period(Evaluation.evaluated_at)).subquery()
    eligible,evaluated=(await session.execute(select(func.count(distinct(case((latest.c.outcome=='eligible',latest.c.student_id)))),func.count(distinct(latest.c.student_id))).where(latest.c.rank==1,latest.c.student_id.in_(cohort)))).one()
    metrics={'total_students':total,'eligible_students':eligible,'students_applied':await count(Application,applications,Application.student_id),'students_shortlisted':await count(Application,[*applications,Application.status.in_(['shortlisted','assessment_scheduled','assessment_completed','interview_scheduled','interviewing','interviewed','selected','offer_released'])],Application.student_id),'students_interviewed':attended,'students_selected':await count(Application,[*applications,Application.status.in_(['selected','offer_released'])],Application.student_id),'offers_released':await count(Offer,[*offers,Offer.status.in_(LIVE_OFFERS)]),'offers_accepted':await count(Offer,[*offers,Offer.status.in_(['accepted','joined'])]),'students_placed':placed,'students_joined':await count(Offer,[*offers,Offer.status=='joined'],Offer.student_id),'students_unplaced':max(0,total-placed),'placement_percentage':round(100*placed/total,2)if total else None}
    best=select(Offer.student_id,Offer.currency,func.max(Offer.annual_ctc).label('ctc')).where(*offers,Offer.status.in_(LIVE_OFFERS)).group_by(Offer.student_id,Offer.currency).subquery()
    # PostgreSQL ordered-set aggregate calculates the true median, not median of department averages.
    packages=(await session.execute(select(best.c.currency,func.count().label('students'),func.avg(best.c.ctc).label('average_ctc'),func.percentile_cont(.5).within_group(best.c.ctc).label('median_ctc'),func.max(best.c.ctc).label('highest_ctc')).group_by(best.c.currency))).mappings().all()
    placed_ids=select(Offer.student_id).where(*offers,Offer.status.in_(LIVE_OFFERS))
    breakdown={}
    for key,model,fk in [('department',Department,Student.department_id),('batch',Batch,Student.batch_id)]:
        rows=(await session.execute(select(model.id.label('id'),model.name.label('name'),func.count(Student.id).label('students'),func.sum(case((Student.id.in_(placed_ids),1),else_=0)).label('placed')).select_from(Student).outerjoin(model,model.id==fk).where(Student.id.in_(cohort)).group_by(model.id,model.name).order_by(model.name))).mappings().all();breakdown[key]=[dict(r)for r in rows]
    for key,field in [('company',Company.name),('job_role',JobRole.title),('drive',Drive.title)]:
        rows=(await session.execute(select(field.label('name'),func.count(Offer.id).label('offers'),func.count(distinct(Offer.student_id)).label('students')).select_from(Offer).join(Application,Application.id==Offer.application_id).join(JobRole,JobRole.id==Application.job_role_id).join(Drive,Drive.id==JobRole.drive_id).join(Company,Company.id==Drive.company_id).where(*offers,Offer.status.in_(LIVE_OFFERS)).group_by(field).order_by(field))).mappings().all();breakdown[key]=[dict(r)for r in rows]
    band=case((best.c.ctc<300000,'Below 3 lakh'),(best.c.ctc<600000,'3–6 lakh'),(best.c.ctc<1000000,'6–10 lakh'),else_='10 lakh or more')
    salaries=(await session.execute(select(best.c.currency,band.label('band'),func.count().label('students')).group_by(best.c.currency,band))).mappings().all();breakdown['salary_distribution']=[dict(r)for r in salaries]
    trends=(await session.execute(select(func.extract('year',Offer.offered_at).label('year'),func.count(Offer.id).label('offers'),func.count(distinct(Offer.student_id)).label('students')).where(*offers,Offer.status.in_(LIVE_OFFERS)).group_by(func.extract('year',Offer.offered_at)).order_by(func.extract('year',Offer.offered_at)))).mappings().all();breakdown['historical_trends']=[dict(r)for r in trends]
    multi=select(Offer.student_id).where(*offers,Offer.status.in_(LIVE_OFFERS)).group_by(Offer.student_id).having(func.count()>1).subquery()
    return {'generated_at':now(),'period':{'from':date_from,'to':date_to,'timezone':'UTC','scope':'Cohort is current non-archived students; application dates, interview schedules, evaluation dates and offer dates are independently filtered.'},'metrics':metrics,'packages':[dict(r)for r in packages],'breakdowns':breakdown,'coverage':{'cohort_students':total,'students_with_saved_eligibility_in_period':evaluated,'students_without_saved_eligibility':max(0,total-evaluated)},'multiple_offer_students':await session.scalar(select(func.count()).select_from(multi)),'policy_exceptions':await count(PolicyException,[PolicyException.institution_id==actor.institution_id,PolicyException.student_id.in_(cohort),*period(PolicyException.created_at)]),'definitions':{'placed':'Distinct students with released/viewed/accepted/joined offers dated in the selected period. Not a joining count.','interviewed':'Distinct students with present/late attendance on interviews scheduled in the period.','shortlisted':'Current application state is shortlist or a later positive recruitment state; not a count of historical transitions.','packages':'Highest live offer per student per currency; currencies never combined.','conversion':'Applied, interviewed, selected and placed metrics use their own event-date cohorts; do not interpret their ratio as a same-cohort funnel without an application-cohort report.'}}
