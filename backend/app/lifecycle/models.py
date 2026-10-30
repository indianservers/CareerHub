"""Additive lifecycle data on the existing recruitment and student tables."""
from datetime import datetime
from decimal import Decimal
from sqlalchemy import String, Text, JSON, Numeric, DateTime, Date, Integer, Boolean, ForeignKey, UniqueConstraint, CheckConstraint, Index
from sqlalchemy.orm import Mapped, mapped_column
from ..core import Base
from ..models import Scoped
from ..student360.models import add_columns, fk
from ..student360.placement_models import Drive, InterviewRound, Interview, Attendance, Assessment, Offer, Application, Evaluation

add_columns(Drive, {'description':Text, 'academic_year':String(20), 'eligible_batch_ids':JSON, 'meeting_url':String(500), 'internal_notes':Text})
setattr(Drive, 'assistant_id', fk('users.id'))
add_columns(InterviewRound, {'assessment_type':String(40), 'duration_minutes':Integer, 'maximum_score':Numeric(8,3), 'passing_score':Numeric(8,3), 'rubric':JSON, 'record_version':Integer, 'status':String(30)})
InterviewRound.__table__.append_constraint(UniqueConstraint('job_role_id','sequence',name='uq_round_sequence'))
add_columns(Interview, {'ends_at':DateTime(timezone=True), 'venue':String(200), 'meeting_url':String(500), 'interviewer_name':String(160), 'resource_ids':JSON, 'status':String(30)})
setattr(Interview, 'interviewer_id', fk('users.id'))
setattr(Interview, 'calendar_event_id', fk('calendar_events.id'))
Index('ix_interview_student_schedule', Interview.institution_id, Interview.student_id, Interview.scheduled_at)
add_columns(Attendance, {'record_version':Integer})
setattr(Attendance, 'recorded_by', fk('users.id'))
setattr(Assessment, 'interview_id', fk('student_interviews.id'))
setattr(Assessment, 'round_id', fk('interview_rounds.id'))
add_columns(Assessment, {'result':String(30)})
add_columns(Offer, {'status':String(30), 'offered_location':String(200), 'fixed_compensation':Numeric(14,2), 'variable_compensation':Numeric(14,2), 'joining_bonus':Numeric(14,2), 'benefits':Text, 'service_agreement':Text, 'joining_date':Date, 'acceptance_deadline':DateTime(timezone=True), 'authorized_notes':Text})
setattr(Offer, 'created_by', fk('users.id'))
setattr(Offer, 'approved_by', fk('users.id'))
setattr(Offer, 'released_by', fk('users.id'))
Index('ix_offer_student_status', Offer.institution_id, Offer.student_id, Offer.status)

class AttendanceEvent(Scoped, Base):
    __tablename__ = 'interview_attendance_events'
    interview_id: Mapped[str] = mapped_column(ForeignKey('student_interviews.id'), index=True)
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    previous_status: Mapped[str | None] = mapped_column(String(30))
    status: Mapped[str] = mapped_column(String(30))
    reason: Mapped[str | None] = mapped_column(Text)

class InterviewEvaluation(Scoped, Base):
    __tablename__ = 'interview_evaluations'
    interview_id: Mapped[str] = mapped_column(ForeignKey('student_interviews.id'), index=True)
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    scores: Mapped[dict] = mapped_column(JSON)
    total_score: Mapped[Decimal] = mapped_column(Numeric(8,3))
    factual_notes: Mapped[str | None] = mapped_column(Text)
    confidential_comments: Mapped[str | None] = mapped_column(Text)
    recommendation: Mapped[str] = mapped_column(String(30))
    comments_released: Mapped[bool] = mapped_column(default=False)
    supersedes_id: Mapped[str | None] = mapped_column(ForeignKey('interview_evaluations.id'))

class InterviewScheduleEvent(Scoped, Base):
    __tablename__ = 'interview_schedule_events'
    interview_id: Mapped[str] = mapped_column(ForeignKey('student_interviews.id'), index=True)
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    before_values: Mapped[dict] = mapped_column(JSON)
    after_values: Mapped[dict] = mapped_column(JSON)

