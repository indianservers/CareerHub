from datetime import datetime
from decimal import Decimal
from sqlalchemy import String, Text, JSON, Numeric, DateTime, ForeignKey, UniqueConstraint, CheckConstraint, Boolean, Index, text
from sqlalchemy.orm import Mapped, mapped_column
from ..core import Base
from ..models import Scoped, Company, COMPANY_MODELS
from ..student360.models import Owned, add_columns, fk
from ..student360.placement_models import Drive, JobRole, EligibilityRule, Evaluation, Application

add_columns(Company, {key: String(length) for key, length in {'legal_name':200,'trading_name':200,'sector':120,'headquarters':200,'company_size':80,'logo_reference':80}.items()})
add_columns(Company, {'hiring_preferences':Text,'record_version':__import__('sqlalchemy').Integer,'archived_at':DateTime(timezone=True)})
setattr(Company, 'relationship_owner_id', fk('users.id'))
Index('uq_company_website',Company.institution_id,Company.website,unique=True,postgresql_where=text("website <> ''"),sqlite_where=text("website <> ''"))
HR = COMPANY_MODELS['hr_contacts']
HR.__table__.c.company_id.nullable = True
add_columns(HR, {key: String(length) for key,length in {'full_name':160,'designation':120,'department':120,'official_email':254,'business_phone':30,'whatsapp_number':30,'preferred_channel':30,'office_location':180,'contact_status':30}.items()})
add_columns(HR, {'record_version':__import__('sqlalchemy').Integer,'is_primary':Boolean,'archived_at':DateTime(timezone=True)})
setattr(HR,'person_id',fk('company_hr_contacts.id'))
setattr(HR,'verified_by',fk('users.id'))
add_columns(HR,{'verified_at':DateTime(timezone=True),'association_ended_at':DateTime(timezone=True),'responsibilities':Text})
setattr(Drive,'backup_hr_contact_id',fk('company_hr_contacts.id'))


class RelationshipEvent(Scoped, Base):
    __tablename__='company_relationship_events'
    company_id: Mapped[str|None]=mapped_column(ForeignKey('companies.id'),index=True)
    contact_id: Mapped[str|None]=mapped_column(ForeignKey('company_hr_contacts.id'))
    actor_id: Mapped[str]=mapped_column(ForeignKey('users.id'))
    event_type: Mapped[str]=mapped_column(String(40))
    notes: Mapped[str]=mapped_column(Text)


class JobOpening(Scoped, Base):
    __tablename__='company_job_openings'
    company_id: Mapped[str]=mapped_column(ForeignKey('companies.id'),index=True)
    job_title: Mapped[str]=mapped_column(String(200))
    job_code: Mapped[str]=mapped_column(String(60))
    description: Mapped[str]=mapped_column(Text)
    employment_type: Mapped[str]=mapped_column(String(30),default='full_time')
    work_arrangement: Mapped[str]=mapped_column(String(30),default='onsite')
    fixed_compensation: Mapped[Decimal]=mapped_column(Numeric(14,2),default=0)
    variable_compensation: Mapped[Decimal]=mapped_column(Numeric(14,2),default=0)
    currency: Mapped[str]=mapped_column(String(3),default='INR')
    service_agreement: Mapped[str|None]=mapped_column(Text)
    vacancies: Mapped[int]
    application_deadline: Mapped[datetime]=mapped_column(DateTime(timezone=True))
    recruitment_process: Mapped[str]=mapped_column(Text,default='')
    required_documents: Mapped[list]=mapped_column(JSON,default=list)
    requirements: Mapped[dict]=mapped_column(JSON,default=dict)
    status: Mapped[str]=mapped_column(String(30),default='draft')
    record_version: Mapped[int]=mapped_column(default=1)
    __table_args__=(UniqueConstraint('institution_id','company_id','job_code'),CheckConstraint('fixed_compensation >= 0 AND variable_compensation >= 0 AND vacancies > 0'))


class JobLocation(Scoped, Base):
    __tablename__='job_opening_locations'
    job_opening_id: Mapped[str]=mapped_column(ForeignKey('company_job_openings.id'))
    city: Mapped[str]=mapped_column(String(120))
    __table_args__=(UniqueConstraint('job_opening_id','city'),)


