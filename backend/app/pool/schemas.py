from datetime import datetime
from typing import Literal, Any
from uuid import UUID
from pydantic import BaseModel, ConfigDict, Field, model_validator


class Strict(BaseModel):
    model_config = ConfigDict(extra='forbid', str_strip_whitespace=True)


FIELD_TYPES = ('short_text', 'long_text', 'email', 'phone', 'number', 'date', 'time', 'dropdown', 'radio', 'checkboxes', 'multi_select', 'rating', 'linear_scale', 'heading', 'description', 'consent', 'address', 'college', 'degree', 'semester')


class Condition(Strict):
    field: str = Field(min_length=1, max_length=80)
    equals: str | int | float | bool


class FormField(Strict):
    id: str = Field(pattern=r'^[a-z][a-z0-9_]{0,79}$')
    type: str
    label: str = Field(min_length=1, max_length=200)
    description: str = Field(default='', max_length=2000)
    placeholder: str = Field(default='', max_length=200)
    required: bool = False
    page: int = Field(default=0, ge=0, le=19)
    options: list[str] = Field(default_factory=list, max_length=100)
    minimum: float | None = None
    maximum: float | None = None
    max_length: int = Field(default=2000, ge=1, le=10000)
    visible_when: Condition | None = None
    mapping: str | None = Field(default=None, max_length=80)

    @model_validator(mode='after')
    def valid(self):
        if self.type not in FIELD_TYPES:
            raise ValueError('Unsupported field type; uploads require the private document integration')
        if self.type in {'dropdown', 'radio', 'checkboxes', 'multi_select'} and not self.options:
            raise ValueError('Choice fields require options')
        if self.minimum is not None and self.maximum is not None and self.minimum > self.maximum:
            raise ValueError('Minimum exceeds maximum')
        if any(len(option) > 500 for option in self.options) or len(self.options) != len(set(self.options)):
            raise ValueError('Options must be unique and at most 500 characters')
        return self


class FormSettings(Strict):
    confirmation: str = Field(default='Thank you. Your response has been received.', max_length=1000)
    consent: str = Field(default='I consent to processing my information for this recruitment process.', min_length=10, max_length=3000)
    retention_days: int = Field(default=365, ge=1, le=1825)
    expires_at: datetime | None = None
    response_limit: int = Field(default=10000, ge=1, le=1000000)
    theme: Literal['indigo', 'teal', 'violet'] = 'indigo'
    duplicate_policy: Literal['allow', 'exact', 'email'] = 'exact'

    @model_validator(mode='after')
    def dates(self):
        if self.expires_at and self.expires_at.tzinfo is None:
            raise ValueError('Expiration requires a timezone offset')
        return self


class FormInput(Strict):
    title: str = Field(min_length=2, max_length=200)
    description: str = Field(default='', max_length=5000)
    fields: list[FormField] = Field(default_factory=list, max_length=150)
    settings: FormSettings = Field(default_factory=FormSettings)
    expected_version: int | None = Field(default=None, ge=1)

    @model_validator(mode='after')
    def valid(self):
        seen = set()
        for field in self.fields:
            if field.id in seen:
                raise ValueError('Field IDs must be unique')
            if field.visible_when and field.visible_when.field not in seen:
                raise ValueError('Visibility may depend only on preceding fields')
            seen.add(field.id)
        return self


class Eligibility(Strict):
    degrees: list[str] = Field(default_factory=list, max_length=30)
    branches: list[str] = Field(default_factory=list, max_length=100)
    graduation_years: list[int] = Field(default_factory=list, max_length=30)
    minimum_tenth: float | None = Field(default=None, ge=0, le=100)
    minimum_twelfth: float | None = Field(default=None, ge=0, le=100)
    minimum_cgpa: float | None = Field(default=None, ge=0, le=10)
    maximum_active_backlogs: int | None = Field(default=None, ge=0, le=100)
    maximum_historical_backlogs: int | None = Field(default=None, ge=0, le=100)
    skills: list[str] = Field(default_factory=list, max_length=100)
    certifications: list[str] = Field(default_factory=list, max_length=100)


class DriveInput(Strict):
    title: str = Field(min_length=2, max_length=200)
    code: str = Field(min_length=2, max_length=60, pattern=r'^[A-Za-z0-9_-]+$')
    company_id: UUID
    job_title: str = Field(min_length=2, max_length=200)
    description: str = Field(default='', max_length=10000)
    scheduled_at: datetime
    application_start: datetime
    application_end: datetime
    venue: str = Field(default='', max_length=200)
    open_colleges: bool = False
    eligibility: Eligibility = Field(default_factory=Eligibility)
    stages: list[str] = Field(default_factory=lambda: ['eligible', 'shortlisted', 'interview', 'selected', 'offered', 'joined'], min_length=2, max_length=15)
    form_version_id: UUID | None = None
    expected_version: int | None = None

    @model_validator(mode='after')
    def dates(self):
        if any(d.tzinfo is None for d in [self.scheduled_at, self.application_start, self.application_end]):
            raise ValueError('Dates require timezone offsets')
        if not self.application_start < self.application_end <= self.scheduled_at:
            raise ValueError('Registration must open before closing and close before the drive')
        allowed = {'eligible', 'shortlisted', 'assessment', 'interview', 'selected', 'offered', 'joined'}
        if len(set(self.stages)) != len(self.stages) or set(self.stages) - allowed or self.stages[0] != 'eligible':
            raise ValueError('Configure unique recruitment stages beginning with eligible')
        return self


class CollegeInput(Strict):
    name: str = Field(min_length=2, max_length=200)
    code: str = Field(min_length=2, max_length=60)
    university: str = Field(default='', max_length=200)
    state: str = Field(default='', max_length=100)


