import uuid
from datetime import datetime, timezone
from decimal import Decimal
from sqlalchemy import String, ForeignKey, UniqueConstraint, CheckConstraint, Numeric, JSON, DateTime, Uuid, Index, func
from sqlalchemy.orm import Mapped, mapped_column
from .core import Base


def now():
    return datetime.now(timezone.utc)


class Record:
    id: Mapped[str] = mapped_column(Uuid(as_uuid=False), primary_key=True, default=lambda: str(uuid.uuid4()))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=now)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=now, onupdate=now)


class Institution(Record, Base):
    __tablename__ = 'institutions'
    name: Mapped[str] = mapped_column(String(200))
    code: Mapped[str] = mapped_column(String(40), unique=True)
    status: Mapped[str] = mapped_column(String(24), default='active', server_default='active')
    __table_args__ = (CheckConstraint("status IN ('active','suspended','closed')"),
                      Index('uq_institution_code_ci', func.upper(code), unique=True))
    config: Mapped[dict] = mapped_column(JSON, default=dict)
    editable_fields: Mapped[list] = mapped_column(JSON, default=lambda: ['skills', 'certifications'])


class Scoped(Record):
    institution_id: Mapped[str] = mapped_column(ForeignKey('institutions.id'), index=True)


class Department(Scoped, Base):
    __tablename__ = 'departments'
    name: Mapped[str] = mapped_column(String(150))
    code: Mapped[str] = mapped_column(String(30))
    __table_args__ = (UniqueConstraint('institution_id', 'code'),)


class Course(Scoped, Base):
    __tablename__ = 'courses'
    name: Mapped[str] = mapped_column(String(150))
    semesters: Mapped[int] = mapped_column(default=8)
    __table_args__ = (CheckConstraint('semesters BETWEEN 1 AND 20'),)


class Batch(Scoped, Base):
    __tablename__ = 'academic_batches'
    name: Mapped[str] = mapped_column(String(100))
    admission_year: Mapped[int]
    graduation_year: Mapped[int]


class Role(Record, Base):
    __tablename__ = 'roles'
    name: Mapped[str] = mapped_column(String(50), unique=True)


class Permission(Record, Base):
    __tablename__ = 'permissions'
    name: Mapped[str] = mapped_column(String(80), unique=True)


class RolePermission(Base):
    __tablename__ = 'role_permissions'
    role_id: Mapped[str] = mapped_column(ForeignKey('roles.id'), primary_key=True)
    permission_id: Mapped[str] = mapped_column(ForeignKey('permissions.id'), primary_key=True)


class User(Scoped, Base):
    __tablename__ = 'users'
    email: Mapped[str] = mapped_column(String(254), unique=True)
    name: Mapped[str] = mapped_column(String(150))
    password_hash: Mapped[str] = mapped_column(String(300))
    active: Mapped[bool] = mapped_column(default=True)
    failures: Mapped[int] = mapped_column(default=0)
    locked_until: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class UserRole(Base):
    __tablename__ = 'user_role_assignments'
    user_id: Mapped[str] = mapped_column(ForeignKey('users.id'), primary_key=True)
    role_id: Mapped[str] = mapped_column(ForeignKey('roles.id'), primary_key=True)


class Refresh(Record, Base):
    __tablename__ = 'refresh_sessions'
    mfa_verified: Mapped[bool] = mapped_column(default=False, server_default=__import__('sqlalchemy').false())
    user_id: Mapped[str] = mapped_column(ForeignKey('users.id'), index=True)
    digest: Mapped[str] = mapped_column(String(64), unique=True)
    family: Mapped[str] = mapped_column(String(36), index=True)
    expires: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    revoked: Mapped[bool] = mapped_column(default=False)


class PasswordReset(Record, Base):
    __tablename__ = 'password_resets'
    encrypted_token: Mapped[str | None] = mapped_column(String(500))
    delivery_status: Mapped[str] = mapped_column(String(32),default='local',server_default='local',index=True)
    delivery_attempts: Mapped[int] = mapped_column(default=0,server_default='0')
    provider_id: Mapped[str | None] = mapped_column(String(200))
    user_id: Mapped[str] = mapped_column(ForeignKey('users.id'), index=True)
    digest: Mapped[str] = mapped_column(String(64), unique=True)
    expires: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    used: Mapped[bool] = mapped_column(default=False)


class Student(Scoped, Base):
    __tablename__ = 'students'
    user_id: Mapped[str | None] = mapped_column(ForeignKey('users.id'), unique=True)
    full_name: Mapped[str] = mapped_column(String(150), index=True)
    roll_number: Mapped[str] = mapped_column(String(60))
    registration_number: Mapped[str] = mapped_column(String(60))
    department_id: Mapped[str | None] = mapped_column(ForeignKey('departments.id'))
    course_id: Mapped[str | None] = mapped_column(ForeignKey('courses.id'))
    batch_id: Mapped[str | None] = mapped_column(ForeignKey('academic_batches.id'))
    status: Mapped[str] = mapped_column(String(30), default='active')
    identity: Mapped[dict] = mapped_column(JSON, default=dict)
    __table_args__ = (UniqueConstraint('institution_id', 'roll_number'), UniqueConstraint('institution_id', 'registration_number'))