class JobSkill(Scoped, Base):
    __tablename__='job_opening_skills'
    job_opening_id: Mapped[str]=mapped_column(ForeignKey('company_job_openings.id'))
    name: Mapped[str]=mapped_column(String(120))
    required: Mapped[bool]=mapped_column(default=True)


add_columns(Drive, {'mode':String(30),'venue':String(200),'application_start':DateTime(timezone=True),'application_end':DateTime(timezone=True),'record_version':__import__('sqlalchemy').Integer,'published_at':DateTime(timezone=True),'cancel_reason':Text})
add_columns(Drive, {'approved_at':DateTime(timezone=True)})
setattr(Drive,'approved_by',fk('users.id'))
for key,target in {'hr_contact_id':'company_hr_contacts.id','relationship_owner_id':'users.id','coordinator_id':'users.id','created_by':'users.id','updated_by':'users.id','published_by':'users.id','cancelled_by':'users.id','campus_id':'campuses.id'}.items():
    setattr(Drive,key,fk(target))
setattr(JobRole,'job_opening_id',fk('company_job_openings.id'))


class DriveEvent(Scoped, Base):
    __tablename__='recruitment_drive_events'
    drive_id: Mapped[str]=mapped_column(ForeignKey('recruitment_drives.id'),index=True)
    actor_id: Mapped[str]=mapped_column(ForeignKey('users.id'))
    event_type: Mapped[str]=mapped_column(String(40))
    detail: Mapped[dict]=mapped_column(JSON)


class DriveStatusEvent(Scoped, Base):
    __tablename__='recruitment_drive_status_events'
    drive_id: Mapped[str]=mapped_column(ForeignKey('recruitment_drives.id'))
    previous_status: Mapped[str]=mapped_column(String(30))
    status: Mapped[str]=mapped_column(String(30))
    actor_id: Mapped[str]=mapped_column(ForeignKey('users.id'))


class RuleSet(Scoped, Base):
    __tablename__='eligibility_rule_sets'
    name: Mapped[str]=mapped_column(String(160))
    company_id: Mapped[str|None]=mapped_column(ForeignKey('companies.id'))
    job_role_id: Mapped[str|None]=mapped_column(ForeignKey('drive_job_roles.id'))
    is_template: Mapped[bool]=mapped_column(default=False)
    created_by: Mapped[str]=mapped_column(ForeignKey('users.id'))


setattr(EligibilityRule,'rule_set_id',fk('eligibility_rule_sets.id'))
setattr(EligibilityRule,'created_by',fk('users.id'))
setattr(EligibilityRule,'restored_from_id',fk('drive_eligibility_rules.id'))
add_columns(EligibilityRule,{'draft':Boolean})
EligibilityRule.__table__.c.job_role_id.nullable = True
EligibilityRule.__table__.append_constraint(UniqueConstraint('rule_set_id','version',name='uq_ruleset_version'))


class Condition(Scoped, Base):
    __tablename__='eligibility_conditions'
    rule_version_id: Mapped[str]=mapped_column(ForeignKey('drive_eligibility_rules.id'),index=True)
    path: Mapped[str]=mapped_column(String(200))
    field: Mapped[str]=mapped_column(String(80))
    operator: Mapped[str]=mapped_column(String(30))
    value: Mapped[dict]=mapped_column(JSON)


add_columns(Evaluation,{'facts':JSON,'student_record_version':__import__('sqlalchemy').Integer,'evaluated_at':DateTime(timezone=True)})
setattr(Application,'eligibility_evaluation_id',fk('student_eligibility_evaluations.id'))


class EvaluationDetail(Scoped, Base):
    __tablename__='eligibility_evaluation_details'
    evaluation_id: Mapped[str]=mapped_column(ForeignKey('student_eligibility_evaluations.id'),index=True)
    condition_path: Mapped[str]=mapped_column(String(200))
    outcome: Mapped[str]=mapped_column(String(30))
    explanation: Mapped[str]=mapped_column(String(1000))


class Shortlist(Scoped, Base):
    __tablename__='recruitment_shortlists'
    name: Mapped[str]=mapped_column(String(160))
    job_role_id: Mapped[str]=mapped_column(ForeignKey('drive_job_roles.id'))
    rule_version_id: Mapped[str]=mapped_column(ForeignKey('drive_eligibility_rules.id'))
    finalized: Mapped[bool]=mapped_column(default=False)
    created_by: Mapped[str]=mapped_column(ForeignKey('users.id'))