class ParticipationInput(Strict):
    college_id: UUID
    status: Literal['invited', 'approved', 'rejected'] = 'invited'
    coordinator: str = Field(default='', max_length=254)
    capacity: int | None = Field(default=None, ge=1, le=100000)


class SemesterResult(Strict):
    sgpa: float | None = Field(default=None, ge=0, le=10)
    cgpa: float | None = Field(default=None, ge=0, le=10)


class AcademicProfile(Strict):
    department: str = Field(default='', max_length=100)
    batch: str = Field(default='', max_length=100)
    diploma: float | None = Field(default=None, ge=0, le=100)
    current_semester: int | None = Field(default=None, ge=1, le=20)
    semesters: dict[str, SemesterResult] = Field(default_factory=dict, max_length=20)

    @model_validator(mode='after')
    def semester_numbers(self):
        if any(key not in {str(n) for n in range(1,21)} for key in self.semesters):
            raise ValueError('Semester numbers must be between 1 and 20')
        if self.current_semester and any(int(key) > self.current_semester for key in self.semesters):
            raise ValueError('Semester results cannot exceed the current semester')
        return self

    degree: str = Field(default='', max_length=100)
    branch: str = Field(default='', max_length=100)
    graduation_year: int | None = Field(default=None, ge=1950, le=2100)
    tenth: float | None = Field(default=None, ge=0, le=100)
    twelfth: float | None = Field(default=None, ge=0, le=100)
    cgpa: float | None = Field(default=None, ge=0, le=10)
    active_backlogs: int | None = Field(default=None, ge=0, le=100)
    historical_backlogs: int | None = Field(default=None, ge=0, le=100)
    skills: list[str] = Field(default_factory=list, max_length=100)
    certifications: list[str] = Field(default_factory=list, max_length=100)
    city: str = Field(default='', max_length=100)
    state: str = Field(default='', max_length=100)
    roll_number: str = Field(default='', max_length=100)


class Register(Strict):
    full_name: str = Field(min_length=2, max_length=200)
    email: str = Field(max_length=254, pattern=r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
    mobile: str = Field(default='', max_length=30)
    college_id: UUID
    profile: AcademicProfile = Field(default_factory=AcademicProfile)
    consent: bool
    website: str = Field(default='', max_length=100)  # Honeypot


class Submit(Strict):
    values: dict[str, Any] = Field(default_factory=dict)
    consent: bool
    elapsed_seconds: int | None = Field(default=None, ge=0, le=86400)
    campaign_token: str | None = Field(default=None, max_length=80)


class StageInput(Strict):
    stage: str = Field(max_length=30)
    reason: str = Field(min_length=3, max_length=2000)
    expected_version: int = Field(ge=1)


class BulkStages(Strict):
    applications: dict[UUID, int] = Field(min_length=1, max_length=100)
    stage: str = Field(max_length=30)
    reason: str = Field(min_length=3, max_length=2000)


class Review(Strict):
    identities: list[UUID] = Field(min_length=1, max_length=100)
    status: Literal['pending', 'approved', 'rejected']
    reason: str = Field(min_length=3, max_length=2000)


class ViewInput(Strict):
    module: Literal['external', 'drives', 'applications', 'forms']
    name: str = Field(min_length=1, max_length=100)
    filters: dict = Field(default_factory=dict, max_length=40)


class CampaignInput(Strict):
    form_id: UUID
    name: str = Field(min_length=2, max_length=200)


class Token(Strict):
    token: str = Field(min_length=32, max_length=100)


class CandidateUpdate(Strict):
    full_name: str = Field(min_length=2, max_length=200)
    mobile: str = Field(default='', max_length=30)
    profile: AcademicProfile


class DirectoryFilters(Strict):
    academic_filters: str | None = Field(default=None,max_length=16000)
    city: str = Field(default='', max_length=100)
    state: str = Field(default='', max_length=100)
    roll_number: str = Field(default='', max_length=100)
    email: str = Field(default='', max_length=254)
    mobile: str = Field(default='', max_length=30)
    name: str = Field(default='', max_length=200)
    reference: UUID | None = None
    min_tenth: float | None = Field(default=None, ge=0, le=100)
    min_twelfth: float | None = Field(default=None, ge=0, le=100)
    min_cgpa: float | None = Field(default=None, ge=0, le=10)
    max_active_backlogs: int | None = Field(default=None, ge=0, le=100)
    max_historical_backlogs: int | None = Field(default=None, ge=0, le=100)
    registered_after: datetime | None = None
    registered_before: datetime | None = None
    drive_id: UUID | None = None
    stage: str = Field(default='', max_length=30)
    eligibility: Literal['eligible', 'ineligible'] | None = None


class AssessmentContract(Strict):
    candidate_id: UUID
    application_id: UUID
    assessment_id: UUID
    attempt_id: UUID
    status: Literal['pending', 'in_progress', 'completed', 'cancelled']
    score: float | None = None
    evaluation: dict = Field(default_factory=dict)


class StaffCandidate(Strict):
    full_name: str = Field(min_length=2, max_length=200)
    email: str = Field(max_length=254, pattern=r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
    mobile: str = Field(default='', max_length=30)
    college_id: UUID
    profile: AcademicProfile = Field(default_factory=AcademicProfile)

class StaffCandidateBatch(Strict):
    items: list[StaffCandidate] = Field(min_length=1, max_length=500)


class StaffApplication(Strict):
    drive_id: UUID
    external_id: UUID | None = None
    student_id: UUID | None = None
    @model_validator(mode='after')
    def candidate(self):
        if (self.external_id is None)==(self.student_id is None):raise ValueError('Choose exactly one internal or external candidate')
        return self