class AttendanceToken(Scoped, Base):
    __tablename__ = 'interview_checkin_tokens'
    interview_id: Mapped[str] = mapped_column(ForeignKey('student_interviews.id'))
    student_id: Mapped[str] = mapped_column(ForeignKey('students.id'))
    nonce_hash: Mapped[str] = mapped_column(String(64), unique=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

class OfferEvent(Scoped, Base):
    __tablename__ = 'offer_status_events'
    offer_id: Mapped[str] = mapped_column(ForeignKey('student_offers.id'), index=True)
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    previous_status: Mapped[str | None] = mapped_column(String(30))
    status: Mapped[str] = mapped_column(String(30))
    detail: Mapped[dict] = mapped_column(JSON, default=dict)

class OfferLetter(Scoped, Base):
    __tablename__ = 'offer_letters'
    offer_id: Mapped[str] = mapped_column(ForeignKey('student_offers.id'), index=True)
    version: Mapped[int]
    filename: Mapped[str] = mapped_column(String(200))
    storage_key: Mapped[str] = mapped_column(String(100))
    checksum: Mapped[str] = mapped_column(String(64))
    size_bytes: Mapped[int]
    uploaded_by: Mapped[str] = mapped_column(ForeignKey('users.id'))
    __table_args__ = (UniqueConstraint('offer_id','version'),)

class PlacementPolicy(Scoped, Base):
    __tablename__ = 'placement_policy_versions'
    version: Mapped[int]
    name: Mapped[str] = mapped_column(String(160))
    rules: Mapped[dict] = mapped_column(JSON)
    created_by: Mapped[str] = mapped_column(ForeignKey('users.id'))
    __table_args__ = (UniqueConstraint('institution_id','version'),)

class PolicyException(Scoped, Base):
    __tablename__ = 'placement_policy_exceptions'
    policy_id: Mapped[str] = mapped_column(ForeignKey('placement_policy_versions.id'))
    student_id: Mapped[str] = mapped_column(ForeignKey('students.id'), index=True)
    job_role_id: Mapped[str | None] = mapped_column(ForeignKey('drive_job_roles.id'))
    rule_keys: Mapped[list] = mapped_column(JSON)
    reason: Mapped[str] = mapped_column(Text)
    approved_by: Mapped[str] = mapped_column(ForeignKey('users.id'))
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))

class BulkOperation(Scoped, Base):
    __tablename__ = 'placement_bulk_operations'
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    kind: Mapped[str] = mapped_column(String(40))
    drive_id: Mapped[str] = mapped_column(ForeignKey('recruitment_drives.id'))
    payload: Mapped[dict] = mapped_column(JSON)
    preview: Mapped[list] = mapped_column(JSON)
    status: Mapped[str] = mapped_column(String(30), default='preview')
    result: Mapped[dict | None] = mapped_column(JSON)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    idempotency_key: Mapped[str] = mapped_column(String(80))
    __table_args__ = (UniqueConstraint('institution_id','actor_id','idempotency_key'),)

class NotificationEvent(Scoped, Base):
    __tablename__ = 'placement_notification_events'
    event_type: Mapped[str] = mapped_column(String(60))
    entity_id: Mapped[str] = mapped_column(String(36))
    payload: Mapped[dict] = mapped_column(JSON)
    status: Mapped[str] = mapped_column(String(30), default='pending_provider')

class DriveAttachment(Scoped, Base):
    __tablename__ = 'drive_attachments'
    drive_id: Mapped[str] = mapped_column(ForeignKey('recruitment_drives.id'))
    filename: Mapped[str] = mapped_column(String(200))
    storage_key: Mapped[str] = mapped_column(String(100))
    checksum: Mapped[str] = mapped_column(String(64))
    shared_with_students: Mapped[bool] = mapped_column(default=False)
    uploaded_by: Mapped[str] = mapped_column(ForeignKey('users.id'))

class CommunicationDraft(Scoped, Base):
    __tablename__ = 'placement_communication_drafts'
    drive_id: Mapped[str] = mapped_column(ForeignKey('recruitment_drives.id'))
    subject: Mapped[str] = mapped_column(String(200))
    body: Mapped[str] = mapped_column(Text)
    channel: Mapped[str] = mapped_column(String(20))
    student_ids: Mapped[list] = mapped_column(JSON)
    status: Mapped[str] = mapped_column(String(20),default='draft')
    created_by: Mapped[str] = mapped_column(ForeignKey('users.id'))
    approved_by: Mapped[str | None] = mapped_column(ForeignKey('users.id'))

Index('ix_application_drive_status', Application.institution_id,Application.job_role_id,Application.status)
Index('ix_evaluation_latest', Evaluation.institution_id,Evaluation.rule_id,Evaluation.student_id,Evaluation.evaluated_at.desc())
Index('ix_eligibility_analytics_cover',Evaluation.institution_id,Evaluation.rule_id,Evaluation.student_id,Evaluation.evaluated_at.desc(),Evaluation.id,postgresql_include=['outcome'])
Index('ix_interview_round_status', Interview.institution_id,Interview.round_id,Interview.status)
InterviewRound.__table__.append_constraint(CheckConstraint('sequence > 0 AND duration_minutes BETWEEN 5 AND 1440 AND maximum_score > 0 AND passing_score BETWEEN 0 AND maximum_score',name='ck_round_parameters'))
Interview.__table__.append_constraint(CheckConstraint('ends_at > scheduled_at',name='ck_interview_schedule'))
Offer.__table__.append_constraint(CheckConstraint('annual_ctc > 0 AND fixed_compensation >= 0 AND variable_compensation >= 0 AND joining_bonus >= 0',name='ck_offer_compensation'))
