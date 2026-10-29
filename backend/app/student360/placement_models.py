"""Future recruitment entities. Phase 1.A exposes history, never simulated workflow actions."""
from datetime import datetime, date
from decimal import Decimal
from sqlalchemy import String, ForeignKey, JSON, Date, DateTime, Numeric, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column
from ..core import Base
from ..models import Scoped
from .models import Owned


class Drive(Scoped, Base):
    __tablename__ = 'recruitment_drives'
    company_id: Mapped[str] = mapped_column(ForeignKey('companies.id'))
    title: Mapped[str] = mapped_column(String(200))
    scheduled_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    status: Mapped[str] = mapped_column(String(30), default='draft')


class JobRole(Scoped, Base):
    __tablename__ = 'drive_job_roles'
    drive_id: Mapped[str] = mapped_column(ForeignKey('recruitment_drives.id'))
    title: Mapped[str] = mapped_column(String(200))
    annual_ctc: Mapped[Decimal | None] = mapped_column(Numeric(14, 2))
    location: Mapped[str | None] = mapped_column(String(200))


class EligibilityRule(Scoped, Base):
    __tablename__ = 'drive_eligibility_rules'
    job_role_id: Mapped[str] = mapped_column(ForeignKey('drive_job_roles.id'))
    version: Mapped[int]
    expression: Mapped[dict] = mapped_column(JSON)
    __table_args__ = (UniqueConstraint('job_role_id', 'version'),)


class Evaluation(Owned, Base):
    __tablename__ = 'student_eligibility_evaluations'
    rule_id: Mapped[str] = mapped_column(ForeignKey('drive_eligibility_rules.id'))
    outcome: Mapped[str] = mapped_column(String(30))
    reasons: Mapped[list] = mapped_column(JSON)


class Application(Owned, Base):
    __tablename__ = 'student_applications'
    job_role_id: Mapped[str] = mapped_column(ForeignKey('drive_job_roles.id'))
    status: Mapped[str] = mapped_column(String(30))
    applied_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    __table_args__ = (UniqueConstraint('student_id', 'job_role_id'),)


class ApplicationStatusEvent(Scoped, Base):
    __tablename__ = 'application_status_events'
    application_id: Mapped[str] = mapped_column(ForeignKey('student_applications.id'))
    status: Mapped[str] = mapped_column(String(30))
    actor_id: Mapped[str | None] = mapped_column(ForeignKey('users.id'))


class InterviewRound(Scoped, Base):
    __tablename__ = 'interview_rounds'
    job_role_id: Mapped[str] = mapped_column(ForeignKey('drive_job_roles.id'))
    name: Mapped[str] = mapped_column(String(120))
    sequence: Mapped[int]


class Interview(Owned, Base):
    __tablename__ = 'student_interviews'
    application_id: Mapped[str] = mapped_column(ForeignKey('student_applications.id'))
    round_id: Mapped[str] = mapped_column(ForeignKey('interview_rounds.id'))
    scheduled_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    rescheduled_from_id: Mapped[str | None] = mapped_column(ForeignKey('student_interviews.id'))
    result: Mapped[str | None] = mapped_column(String(30))
    feedback: Mapped[str | None] = mapped_column(String(2000))


class Attendance(Scoped, Base):
    __tablename__ = 'interview_attendance'
    interview_id: Mapped[str] = mapped_column(ForeignKey('student_interviews.id'), unique=True)
    status: Mapped[str] = mapped_column(String(30))
    recorded_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))


class Assessment(Owned, Base):
    __tablename__ = 'student_assessments'
    application_id: Mapped[str] = mapped_column(ForeignKey('student_applications.id'))
    title: Mapped[str] = mapped_column(String(160))
    score: Mapped[Decimal | None] = mapped_column(Numeric(8, 3))
    maximum_score: Mapped[Decimal] = mapped_column(Numeric(8, 3))


class Offer(Owned, Base):
    __tablename__ = 'student_offers'
    application_id: Mapped[str] = mapped_column(ForeignKey('student_applications.id'))
    annual_ctc: Mapped[Decimal] = mapped_column(Numeric(14, 2))
    offered_at: Mapped[date] = mapped_column(Date)
    currency: Mapped[str] = mapped_column(String(3), default='INR')


class OfferDecision(Owned, Base):
    __tablename__ = 'student_offer_decisions'
    offer_id: Mapped[str] = mapped_column(ForeignKey('student_offers.id'))
    decision: Mapped[str] = mapped_column(String(30))
    decided_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))


class JoiningStatus(Owned, Base):
    __tablename__ = 'student_joining_status'
    offer_id: Mapped[str] = mapped_column(ForeignKey('student_offers.id'))
    status: Mapped[str] = mapped_column(String(30))
    joining_date: Mapped[date | None] = mapped_column(Date)
