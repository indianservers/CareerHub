from datetime import date, datetime
from decimal import Decimal
from typing import Literal
from uuid import UUID
from pydantic import BaseModel, ConfigDict, Field, create_model, model_validator
from sqlalchemy import String, Numeric
from ..models import Student, Semester, SECTION_MODELS
from .models import *
from . import placement_models
from ..contact_validation import phone


class Strict(BaseModel):
    model_config = ConfigDict(extra='forbid', str_strip_whitespace=True, allow_inf_nan=False)


class Master(Strict):
    student_code: str | None = Field(default=None, max_length=40)
    roll_number: str = Field(min_length=1, max_length=60)
    university_registration_number: str = Field(min_length=1, max_length=60)
    admission_number: str | None = Field(default=None, max_length=60)
    first_name: str = Field(min_length=1, max_length=100)
    middle_name: str | None = Field(default=None, max_length=100)
    last_name: str | None = Field(default=None, max_length=100)
    preferred_name: str | None = Field(default=None, max_length=100)
    date_of_birth: date | None = None
    gender: str | None = Field(default=None, max_length=40)
    nationality: str | None = Field(default=None, max_length=80)
    campus_id: UUID | None = None
    department_id: UUID | None = None
    course_id: UUID | None = None
    specialization_id: UUID | None = None
    academic_batch_id: UUID | None = None
    admission_year: int | None = Field(default=None, ge=1950, le=2200)
    expected_graduation_year: int | None = Field(default=None, ge=1950, le=2200)
    actual_graduation_date: date | None = None
    admission_category: str | None = Field(default=None, max_length=80)
    admission_mode: Literal['regular', 'lateral', 'transfer', 'management', 'other'] = 'regular'
    lateral_entry_flag: bool = False
    transfer_status: str = Field(default='none', max_length=40)
    enrollment_status: Literal['enrolled', 'completed', 'discontinued', 'suspended'] = 'enrolled'
    student_status: Literal['active', 'passed', 'discontinued', 'archived'] = 'active'
    blood_group: str | None = Field(default=None, max_length=8)
    mother_tongue: str | None = Field(default=None, max_length=80)
    college_name: str | None = Field(default=None, max_length=200)
    programme: str | None = Field(default=None, max_length=120)
    degree_name: str | None = Field(default=None, max_length=120)
    branch: str | None = Field(default=None, max_length=120)
    academic_regulation: str | None = Field(default=None, max_length=80)
    current_year: int | None = Field(default=None, ge=1, le=10)
    current_semester: int | None = Field(default=None, ge=1, le=20)
    accommodation_type: Literal['hosteller', 'day_scholar'] | None = None
    hostel_name: str | None = Field(default=None, max_length=160)
    hostel_block: str | None = Field(default=None, max_length=60)
    hostel_room: str | None = Field(default=None, max_length=40)
    transport_required: bool | None = None
    transport_route: str | None = Field(default=None, max_length=160)
    boarding_point: str | None = Field(default=None, max_length=160)

    @model_validator(mode='after')
    def dates(self):
        if self.date_of_birth and self.date_of_birth >= date.today():
            raise ValueError('Date of birth must be in the past')
        if self.admission_year and self.expected_graduation_year and self.expected_graduation_year < self.admission_year:
            raise ValueError('Graduation year cannot precede admission')
        return self


ALIASES = {'university_registration_number': 'registration_number', 'academic_batch_id': 'batch_id', 'student_status': 'status'}
SERVER_FIELDS = {'id', 'institution_id', 'student_id', 'created_at', 'updated_at', 'archived_at', 'record_version', 'verification', 'verified_by', 'verified_at', 'data'}
REGISTRY = {**SECTION_MODELS, **EXTRA_MODELS, 'emergency-contacts': EmergencyContact,
 'degrees': Degree, 'semesters': Semester, 'subjects': Subject, 'attempts': Attempt, 'project-members': ProjectMember}
REQUIRED = {
 'contacts': {'contact_type', 'value'}, 'guardians': {'relationship', 'name'}, 'addresses': {'address_type', 'line1', 'city', 'country'},
 'qualifications': {'qualification_type', 'institution_name'}, 'skills': {'name', 'proficiency'},
 'certifications': {'title', 'issuer'}, 'projects': {'title'}, 'internships': {'employer', 'position', 'start_date'},
 'emergency-contacts': {'name', 'relationship', 'phone'}, 'degrees': {'university', 'grading_scheme_id', 'start_year', 'expected_end_year'},
 'semesters': {'number', 'degree_enrollment_id', 'academic_year'}, 'subjects': {'semester_id', 'subject_code', 'subject_name', 'credits', 'maximum_internal_marks', 'maximum_external_marks'},
 'attempts': {'subject_id', 'attempt_number', 'exam_date', 'internal_marks', 'external_marks', 'grade', 'grade_points', 'result_status'},
 'project-members': {'project_id', 'member_name', 'contribution'}, 'work-experience': {'employer', 'position', 'start_date'},
 'languages': {'language', 'proficiency'}, 'achievements': {'title'}, 'extracurricular-activities': {'title'}, 'training': {'title', 'provider'},
 'academic-gaps': {'start_date', 'end_date', 'reason'},
}
ENUMS = {'contact_type': {'email', 'phone'}, 'address_type': {'current', 'permanent', 'correspondence', 'hostel', 'other'},
 'qualification_type': {'class10', 'class12', 'intermediate', 'iti', 'diploma', 'undergraduate', 'postgraduate', 'other'},
 'proficiency': {'beginner', 'intermediate', 'advanced', 'expert', 'native', 'basic', 'fluent'},
 'privacy': {'public', 'personal', 'confidential'}, 'exam_type': {'regular', 'supplementary', 'revaluation', 'improvement'},
 'result_status': {'passed', 'failed', 'absent', 'withheld', 'pending', 'reappear'}, 'work_mode': {'onsite', 'remote', 'hybrid'}}


