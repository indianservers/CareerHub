from sqlalchemy import String, Text, JSON, ForeignKey, UniqueConstraint, CheckConstraint, DateTime
from sqlalchemy.orm import Mapped, mapped_column
from ..core import Base
from ..models import Scoped


class PoolDrive(Scoped, Base):
    __tablename__ = 'pool_drive_settings'
    drive_id: Mapped[str] = mapped_column(ForeignKey('recruitment_drives.id'), unique=True)
    code: Mapped[str] = mapped_column(String(60))
    description: Mapped[str] = mapped_column(Text, default='')
    job_title: Mapped[str] = mapped_column(String(200))
    eligibility: Mapped[dict] = mapped_column(JSON, default=dict)
    stages: Mapped[list] = mapped_column(JSON, default=list)
    open_colleges: Mapped[bool] = mapped_column(default=False)
    registration_token: Mapped[str] = mapped_column(String(80), unique=True)
    form_version_id: Mapped[str | None] = mapped_column(ForeignKey('form_versions.id'))
    __table_args__ = (UniqueConstraint('institution_id', 'code'),)


class College(Scoped, Base):
    __tablename__ = 'pool_colleges'
    name: Mapped[str] = mapped_column(String(200))
    code: Mapped[str] = mapped_column(String(60))
    university: Mapped[str] = mapped_column(String(200), default='')
    state: Mapped[str] = mapped_column(String(100), default='')
    __table_args__ = (UniqueConstraint('institution_id', 'code'),)


class Participation(Scoped, Base):
    __tablename__ = 'drive_participating_colleges'
    drive_id: Mapped[str] = mapped_column(ForeignKey('pool_drive_settings.id'))
    college_id: Mapped[str] = mapped_column(ForeignKey('pool_colleges.id'))
    status: Mapped[str] = mapped_column(String(30), default='invited')
    coordinator: Mapped[str] = mapped_column(String(254), default='')
    capacity: Mapped[int | None]
    __table_args__ = (UniqueConstraint('drive_id', 'college_id'), CheckConstraint('capacity IS NULL OR capacity > 0'), CheckConstraint("status IN ('invited','approved','rejected')"))


class ExternalCandidate(Scoped, Base):
    __tablename__ = 'external_candidates'
    full_name: Mapped[str] = mapped_column(String(200))
    email: Mapped[str] = mapped_column(String(254))
    mobile: Mapped[str] = mapped_column(String(30), default='')
    college_id: Mapped[str] = mapped_column(ForeignKey('pool_colleges.id'))
    profile: Mapped[dict] = mapped_column(JSON, default=dict)
    verified_at: Mapped[object | None] = mapped_column(DateTime(timezone=True))
    review_status: Mapped[str] = mapped_column(String(30), default='pending')
    __table_args__ = (UniqueConstraint('institution_id', 'email'),)


class PoolApplication(Scoped, Base):
    __tablename__ = 'pool_drive_applications'
    drive_id: Mapped[str] = mapped_column(ForeignKey('pool_drive_settings.id'), index=True)
    external_id: Mapped[str | None] = mapped_column(ForeignKey('external_candidates.id'), index=True)
    student_id: Mapped[str | None] = mapped_column(ForeignKey('students.id'), index=True)
    stage: Mapped[str] = mapped_column(String(30), default='verification_pending', index=True)
    eligibility: Mapped[dict] = mapped_column(JSON, default=dict)
    record_version: Mapped[int] = mapped_column(default=1)
    __table_args__ = (
        CheckConstraint('(external_id IS NOT NULL AND student_id IS NULL) OR (external_id IS NULL AND student_id IS NOT NULL)'),
        UniqueConstraint('drive_id', 'external_id'), UniqueConstraint('drive_id', 'student_id'),
        CheckConstraint("stage IN ('registered','verification_pending','eligible','shortlisted','assessment','interview','selected','offered','joined','ineligible','rejected','withdrawn','no_show')"),
    )


