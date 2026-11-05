"""Typed student records. Legacy JSON columns are retained only for migration/compatibility."""
from datetime import date, datetime
from decimal import Decimal
from sqlalchemy import String, Text, Date, DateTime, Numeric, Boolean, Integer, ForeignKey, ForeignKeyConstraint, UniqueConstraint, CheckConstraint, JSON, Uuid, Index
from sqlalchemy.orm import Mapped, mapped_column
from ..core import Base
from ..models import Scoped, Student, Semester, Document, SECTION_MODELS


def add_columns(model, columns):
    for name, kind in columns.items():
        setattr(model, name, mapped_column(kind, nullable=True))


def fk(target):
    return mapped_column(Uuid(as_uuid=False), ForeignKey(target), nullable=True)


class Campus(Scoped, Base):
    __tablename__ = 'campuses'
    name: Mapped[str] = mapped_column(String(160))
    code: Mapped[str] = mapped_column(String(40))
    __table_args__ = (UniqueConstraint('institution_id', 'code'),)


class Specialization(Scoped, Base):
    __tablename__ = 'specializations'
    course_id: Mapped[str] = mapped_column(ForeignKey('courses.id'))
    name: Mapped[str] = mapped_column(String(160))


class GradingScheme(Scoped, Base):
    __tablename__ = 'grading_schemes'
    name: Mapped[str] = mapped_column(String(160))
    scale: Mapped[Decimal] = mapped_column(Numeric(6, 3), default=10)
    # latest attempt or best attempt, always credit-weighted; policy is versioned by a new row.
    attempt_policy: Mapped[str] = mapped_column(String(20), default='latest')
    percentage_multiplier: Mapped[Decimal | None] = mapped_column(Numeric(8, 4))
    percentage_offset: Mapped[Decimal | None] = mapped_column(Numeric(8, 4))
    __table_args__ = (CheckConstraint('scale > 0 AND scale <= 100'), CheckConstraint("attempt_policy IN ('latest','best')"))


add_columns(Student, {**{key: String(size) for key, size in {'student_code': 40, 'admission_number': 60,
    'first_name': 100, 'middle_name': 100, 'last_name': 100, 'preferred_name': 100, 'gender': 40,
    'profile_photo_reference': 80, 'nationality': 80, 'admission_category': 80, 'admission_mode': 40,
    'transfer_status': 40, 'enrollment_status': 40, 'profile_verification_status': 20}.items()},
    'date_of_birth': Date, 'admission_year': Integer, 'expected_graduation_year': Integer,
    'actual_graduation_date': Date, 'lateral_entry_flag': Boolean, 'verified_at': DateTime(timezone=True),
    'archived_at': DateTime(timezone=True), 'record_version': Integer})
for name, target in {'campus_id': 'campuses.id', 'specialization_id': 'specializations.id', 'created_by': 'users.id', 'updated_by': 'users.id', 'verified_by': 'users.id'}.items():
    setattr(Student, name, fk(target))
Student.__table__.append_constraint(UniqueConstraint('institution_id', 'student_code', name='uq_students_code'))
Student.__table__.append_constraint(UniqueConstraint('institution_id', 'admission_number', name='uq_students_admission'))
# Enforce identifier uniqueness even for simultaneous requests and casing variants.
for field in ['roll_number', 'registration_number', 'student_code', 'admission_number']:
    Index(f'uq_students_normalized_{field}', Student.institution_id,
          __import__('sqlalchemy').func.lower(__import__('sqlalchemy').func.trim(getattr(Student, field))), unique=True)


