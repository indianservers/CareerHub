"""Additional typed Student 360 intake records; shared by all profile APIs."""
from sqlalchemy import String, Text, Boolean, Integer, Date, Numeric, JSON, ForeignKey, Uuid
from sqlalchemy.orm import Mapped, mapped_column
from ..core import Base
from ..models import Scoped, Student, Semester, SECTION_MODELS
from .models import add_columns, EXTRA_MODELS, Verified

MASTER_FIELDS = {'blood_group': String(8), 'mother_tongue': String(80),
    'college_name': String(200), 'programme': String(120), 'degree_name': String(120),
    'branch': String(120), 'academic_regulation': String(80), 'current_year': Integer,
    'current_semester': Integer, 'accommodation_type': String(30), 'hostel_name': String(160),
    'hostel_block': String(60), 'hostel_room': String(40), 'transport_required': Boolean,
    'transport_route': String(160), 'boarding_point': String(160)}
add_columns(Student, MASTER_FIELDS)
EXTENSIONS = {
    'addresses': {'district': String(100), 'village_town': String(100)},
    'guardians': {'address': Text},
    'qualifications': {'medium': String(80)},
    'skills': {'assessment_score': Numeric(6, 2)},
    'projects': {'domain': String(120), 'role': String(120)},
}
for section, fields in EXTENSIONS.items():
    add_columns(SECTION_MODELS[section], fields)

EXTRA_EXTENSIONS = {'achievements': {'competition': String(180), 'rank': String(40)}}
for section, fields in EXTRA_EXTENSIONS.items():
    add_columns(EXTRA_MODELS[section], fields)

add_columns(Semester, {'percentage': Numeric(6, 3)})
setattr(Semester, 'marksheet_document_id', mapped_column(Uuid(as_uuid=False), ForeignKey('student_documents.id'), nullable=True))
setattr(SECTION_MODELS['internships'], 'completion_document_id', mapped_column(Uuid(as_uuid=False), ForeignKey('student_documents.id'), nullable=True))

NEW_SECTIONS = {
    'identity-details': {'aadhaar_number': String(12), 'apaar_id': String(40), 'abc_id': String(40), 'passport_number': String(30)},
    'placement-preferences': {'placement_opt_in': Boolean, 'higher_study_plans': Text,
        'entrepreneurship_plans': Text, 'preferred_roles': String(500), 'preferred_industries': String(500),
        'preferred_locations': String(500), 'relocation_willing': Boolean, 'work_arrangement': String(30),
        'shift_preference': String(80), 'expected_salary': Numeric(14, 2), 'salary_currency': String(8),
        'joining_availability': Date, 'portfolio_url': String(500), 'linkedin_url': String(500), 'github_url': String(500)},
    'profile-consent': {'profile_declaration': Boolean, 'recruiter_sharing_consent': Boolean,
        'consent_date': Date, 'record_owner': String(160), 'source_of_entry': String(100)},
}
for section, fields in NEW_SECTIONS.items():
    EXTRA_MODELS[section] = type(section.title().replace('-', ''), (Verified, Base), {
        '__tablename__': 'student_' + section.replace('-', '_'), '__module__': __name__,
        **{key: mapped_column(kind, nullable=True) for key, kind in fields.items()}})

class StudentIntakeDraft(Scoped, Base):
    __tablename__ = 'student_intake_drafts'
    owner_id: Mapped[str] = mapped_column(ForeignKey('users.id'), index=True)
    payload: Mapped[dict] = mapped_column(JSON)
    record_version: Mapped[int] = mapped_column(default=1)
    student_id: Mapped[str | None] = mapped_column(ForeignKey('students.id'))


class StudentIntakeAttachment(Scoped, Base):
    __tablename__ = 'student_intake_attachments'
    draft_id: Mapped[str] = mapped_column(ForeignKey('student_intake_drafts.id'), index=True)
    kind: Mapped[str] = mapped_column(String(12))
    filename: Mapped[str] = mapped_column(String(200))
    document_type: Mapped[str | None] = mapped_column(String(60))
    target_key: Mapped[str | None] = mapped_column(String(100))
    storage_key: Mapped[str] = mapped_column(String(200))
    checksum: Mapped[str] = mapped_column(String(64))
    size_bytes: Mapped[int]