class RecruitmentAudit(Scoped, Base):
    __tablename__ = 'recruitment_audit_events'
    application_id: Mapped[str | None] = mapped_column(ForeignKey('pool_drive_applications.id'))
    actor_id: Mapped[str | None] = mapped_column(ForeignKey('users.id'))
    event: Mapped[str] = mapped_column(String(60))
    detail: Mapped[dict] = mapped_column(JSON, default=dict)


class Form(Scoped, Base):
    __tablename__ = 'form_definitions'
    title: Mapped[str] = mapped_column(String(200))
    description: Mapped[str] = mapped_column(Text, default='')
    draft: Mapped[list] = mapped_column(JSON, default=list)
    settings: Mapped[dict] = mapped_column(JSON, default=dict)
    record_version: Mapped[int] = mapped_column(default=1)
    public_token: Mapped[str] = mapped_column(String(80), unique=True)
    published_version: Mapped[int | None]
    created_by: Mapped[str] = mapped_column(ForeignKey('users.id'))


class FormVersion(Scoped, Base):
    __tablename__ = 'form_versions'
    form_id: Mapped[str] = mapped_column(ForeignKey('form_definitions.id'))
    version: Mapped[int]
    fields: Mapped[list] = mapped_column(JSON)
    settings: Mapped[dict] = mapped_column(JSON)
    __table_args__ = (UniqueConstraint('form_id', 'version'),)


class FormResponse(Scoped, Base):
    __tablename__ = 'form_responses'
    version_id: Mapped[str] = mapped_column(ForeignKey('form_versions.id'), index=True)
    form_id: Mapped[str] = mapped_column(ForeignKey('form_definitions.id'), index=True)
    fingerprint: Mapped[str | None] = mapped_column(String(64))
    campaign_id: Mapped[str | None] = mapped_column(ForeignKey('form_campaigns.id'))
    candidate_id: Mapped[str | None] = mapped_column(ForeignKey('external_candidates.id'))
    application_id: Mapped[str | None] = mapped_column(ForeignKey('pool_drive_applications.id'))
    values: Mapped[dict] = mapped_column(JSON)
    status: Mapped[str] = mapped_column(String(30), default='pending')
    elapsed_seconds: Mapped[int | None]
    __table_args__ = (UniqueConstraint('form_id', 'fingerprint'),)


class SavedView(Scoped, Base):
    __tablename__ = 'pool_saved_views'
    user_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    module: Mapped[str] = mapped_column(String(30))
    name: Mapped[str] = mapped_column(String(100))
    filters: Mapped[dict] = mapped_column(JSON)
    __table_args__ = (UniqueConstraint('user_id', 'module', 'name'),)


class Campaign(Scoped, Base):
    __tablename__ = 'form_campaigns'
    form_id: Mapped[str] = mapped_column(ForeignKey('form_definitions.id'))
    name: Mapped[str] = mapped_column(String(200))
    token: Mapped[str] = mapped_column(String(80), unique=True)
    active: Mapped[bool] = mapped_column(default=True)


class CandidateSession(Scoped, Base):
    __tablename__ = 'external_candidate_sessions'
    candidate_id: Mapped[str] = mapped_column(ForeignKey('external_candidates.id'), index=True)
    digest: Mapped[str] = mapped_column(String(64), unique=True)
    expires: Mapped[object] = mapped_column(DateTime(timezone=True))


class Verification(Scoped, Base):
    __tablename__ = 'registration_verifications'
    candidate_id: Mapped[str] = mapped_column(ForeignKey('external_candidates.id'))
    digest: Mapped[str] = mapped_column(String(64), unique=True)
    expires: Mapped[object] = mapped_column(DateTime(timezone=True))
    used: Mapped[bool] = mapped_column(default=False)
    encrypted_token: Mapped[str | None] = mapped_column(Text)
    delivery_status: Mapped[str] = mapped_column(String(30), default='queued')