COMMON = {'verified_by': Uuid(as_uuid=False), 'verified_at': DateTime(timezone=True), 'record_version': Integer, 'archived_at': DateTime(timezone=True)}
FIELDS = {
 'contacts': {'contact_type': String(20), 'label': String(60), 'value': String(254), 'is_primary': Boolean, 'privacy': String(20)},
 'guardians': {'relationship': String(40), 'name': String(160), 'occupation': String(120), 'employer': String(160), 'phone': String(30), 'alternate_phone': String(30), 'email': String(254), 'is_primary': Boolean, 'is_emergency': Boolean},
 'addresses': {'address_type': String(30), 'line1': String(250), 'line2': String(250), 'city': String(100), 'state': String(100), 'country': String(100), 'postal_code': String(20), 'latitude': Numeric(10, 7), 'longitude': Numeric(10, 7)},
 'qualifications': {'qualification_type': String(30), 'education_level': String(40), 'board_or_university': String(180), 'institution_name': String(200), 'stream': String(100), 'specialization': String(120), 'roll_number': String(60), 'start_year': Integer, 'passing_year': Integer, 'result_status': String(30), 'marks_obtained': Numeric(10, 2), 'maximum_marks': Numeric(10, 2), 'percentage': Numeric(6, 3), 'grade': String(20), 'cgpa': Numeric(6, 3), 'cgpa_scale': Numeric(6, 3), 'number_of_attempts': Integer, 'education_gap_months': Integer, 'remarks': Text},
 'skills': {'name': String(120), 'category': String(80), 'proficiency': String(30), 'experience_months': Integer, 'evidence_url': String(500), 'last_practiced_at': Date},
 'certifications': {'title': String(200), 'issuer': String(180), 'issue_date': Date, 'expiry_date': Date, 'credential_id': String(150), 'verification_url': String(500)},
 'projects': {'title': String(200), 'description': Text, 'technologies': String(500), 'project_type': String(50), 'start_date': Date, 'end_date': Date, 'team_size': Integer, 'contribution': Text, 'repository_url': String(500), 'demo_url': String(500), 'outcomes': Text},
 'internships': {'employer': String(180), 'position': String(150), 'start_date': Date, 'end_date': Date, 'work_mode': String(30), 'responsibilities': Text, 'supervisor_name': String(150), 'supervisor_contact': String(254), 'outcome': Text},
}
for section, columns in FIELDS.items():
    add_columns(SECTION_MODELS[section], {**columns, **COMMON})
    SECTION_MODELS[section].__table__.append_constraint(ForeignKeyConstraint(['verified_by'], ['users.id']))
setattr(SECTION_MODELS['qualifications'], 'grading_scheme_id', fk('grading_schemes.id'))
setattr(SECTION_MODELS['skills'], 'skill_catalog_id', fk('skill_catalog.id'))
setattr(SECTION_MODELS['certifications'], 'evidence_document_id', fk('student_documents.id'))
SECTION_MODELS['qualifications'].__table__.append_constraint(CheckConstraint('marks_obtained IS NULL OR (marks_obtained >= 0 AND maximum_marks >= marks_obtained)', name='ck_qualification_marks'))
SECTION_MODELS['qualifications'].__table__.append_constraint(CheckConstraint('percentage IS NULL OR percentage BETWEEN 0 AND 100', name='ck_qualification_percentage'))


class Owned(Scoped):
    student_id: Mapped[str] = mapped_column(ForeignKey('students.id'), index=True)
    record_version: Mapped[int] = mapped_column(default=1)
    archived_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class Verified(Owned):
    verification: Mapped[str] = mapped_column(String(20), default='pending')
    verified_by: Mapped[str | None] = mapped_column(ForeignKey('users.id'))
    verified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class EmergencyContact(Owned, Base):
    __tablename__ = 'student_emergency_contacts'
    name: Mapped[str] = mapped_column(String(160))
    relationship: Mapped[str] = mapped_column(String(50))
    phone: Mapped[str] = mapped_column(String(30))
    alternate_phone: Mapped[str | None] = mapped_column(String(30))


