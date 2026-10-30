"""Placement relationships on the existing CRM, calendar and durable outbox."""
from datetime import datetime
from sqlalchemy import String,Text,JSON,DateTime,ForeignKey,UniqueConstraint,Boolean,Index
from sqlalchemy.orm import Mapped,mapped_column
from ..core import Base
from ..models import Scoped,Company
from ..student360.models import add_columns,fk
from ..operations.models import HR,RelationshipEvent,CRMFollowUp,CalendarEvent
from ..communications.models import MessageDelivery,MessageTemplate

class Opportunity(Scoped,Base):
    __tablename__='placement_opportunities'
    company_id:Mapped[str]=mapped_column(ForeignKey('companies.id'),index=True)
    title:Mapped[str]=mapped_column(String(200))
    contact_ids:Mapped[list]=mapped_column(JSON,default=list)
    requirement_id:Mapped[str|None]=mapped_column(ForeignKey('hiring_requirements.id'))
    shortlist_id:Mapped[str|None]=mapped_column(ForeignKey('recruitment_shortlists.id'))
    owner_id:Mapped[str]=mapped_column(ForeignKey('users.id'),index=True)
    stage:Mapped[str]=mapped_column(String(30),default='researching',index=True)
    next_action:Mapped[str]=mapped_column(String(500),default='')
    due_at:Mapped[datetime|None]=mapped_column(DateTime(timezone=True))
    closure_reason:Mapped[str|None]=mapped_column(Text)
    notes:Mapped[str]=mapped_column(Text,default='')
    attribution:Mapped[dict]=mapped_column(JSON,default=dict)
    drive_id:Mapped[str|None]=mapped_column(ForeignKey('recruitment_drives.id'),unique=True)
    created_by:Mapped[str]=mapped_column(ForeignKey('users.id'))
    record_version:Mapped[int]=mapped_column(default=1)
    demo:Mapped[bool]=mapped_column(default=False)

class Submission(Scoped,Base):
    __tablename__='placement_candidate_submissions'
    opportunity_id:Mapped[str]=mapped_column(ForeignKey('placement_opportunities.id'),index=True)
    shortlist_id:Mapped[str]=mapped_column(ForeignKey('recruitment_shortlists.id'))
    created_by:Mapped[str]=mapped_column(ForeignKey('users.id'))
    snapshot:Mapped[dict]=mapped_column(JSON)
    export_job_id:Mapped[str|None]=mapped_column(ForeignKey('export_jobs.id'))
    status:Mapped[str]=mapped_column(String(30),default='preview')
    revoked_at:Mapped[datetime|None]=mapped_column(DateTime(timezone=True))

class Draft(Scoped,Base):
    __tablename__='placement_outreach_drafts'
    opportunity_id:Mapped[str]=mapped_column(ForeignKey('placement_opportunities.id'),index=True)
    actor_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    purpose:Mapped[str]=mapped_column(String(40))
    contact_ids:Mapped[list]=mapped_column(JSON)
    subject:Mapped[str]=mapped_column(String(200))
    body:Mapped[str]=mapped_column(Text)
    template_id:Mapped[str|None]=mapped_column(ForeignKey('communication_templates.id'))
    submission_id:Mapped[str|None]=mapped_column(ForeignKey('placement_candidate_submissions.id'))
    meeting_id:Mapped[str|None]=mapped_column(ForeignKey('calendar_events.id',use_alter=True,name='fk_outreach_draft_meeting'))
    status:Mapped[str]=mapped_column(String(30),default='draft')
    review_notes:Mapped[str]=mapped_column(Text,default='')
    record_version:Mapped[int]=mapped_column(default=1)

class Approval(Scoped,Base):
    __tablename__='placement_outreach_approvals'
    draft_id:Mapped[str]=mapped_column(ForeignKey('placement_outreach_drafts.id'),index=True)
    draft_version:Mapped[int]
    actor_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    fingerprint:Mapped[str]=mapped_column(String(64))
    snapshot:Mapped[dict]=mapped_column(JSON)
    reason:Mapped[str]=mapped_column(String(2000))
    __table_args__=(UniqueConstraint('draft_id','draft_version'),)

class MessageEvent(Scoped,Base):
    __tablename__='placement_message_events'
    delivery_id:Mapped[str]=mapped_column(ForeignKey('communication_deliveries.id'),index=True)
    identity:Mapped[str]=mapped_column(String(200))
    kind:Mapped[str]=mapped_column(String(40))
    evidence:Mapped[dict]=mapped_column(JSON,default=dict)
    __table_args__=(UniqueConstraint('institution_id','identity'),)

class Watchlist(Scoped,Base):
    __tablename__='placement_watchlists'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'),index=True)
    kind:Mapped[str]=mapped_column(String(30))
    target_id:Mapped[str]=mapped_column(String(36))
    label:Mapped[str]=mapped_column(String(200))
    frequency_hours:Mapped[int]=mapped_column(default=24)
    paused:Mapped[bool]=mapped_column(default=False)
    in_app:Mapped[bool]=mapped_column(default=True)
    digest:Mapped[bool]=mapped_column(default=False)
    baseline:Mapped[dict]=mapped_column(JSON,default=dict)
    checked_at:Mapped[datetime|None]=mapped_column(DateTime(timezone=True))
    next_check_at:Mapped[datetime]=mapped_column(DateTime(timezone=True),index=True)
    failures:Mapped[int]=mapped_column(default=0)
    error:Mapped[str|None]=mapped_column(String(500))
    record_version:Mapped[int]=mapped_column(default=1)
    __table_args__=(UniqueConstraint('institution_id','user_id','kind','target_id'),)

class Alert(Scoped,Base):
    __tablename__='placement_discovery_alerts'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'),index=True)
    watchlist_id:Mapped[str|None]=mapped_column(ForeignKey('placement_watchlists.id'))
    identity:Mapped[str]=mapped_column(String(64))
    title:Mapped[str]=mapped_column(String(200))
    evidence:Mapped[dict]=mapped_column(JSON)
    read_at:Mapped[datetime|None]=mapped_column(DateTime(timezone=True))
    __table_args__=(UniqueConstraint('institution_id','user_id','identity'),)

add_columns(Company,{'do_not_contact':Boolean})
add_columns(HR,{'do_not_contact':Boolean})
setattr(RelationshipEvent,'opportunity_id',fk('placement_opportunities.id'))
setattr(CRMFollowUp,'opportunity_id',mapped_column(ForeignKey('placement_opportunities.id',use_alter=True,name='fk_followup_outreach_opportunity'),nullable=True))
CRMFollowUp.__table__.c.assigned_to.nullable=True
CalendarEvent.__table__.c.drive_id.nullable=True
setattr(CalendarEvent,'opportunity_id',fk('placement_opportunities.id'))
setattr(CalendarEvent,'company_id',fk('companies.id'))
add_columns(CalendarEvent,{'timezone':String(80),'participants':JSON,'location':String(500),'notes':Text,'outcome':Text,'invitation_state':String(40),'request_key':String(100)})
CalendarEvent.__table__.append_constraint(UniqueConstraint('institution_id','request_key',name='uq_outreach_meeting_request'))
MessageDelivery.__table__.c.student_id.nullable=True
setattr(MessageDelivery,'outreach_draft_id',fk('placement_outreach_drafts.id'))
setattr(MessageDelivery,'contact_id',fk('company_hr_contacts.id'))
setattr(MessageDelivery,'alert_id',fk('placement_discovery_alerts.id'))
add_columns(MessageTemplate,{'purpose':String(40)})
Index('ix_outreach_due',Opportunity.institution_id,Opportunity.stage,Opportunity.due_at)