class ShortlistMember(Scoped, Base):
    __tablename__='recruitment_shortlist_members'
    shortlist_id: Mapped[str]=mapped_column(ForeignKey('recruitment_shortlists.id'))
    student_id: Mapped[str]=mapped_column(ForeignKey('students.id'),index=True)
    evaluation_id: Mapped[str]=mapped_column(ForeignKey('student_eligibility_evaluations.id'))
    removed: Mapped[bool]=mapped_column(default=False)
    removal_reason: Mapped[str|None]=mapped_column(String(500))
    __table_args__=(UniqueConstraint('shortlist_id','student_id'),)


class CalendarResource(Scoped, Base):
    __tablename__='calendar_resources'
    name: Mapped[str]=mapped_column(String(160))
    kind: Mapped[str]=mapped_column(String(40),default='venue')
    capacity: Mapped[int|None]
    __table_args__=(UniqueConstraint('institution_id','name'),)


class CalendarEvent(Scoped, Base):
    __tablename__='calendar_events'
    drive_id: Mapped[str]=mapped_column(ForeignKey('recruitment_drives.id'),index=True)
    title: Mapped[str]=mapped_column(String(200))
    event_type: Mapped[str]=mapped_column(String(50))
    starts_at: Mapped[datetime]=mapped_column(DateTime(timezone=True),index=True)
    ends_at: Mapped[datetime]=mapped_column(DateTime(timezone=True))
    coordinator_id: Mapped[str|None]=mapped_column(ForeignKey('users.id'))
    hr_contact_id: Mapped[str|None]=mapped_column(ForeignKey('company_hr_contacts.id'))
    department_ids: Mapped[list]=mapped_column(JSON,default=list)
    resource_ids: Mapped[list]=mapped_column(JSON,default=list)
    status: Mapped[str]=mapped_column(String(30),default='scheduled')
    record_version: Mapped[int]=mapped_column(default=1)
    __table_args__=(CheckConstraint('ends_at > starts_at'),)


class RescheduleProposal(Scoped, Base):
    __tablename__='calendar_reschedule_proposals'
    event_id: Mapped[str]=mapped_column(ForeignKey('calendar_events.id'))
    actor_id: Mapped[str]=mapped_column(ForeignKey('users.id'))
    expected_version: Mapped[int]
    starts_at: Mapped[datetime]=mapped_column(DateTime(timezone=True))
    ends_at: Mapped[datetime]=mapped_column(DateTime(timezone=True))
    expires_at: Mapped[datetime]=mapped_column(DateTime(timezone=True))
    used: Mapped[bool]=mapped_column(default=False)


class ExportJob(Scoped, Base):
    __tablename__='export_jobs'
    actor_id: Mapped[str]=mapped_column(ForeignKey('users.id'))
    shortlist_id: Mapped[str|None]=mapped_column(ForeignKey('recruitment_shortlists.id'))
    request_data: Mapped[dict]=mapped_column(JSON)
    status: Mapped[str]=mapped_column(String(30),default='queued')
    storage_key: Mapped[str|None]=mapped_column(String(100))
    filename: Mapped[str]=mapped_column(String(200))
    row_count: Mapped[int]=mapped_column(default=0)
    error: Mapped[str|None]=mapped_column(String(500))
    expires_at: Mapped[datetime]=mapped_column(DateTime(timezone=True))


class ExportAudit(Scoped, Base):
    __tablename__='export_audit_logs'
    export_job_id: Mapped[str]=mapped_column(ForeignKey('export_jobs.id'))
    actor_id: Mapped[str]=mapped_column(ForeignKey('users.id'))
    company_id: Mapped[str]=mapped_column(ForeignKey('companies.id'))
    rule_version_id: Mapped[str]=mapped_column(ForeignKey('drive_eligibility_rules.id'))
    fields: Mapped[list]=mapped_column(JSON)
    row_count: Mapped[int]


class ExportTemplate(Scoped, Base):
    __tablename__='company_export_templates'
    company_id: Mapped[str]=mapped_column(ForeignKey('companies.id'))
    name: Mapped[str]=mapped_column(String(160))
    fields: Mapped[list]=mapped_column(JSON)