class Degree(Verified, Base):
    __tablename__ = 'student_degree_enrollments'
    university: Mapped[str] = mapped_column(String(180))
    course_id: Mapped[str | None] = mapped_column(ForeignKey('courses.id'))
    specialization_id: Mapped[str | None] = mapped_column(ForeignKey('specializations.id'))
    grading_scheme_id: Mapped[str] = mapped_column(ForeignKey('grading_schemes.id'))
    start_year: Mapped[int]
    expected_end_year: Mapped[int]
    semester_count: Mapped[int] = mapped_column(default=8)
    entry_semester: Mapped[int] = mapped_column(default=1)
    status: Mapped[str] = mapped_column(String(30), default='enrolled')
    __table_args__ = (CheckConstraint('semester_count BETWEEN 1 AND 20 AND entry_semester BETWEEN 1 AND semester_count'), CheckConstraint('expected_end_year >= start_year'))


add_columns(Semester, {**COMMON, 'result_status': String(30), 'result_date': Date, 'attempted_credits': Numeric(7, 2), 'remarks': Text})
setattr(Semester, 'degree_enrollment_id', fk('student_degree_enrollments.id'))
setattr(Semester, 'grading_scheme_id', fk('grading_schemes.id'))
for constraint in list(Semester.__table__.constraints):
    if isinstance(constraint, UniqueConstraint) and set(constraint.columns.keys()) == {'student_id', 'number'}:
        Semester.__table__.constraints.remove(constraint)
Semester.__table__.append_constraint(UniqueConstraint('degree_enrollment_id', 'number', name='uq_semester_degree_number'))
Index('uq_legacy_semester_number', Semester.student_id, Semester.number, unique=True,
      postgresql_where=Semester.degree_enrollment_id.is_(None), sqlite_where=Semester.degree_enrollment_id.is_(None))
Semester.__table__.c.sgpa.type = Numeric(6, 3)
Semester.__table__.c.cgpa.type = Numeric(6, 3)
Semester.__table__.c.total_credits.type = Numeric(8, 2)
Semester.__table__.c.earned_credits.type = Numeric(8, 2)
for constraint in list(Semester.__table__.constraints):
    if isinstance(constraint, CheckConstraint) and ('sgpa BETWEEN' in str(constraint.sqltext) or 'cgpa BETWEEN' in str(constraint.sqltext)):
        Semester.__table__.constraints.remove(constraint)
Semester.__table__.append_constraint(CheckConstraint('sgpa IS NULL OR sgpa BETWEEN 0 AND 100', name='ck_semester_sgpa_scale'))
Semester.__table__.append_constraint(CheckConstraint('cgpa IS NULL OR cgpa BETWEEN 0 AND 100', name='ck_semester_cgpa_scale'))


class Subject(Owned, Base):
    __tablename__ = 'student_subjects'
    semester_id: Mapped[str] = mapped_column(ForeignKey('student_semesters.id'))
    subject_code: Mapped[str] = mapped_column(String(50))
    subject_name: Mapped[str] = mapped_column(String(180))
    category: Mapped[str] = mapped_column(String(60), default='core')
    credits: Mapped[Decimal] = mapped_column(Numeric(6, 2))
    maximum_internal_marks: Mapped[Decimal] = mapped_column(Numeric(8, 2))
    maximum_external_marks: Mapped[Decimal] = mapped_column(Numeric(8, 2))
    __table_args__ = (UniqueConstraint('semester_id', 'subject_code'), CheckConstraint('credits > 0 AND maximum_internal_marks >= 0 AND maximum_external_marks >= 0'))


class Attempt(Verified, Base):
    __tablename__ = 'student_subject_attempts'
    subject_id: Mapped[str] = mapped_column(ForeignKey('student_subjects.id'), index=True)
    attempt_number: Mapped[int]
    exam_type: Mapped[str] = mapped_column(String(30), default='regular')
    exam_date: Mapped[date] = mapped_column(Date)
    internal_marks: Mapped[Decimal] = mapped_column(Numeric(8, 2))
    external_marks: Mapped[Decimal] = mapped_column(Numeric(8, 2))
    grade: Mapped[str] = mapped_column(String(20))
    grade_points: Mapped[Decimal] = mapped_column(Numeric(6, 3))
    result_status: Mapped[str] = mapped_column(String(20))
    __table_args__ = (UniqueConstraint('subject_id', 'attempt_number'), CheckConstraint('attempt_number > 0 AND internal_marks >= 0 AND external_marks >= 0 AND grade_points >= 0'), CheckConstraint("result_status IN ('passed','failed','absent','withheld')"))


