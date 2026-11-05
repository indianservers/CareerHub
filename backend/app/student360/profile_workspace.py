from ..storage.service import generated as storage_generated
"""Read-only, authorized Student 360 workspace summaries and profile downloads."""
from io import BytesIO
from fastapi import HTTPException, Response
from openpyxl import Workbook
from sqlalchemy import select,func
from ..models import Institution,now
from . import service as svc
from .models import ChangeHistory
from .schemas import REGISTRY

async def highlights(session, actor, student):
    from .contact_summary import summaries
    from .directory import projection, READINESS
    institution=await session.get(Institution,actor.institution_id)
    source=projection(actor.institution_id,session.bind.dialect.name,institution.config.get('directory_readiness_rule_version_id')).subquery()
    readiness=await session.scalar(select(source.c.readiness).where(source.c.id==student.id))
    qualifications=(await session.scalars(select(REGISTRY['qualifications']).where(REGISTRY['qualifications'].student_id==student.id,REGISTRY['qualifications'].institution_id==actor.institution_id,REGISTRY['qualifications'].archived_at.is_(None)))).all()
    skills=(await session.scalars(select(REGISTRY['skills']).where(REGISTRY['skills'].student_id==student.id,REGISTRY['skills'].institution_id==actor.institution_id,REGISTRY['skills'].archived_at.is_(None)).order_by(REGISTRY['skills'].updated_at.desc()).limit(5))).all()
    events=(await session.scalars(select(ChangeHistory).where(ChangeHistory.student_id==student.id,ChangeHistory.institution_id==actor.institution_id).order_by(ChangeHistory.created_at.desc()).limit(5))).all()
    preferences=REGISTRY['placement-preferences'];internships=REGISTRY['internships']
    preference=await session.scalar(select(preferences).where(preferences.student_id==student.id,preferences.institution_id==actor.institution_id,preferences.archived_at.is_(None)).order_by(preferences.updated_at.desc()).limit(1))
    completed_internships=await session.scalar(select(func.count()).select_from(internships).where(internships.student_id==student.id,internships.institution_id==actor.institution_id,internships.archived_at.is_(None),internships.end_date<=now().date()))
    return {'completed_internships':completed_internships,'career_preferences':await svc.serialize(session,actor,'placement-preferences',preference) if preference else {},'primary_contact':(await summaries(session,actor,[student.id]))[student.id],
        'placement_readiness':{'status':readiness or 'unknown','definition':READINESS},
        'qualification_highlights':[await svc.serialize(session,actor,'qualifications',row)for row in qualifications],
        'top_skills':[await svc.serialize(session,actor,'skills',row)for row in skills],
        'recent_activity':[{'id':row.id,'section':row.section,'action':row.action,'created_at':row.created_at}for row in events]}

async def profile_export(session, actor, student_id):
    student=await svc.student(session,student_id,actor)
    if student.user_id!=actor.id and 'reports.read' not in await svc.permissions(session,actor):
        raise HTTPException(403,'Profile export permission is required')
    master=await svc.serialize(session,actor,'master',student)
    summaries=await svc.academic_summary(session,actor,student.id)
    book=Workbook();sheet=book.active;sheet.title='Student profile'
    def safe(value):
        if value is None:return ''
        value=str(value)
        return "'"+value if value.lstrip().startswith(('=','+','-','@')) else value
    sheet.append(['Field','Value'])
    for key in ['full_name','student_code','roll_number','registration_number','current_year','current_semester','student_status']:
        if key in master:sheet.append([key,safe(master[key])])
    academics=book.create_sheet('Academic summary');academics.append(['University','CGPA','Scale','Credits earned','Semesters completed','Active backlogs','Historical backlogs'])
    for row in summaries:academics.append([safe(row.get(key))for key in ['university','cgpa','scale','earned_credits','completed_semesters','active_backlogs','historical_backlogs']])
    fields={'qualifications':['qualification_type','institution_name','board_or_university','passing_year','percentage','verification'],
        'semesters':['number','academic_year','sgpa','cgpa','earned_credits','computed_sgpa','computed_cgpa','computed_earned_credits','verification'],
        'subjects':['subject_code','subject_name','credits','maximum_internal_marks','maximum_external_marks'],
        'attempts':['subject_id','attempt_number','exam_type','exam_date','internal_marks','external_marks','grade','grade_points','result_status','verification']}
    semester_metrics={row['semester_id']:row for summary in summaries for row in summary['semester_summaries']}
    for section,columns in fields.items():
        page=book.create_sheet(section.title());page.append(columns)
        model=REGISTRY[section]
        records=(await session.scalars(select(model).where(model.student_id==student.id,model.institution_id==actor.institution_id,model.archived_at.is_(None)))).all()
        for record in records:
            row=await svc.serialize(session,actor,section,record)
            if section=='semesters':
                computed=semester_metrics.get(record.id,{})
                row.update({'computed_'+key:computed.get(key)for key in ['sgpa','cgpa','earned_credits']})
            page.append([safe(row.get(key))for key in columns])
    from openpyxl.styles import Font,PatternFill
    for page in book:
        page.freeze_panes='A2';page.auto_filter.ref=page.dimensions
        for cell in page[1]:cell.font=Font(bold=True,color='FFFFFF');cell.fill=PatternFill('solid',fgColor='155DFC')
        for column in page.columns:page.column_dimensions[column[0].column_letter].width=min(55,max(18,max(len(str(cell.value or ''))for cell in column)+2))
    output=BytesIO();book.save(output)
    return await storage_generated(Response(output.getvalue(),media_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',headers={'Content-Disposition':f'attachment; filename="student-{student.id}.xlsx"','Cache-Control':'no-store'}), actor, 'exports')