# Separate section tables preserve ownership and allow section-specific policies.
class StudentSection(Scoped):
    student_id: Mapped[str] = mapped_column(ForeignKey('students.id'), index=True)
    data: Mapped[dict] = mapped_column(JSON, default=dict)
    verification: Mapped[str] = mapped_column(String(20), default='pending')


SECTION_MODELS = {}
for key, table in {'contacts': 'student_contacts', 'guardians': 'student_guardians',
                   'addresses': 'student_addresses', 'qualifications': 'student_qualifications',
                   'skills': 'student_skills', 'certifications': 'student_certifications',
                   'projects': 'student_projects', 'internships': 'student_internships'}.items():
    SECTION_MODELS[key] = type(key.title(), (StudentSection, Base), {'__tablename__': table, '__module__': __name__})


class Semester(Scoped, Base):
    __tablename__ = 'student_semesters'
    student_id: Mapped[str] = mapped_column(ForeignKey('students.id'), index=True)
    number: Mapped[int]
    sgpa: Mapped[Decimal | None] = mapped_column(Numeric(5, 2))
    cgpa: Mapped[Decimal | None] = mapped_column(Numeric(5, 2))
    total_credits: Mapped[int] = mapped_column(default=0)
    earned_credits: Mapped[int] = mapped_column(default=0)
    academic_year: Mapped[str] = mapped_column(String(20), default='')
    verification: Mapped[str] = mapped_column(String(20), default='pending')
    __table_args__ = (UniqueConstraint('student_id', 'number'), CheckConstraint('number BETWEEN 1 AND 20'),
                     CheckConstraint('sgpa IS NULL OR sgpa BETWEEN 0 AND 10'), CheckConstraint('cgpa IS NULL OR cgpa BETWEEN 0 AND 10'),
                     CheckConstraint('earned_credits >= 0 AND total_credits >= earned_credits'))


class Backlog(Scoped, Base):
    __tablename__ = 'student_backlogs'
    student_id: Mapped[str] = mapped_column(ForeignKey('students.id'), index=True)
    subject: Mapped[str] = mapped_column(String(160))
    semester: Mapped[int]
    cleared_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class Document(Scoped, Base):
    __tablename__ = 'student_documents'
    student_id: Mapped[str] = mapped_column(ForeignKey('students.id'))
    filename: Mapped[str] = mapped_column(String(200))
    storage_key: Mapped[str] = mapped_column(String(80))
    verification: Mapped[str] = mapped_column(String(20), default='pending')


class Company(Scoped, Base):
    __tablename__ = 'companies'
    name: Mapped[str] = mapped_column(String(200))
    normalized_name: Mapped[str] = mapped_column(String(200))
    website: Mapped[str] = mapped_column(String(300), default='')
    industry: Mapped[str] = mapped_column(String(100), default='')
    status: Mapped[str] = mapped_column(String(30), default='prospect')
    details: Mapped[dict] = mapped_column(JSON, default=dict)
    __table_args__ = (UniqueConstraint('institution_id', 'normalized_name'),)


COMPANY_MODELS = {}
for key in ['hr_contacts', 'notes', 'locations', 'relationship_history']:
    COMPANY_MODELS[key] = type('Company' + key.title().replace('_', ''), (Scoped, Base), {
        '__tablename__': 'company_' + key, '__module__': __name__,
        '__annotations__': {'company_id': Mapped[str], 'data': Mapped[dict]},
        'company_id': mapped_column(ForeignKey('companies.id'), index=True), 'data': mapped_column(JSON, default=dict)})


class Audit(Scoped, Base):
    __tablename__ = 'audit_logs'
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    action: Mapped[str] = mapped_column(String(80))
    entity: Mapped[str] = mapped_column(String(80))
    entity_id: Mapped[str] = mapped_column(String(36))
    correlation_id: Mapped[str] = mapped_column(String(36))
    summary: Mapped[dict] = mapped_column(JSON, default=dict)


class PlacementEvent(Scoped, Base):
    __tablename__ = 'placement_events'
    student_id: Mapped[str] = mapped_column(ForeignKey('students.id'), index=True)
    company_id: Mapped[str] = mapped_column(ForeignKey('companies.id'))
    kind: Mapped[str] = mapped_column(String(40))
    status: Mapped[str] = mapped_column(String(40))
    details: Mapped[dict] = mapped_column(JSON, default=dict)


class FilterPreset(Scoped, Base):
    __tablename__ = 'filter_presets'
    user_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    name: Mapped[str] = mapped_column(String(100))
    filters: Mapped[dict] = mapped_column(JSON)


# Register normalized Student 360 entities and extend the retained foundation tables.
from .student360 import models as student360_models
from .student360 import intake_models
from .operations import models as operation_models
from .lifecycle import models as lifecycle_models

from .grids import models as grid_models
from .communications import models as communication_models

from .discovery import models as discovery_models

from .recruiters import models as recruiter_models

from .matching import models as matching_models

from .outreach import models as outreach_models
from . import ruhi_models
from .pool import models as pool_models

from .storage import models as storage_models