class BacklogEvent(Owned, Base):
    __tablename__ = 'student_backlog_events'
    subject_id: Mapped[str] = mapped_column(ForeignKey('student_subjects.id'))
    attempt_id: Mapped[str] = mapped_column(ForeignKey('student_subject_attempts.id'))
    event_type: Mapped[str] = mapped_column(String(30))
    event_date: Mapped[date] = mapped_column(Date)
    __table_args__ = (UniqueConstraint('attempt_id', 'event_type'),)


class AcademicSummary(Owned, Base):
    __tablename__ = 'student_academic_summaries'
    degree_enrollment_id: Mapped[str] = mapped_column(ForeignKey('student_degree_enrollments.id'), unique=True)
    cgpa: Mapped[Decimal | None] = mapped_column(Numeric(6, 3))
    attempted_credits: Mapped[Decimal] = mapped_column(Numeric(8, 2), default=0)
    earned_credits: Mapped[Decimal] = mapped_column(Numeric(8, 2), default=0)
    active_backlogs: Mapped[int] = mapped_column(default=0)
    historical_backlogs: Mapped[int] = mapped_column(default=0)
    computed_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))


class SkillCatalog(Scoped, Base):
    __tablename__ = 'skill_catalog'
    name: Mapped[str] = mapped_column(String(120))
    category: Mapped[str] = mapped_column(String(80))
    __table_args__ = (UniqueConstraint('institution_id', 'name', 'category'),)


EXTRA_MODELS = {}
EXTRA_FIELDS = {
 'academic-gaps': ('student_academic_gaps', {'start_date': Date, 'end_date': Date, 'reason': Text, 'impact': Text}),
 'work-experience': ('student_work_experience', {'employer': String(180), 'position': String(150), 'start_date': Date, 'end_date': Date, 'responsibilities': Text}),
 'languages': ('student_languages', {'language': String(80), 'proficiency': String(40), 'can_read': Boolean, 'can_write': Boolean, 'can_speak': Boolean}),
 'achievements': ('student_achievements', {'title': String(200), 'awarded_by': String(180), 'awarded_at': Date, 'description': Text}),
 'extracurricular-activities': ('student_extracurricular_activities', {'title': String(200), 'organization': String(180), 'start_date': Date, 'end_date': Date, 'description': Text}),
 'training': ('student_training', {'title': String(200), 'provider': String(180), 'start_date': Date, 'end_date': Date, 'hours': Numeric(7, 2), 'assessment_score': Numeric(6, 2), 'outcome': Text}),
}
for key, (table, fields) in EXTRA_FIELDS.items():
    EXTRA_MODELS[key] = type(key.title().replace('-', ''), (Verified, Base), {'__tablename__': table, '__module__': __name__, **{name: mapped_column(kind, nullable=True) for name, kind in fields.items()}})
EXTRA_MODELS['academic-gaps'].__table__.append_constraint(CheckConstraint('end_date >= start_date', name='ck_academic_gap_dates'))


class ProjectMember(Owned, Base):
    __tablename__ = 'student_project_members'
    project_id: Mapped[str] = mapped_column(ForeignKey('student_projects.id'))
    member_student_id: Mapped[str | None] = mapped_column(ForeignKey('students.id'))
    member_name: Mapped[str] = mapped_column(String(160))
    contribution: Mapped[str] = mapped_column(Text)


class DocumentType(Scoped, Base):
    __tablename__ = 'document_types'
    code: Mapped[str] = mapped_column(String(60))
    name: Mapped[str] = mapped_column(String(180))
    restricted: Mapped[bool] = mapped_column(default=True)
    __table_args__ = (UniqueConstraint('institution_id', 'code'),)