class SectionBase(Strict):
    @model_validator(mode='after')
    def validate_values(self):
        data = self.model_dump(exclude_none=True)
        for key, allowed in ENUMS.items():
            if key in data and data[key] not in allowed:
                raise ValueError(f'Invalid {key}: choose from {sorted(allowed)}')
        for key in ['percentage', 'assessment_score']:
            if key in data and not 0 <= data[key] <= 100:
                raise ValueError(f'{key} must be between 0 and 100')
        if data.get('marks_obtained') is not None and (data.get('maximum_marks') is None or data['marks_obtained'] > data['maximum_marks']):
            raise ValueError('Marks obtained require a maximum and cannot exceed it')
        if data.get('maximum_marks') is not None and data['maximum_marks'] <= 0:
            raise ValueError('Maximum marks must be positive')
        if 'percentage' in self.__class__.model_fields and data.get('percentage') is None and data.get('marks_obtained') is not None and data.get('maximum_marks'):
            self.percentage = (Decimal(str(data['marks_obtained'])) / Decimal(str(data['maximum_marks'])) * 100).quantize(Decimal('0.001'))
        if data.get('start_year') and data.get('passing_year') and data['passing_year'] < data['start_year']:
            raise ValueError('Passing year cannot precede the start year')
        if data.get('credits') is not None and data['credits'] <= 0:
            raise ValueError('Subject credits must be positive')
        if data.get('cgpa') is not None and ('cgpa_scale' in self.__class__.model_fields) and (not data.get('cgpa_scale') or data['cgpa'] > data['cgpa_scale']):
            raise ValueError('CGPA requires a valid scale')
        if data.get('start_date') and data.get('end_date') and data['end_date'] < data['start_date']:
            raise ValueError('End date cannot precede start date')
        if data.get('issue_date') and data.get('expiry_date') and data['expiry_date'] < data['issue_date']:
            raise ValueError('Expiry date cannot precede issue date')
        for key in ['verification_url', 'evidence_url', 'repository_url', 'demo_url']:
            if data.get(key) and not data[key].startswith(('https://', 'http://')):
                raise ValueError(f'{key} must be an HTTP(S) URL')
        for key in ['portfolio_url', 'linkedin_url', 'github_url']:
            if data.get(key) and not data[key].startswith(('https://', 'http://')):
                raise ValueError(f'{key} must be an HTTP(S) URL')
        if data.get('aadhaar_number') and (len(data['aadhaar_number']) != 12 or not data['aadhaar_number'].isdigit()):
            raise ValueError('Aadhaar must contain 12 digits')
        if data.get('contact_type') == 'email' and '@' not in data.get('value', ''):
            raise ValueError('Invalid email address')
        if data.get('contact_type')=='phone':phone(data.get('value'),data.get('country','India'))
        for field in ['phone','alternate_phone','mobile_number','alternate_mobile']:
            if data.get(field):phone(data[field],data.get('country','India'))
        for key in ['email', 'supervisor_contact']:
            if data.get(key) and key == 'email' and '@' not in data[key]:
                raise ValueError('Invalid email address')
        for key in ['number', 'attempt_number', 'semester_count', 'entry_semester']:
            if key in data and not 1 <= data[key] <= (100 if key == 'attempt_number' else 20):
                raise ValueError(f'{key} is outside the supported range')
        if data.get('earned_credits') is not None and data.get('total_credits') is not None and data['earned_credits'] > data['total_credits']:
            raise ValueError('Earned credits cannot exceed total credits')
        return self


SCHEMAS = {}
for section, model in REGISTRY.items():
    fields = {}
    for column in model.__table__.columns:
        if column.name in SERVER_FIELDS:
            continue
        kind = UUID if isinstance(column.type, Uuid) else column.type.python_type
        kwargs = {}
        if isinstance(column.type, String) and column.type.length:
            kwargs['max_length'] = column.type.length
        if isinstance(column.type, Numeric):
            kwargs.update(ge=0, max_digits=column.type.precision, decimal_places=column.type.scale)
        if kind == int:
            kwargs['ge'] = 0
        required = column.name in REQUIRED.get(section, set())
        if required and kind == str:
            kwargs['min_length'] = 1
        if kind == int:
            kwargs['le'] = 2200 if column.name in {'start_year','passing_year','expected_end_year'} else 2147483647
        fields[column.name] = (kind if required else kind | None, Field(default=... if required else None, **kwargs))
    SCHEMAS[section] = create_model(section.title().replace('-', '') + 'Input', __base__=SectionBase, **fields)


class PolicyInput(Strict):
    role: Literal['student', 'assistant']
    section: str
    field: str
    can_edit: bool = False
    privacy: Literal['public', 'personal', 'confidential'] = 'personal'
    mask_for_student: bool = False
    can_read_file: bool = False


class CorrectionInput(Strict):
    section: str
    field: str
    record_id: UUID | None = None
    proposed_value: dict
    reason: str = Field(min_length=5, max_length=2000)


class ReviewInput(Strict):
    decision: Literal['approved', 'rejected']
    notes: str = Field(min_length=3, max_length=2000)