class CompanySavedFilter(Scoped, Base):
    __tablename__='company_saved_filters'
    user_id: Mapped[str]=mapped_column(ForeignKey('users.id'))
    name: Mapped[str]=mapped_column(String(160))
    filters: Mapped[dict]=mapped_column(JSON)

# CRM workspaces extend the existing companies, contacts and relationship events.
add_columns(Company, {'description': Text, 'address': Text, 'notes': Text, 'tags': String(1000), 'hiring_status': String(30)})
add_columns(HR, {'alternate_email': String(254), 'office_phone': String(30), 'extension': String(15),
    'linkedin_url': String(300), 'tags': String(1000), 'notes': Text})
setattr(HR, 'assigned_owner_id', fk('users.id'))
add_columns(RelationshipEvent, {'details': JSON, 'occurred_at': DateTime(timezone=True), 'request_key': String(80)})
RelationshipEvent.__table__.append_constraint(UniqueConstraint('institution_id','actor_id','request_key', name='uq_crm_activity_request'))

class CRMFollowUp(Scoped, Base):
    __tablename__='crm_follow_ups'
    company_id: Mapped[str]=mapped_column(ForeignKey('companies.id'))
    contact_id: Mapped[str|None]=mapped_column(ForeignKey('company_hr_contacts.id'))
    drive_id: Mapped[str|None]=mapped_column(ForeignKey('recruitment_drives.id'))
    title: Mapped[str]=mapped_column(String(200))
    due_at: Mapped[datetime]=mapped_column(DateTime(timezone=True))
    assigned_to: Mapped[str]=mapped_column(ForeignKey('users.id'))
    created_by: Mapped[str]=mapped_column(ForeignKey('users.id'))
    priority: Mapped[str]=mapped_column(String(20),default='normal')
    channel: Mapped[str]=mapped_column(String(20),default='phone')
    notes: Mapped[str]=mapped_column(Text,default='')
    reminder_minutes: Mapped[int|None]
    reminder_state: Mapped[str]=mapped_column(String(20),default='pending')
    reminder_delivered_at: Mapped[datetime|None]=mapped_column(DateTime(timezone=True))
    status: Mapped[str]=mapped_column(String(20),default='pending')
    completed_at: Mapped[datetime|None]=mapped_column(DateTime(timezone=True))
    completed_by: Mapped[str|None]=mapped_column(ForeignKey('users.id'))
    record_version: Mapped[int]=mapped_column(default=1)
    source_event_id: Mapped[str|None]=mapped_column(ForeignKey('company_relationship_events.id'),unique=True)
    __table_args__=(Index('ix_crm_follow_scope_due','institution_id','status','due_at'),
        Index('ix_crm_follow_owner','institution_id','assigned_to','due_at'),
        CheckConstraint("status IN ('pending','completed','cancelled')"),
        CheckConstraint('reminder_minutes IS NULL OR reminder_minutes BETWEEN 0 AND 10080'))

# Phase 2.A additive selection governance.
add_columns(RuleSet, {'archived_at': DateTime(timezone=True)})
add_columns(Shortlist, {'record_version': __import__('sqlalchemy').Integer, 'approved_at': DateTime(timezone=True)})
setattr(Shortlist, 'approved_by', fk('users.id'))
add_columns(ShortlistMember, {'override_reason': String(1000)})
setattr(ShortlistMember, 'override_by', fk('users.id'))
class ShortlistEvent(Scoped, Base):
    __tablename__='recruitment_shortlist_events'
    shortlist_id: Mapped[str]=mapped_column(ForeignKey('recruitment_shortlists.id'),index=True)
    actor_id: Mapped[str]=mapped_column(ForeignKey('users.id'))
    action: Mapped[str]=mapped_column(String(40))
    detail: Mapped[dict]=mapped_column(JSON)

add_columns(Application, {'submission_key': String(128)})
Index('uq_application_submission_key',Application.student_id,Application.submission_key,unique=True)
add_columns(ExportJob, {'progress_count': __import__('sqlalchemy').Integer})

# Guided company/contact entry fields.
add_columns(Company, {'contact_email': String(254), 'contact_phone': String(30), 'city': String(100), 'state': String(100), 'country': String(100), 'postal_code': String(20)})
add_columns(HR, {'reporting_to': String(160), 'availability': String(500)})