add_columns(Document, {'mime_type': String(100), 'size_bytes': Integer, 'checksum': String(64), 'restricted': Boolean,
    'record_version': Integer, 'archived_at': DateTime(timezone=True), 'scan_status': String(30), 'document_type_code': String(60)})
setattr(Document, 'document_type_id', fk('document_types.id'))
setattr(Document, 'uploaded_by', fk('users.id'))


class DocumentVersion(Scoped, Base):
    __tablename__ = 'document_versions'
    filename: Mapped[str | None] = mapped_column(String(200))
    mime_type: Mapped[str | None] = mapped_column(String(150))
    document_id: Mapped[str] = mapped_column(ForeignKey('student_documents.id'), index=True)
    version_number: Mapped[int]
    storage_key: Mapped[str] = mapped_column(String(80))
    checksum: Mapped[str] = mapped_column(String(64))
    size_bytes: Mapped[int]
    uploaded_by: Mapped[str] = mapped_column(ForeignKey('users.id'))
    __table_args__ = (UniqueConstraint('document_id', 'version_number'),)


class DocumentVerification(Scoped, Base):
    __tablename__ = 'document_verifications'
    document_id: Mapped[str] = mapped_column(ForeignKey('student_documents.id'))
    version_number: Mapped[int]
    status: Mapped[str] = mapped_column(String(20))
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    remarks: Mapped[str | None] = mapped_column(Text)


class DocumentAccessLog(Scoped, Base):
    __tablename__ = 'document_access_logs'
    document_id: Mapped[str] = mapped_column(ForeignKey('student_documents.id'))
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    action: Mapped[str] = mapped_column(String(30))
    allowed: Mapped[bool]
    correlation_id: Mapped[str] = mapped_column(String(36))


class FieldPermission(Scoped, Base):
    __tablename__ = 'student_field_permissions'
    role: Mapped[str] = mapped_column(String(50))
    section: Mapped[str] = mapped_column(String(60))
    field: Mapped[str] = mapped_column(String(80))
    can_edit: Mapped[bool] = mapped_column(default=False)
    privacy: Mapped[str] = mapped_column(String(20), default='personal')
    mask_for_student: Mapped[bool] = mapped_column(default=False)
    can_read_file: Mapped[bool] = mapped_column(default=False)
    __table_args__ = (UniqueConstraint('institution_id', 'role', 'section', 'field'),)


class EditRequest(Owned, Base):
    __tablename__ = 'student_edit_requests'
    section: Mapped[str] = mapped_column(String(60))
    field: Mapped[str] = mapped_column(String(80))
    record_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False))
    proposed_value: Mapped[dict] = mapped_column(JSON)
    reason: Mapped[str] = mapped_column(Text)
    status: Mapped[str] = mapped_column(String(20), default='pending')
    requested_by: Mapped[str] = mapped_column(ForeignKey('users.id'))
    reviewed_by: Mapped[str | None] = mapped_column(ForeignKey('users.id'))
    reviewed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    review_notes: Mapped[str | None] = mapped_column(Text)


class ChangeHistory(Owned, Base):
    __tablename__ = 'student_change_history'
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    section: Mapped[str] = mapped_column(String(60))
    entity_id: Mapped[str] = mapped_column(Uuid(as_uuid=False))
    action: Mapped[str] = mapped_column(String(40))
    before_values: Mapped[dict] = mapped_column(JSON)
    after_values: Mapped[dict] = mapped_column(JSON)
    correlation_id: Mapped[str] = mapped_column(String(36))


class ImportJob(Scoped, Base):
    __tablename__ = 'student_import_jobs'
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    digest: Mapped[str] = mapped_column(String(64))
    status: Mapped[str] = mapped_column(String(30), default='preview')
    partial_success: Mapped[bool] = mapped_column(default=False)
    rows: Mapped[list] = mapped_column(JSON)
    errors: Mapped[list] = mapped_column(JSON)
    summary: Mapped[dict] = mapped_column(JSON, default=dict)
    __table_args__ = (UniqueConstraint('institution_id', 'actor_id', 'digest', 'partial_success'),)
