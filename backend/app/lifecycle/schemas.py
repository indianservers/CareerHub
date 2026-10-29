from datetime import datetime, date
from decimal import Decimal
from uuid import UUID
from typing import Literal
from pydantic import Field, model_validator
from ..student360.schemas import Strict

class Competency(Strict):
    name: str = Field(min_length=1, max_length=100)
    maximum: Decimal = Field(gt=0, le=1000)

class RoundInput(Strict):
    job_role_id: UUID
    name: str = Field(min_length=2,max_length=120)
    sequence: int = Field(ge=1,le=1000)
    assessment_type: Literal['resume_screening','online_assessment','aptitude_test','coding_test','group_discussion','technical_interview','managerial_interview','hr_interview','final_selection']
    duration_minutes: int = Field(default=60,ge=5,le=1440)
    maximum_score: Decimal = Field(default=Decimal('100'),gt=0,le=10000)
    passing_score: Decimal = Field(default=Decimal('50'),ge=0,le=10000)
    rubric: list[Competency] = Field(default_factory=list,max_length=30)
    @model_validator(mode='after')
    def valid(self):
        if self.passing_score > self.maximum_score: raise ValueError('Passing score exceeds maximum')
        if self.rubric and (len({item.name for item in self.rubric}) != len(self.rubric) or sum(item.maximum for item in self.rubric) != self.maximum_score): raise ValueError('Unique competency maxima must sum to round maximum')
        return self

class ScheduleInput(Strict):
    round_id: UUID
    application_ids: list[UUID] = Field(min_length=1,max_length=2000)
    starts_at: datetime
    venue: str | None = Field(default=None,max_length=200)
    meeting_url: str | None = Field(default=None,max_length=500)
    interviewer_id: UUID | None = None
    interviewer_name: str | None = Field(default=None,max_length=160)
    resource_ids: list[UUID] = Field(default_factory=list,max_length=30)
    allow_parallel: bool = False
    @model_validator(mode='after')
    def valid(self):
        if self.starts_at.tzinfo is None: raise ValueError('Schedule needs timezone offset')
        if not self.venue and not self.meeting_url: raise ValueError('Provide a venue or meeting link')
        if self.meeting_url and not self.meeting_url.startswith('https://'): raise ValueError('Meeting links require HTTPS')
        if len(set(self.application_ids)) != len(self.application_ids): raise ValueError('Duplicate application selection')
        return self

class AttendanceInput(Strict):
    status: Literal['present','absent','late','rescheduled','excused','not_marked']
    expected_version: int = Field(ge=1)
    reason: str = Field(default='',max_length=2000)

class EvaluationInput(Strict):
    scores: dict[str, Decimal]
    factual_notes: str = Field(default='',max_length=4000)
    confidential_comments: str = Field(default='',max_length=4000)
    recommendation: Literal['qualified','not_qualified','on_hold','awaiting_evaluation']
    expected_version: int = Field(ge=1)
    @model_validator(mode='after')
    def valid(self):
        if not self.scores or len(self.scores)>30 or any(not value.is_finite() or value<0 for value in self.scores.values()): raise ValueError('Provide finite nonnegative competency scores')
        return self

class OfferInput(Strict):
    application_id: UUID
    offered_at: date
    offered_location: str = Field(min_length=1,max_length=200)
    annual_ctc: Decimal = Field(gt=0,max_digits=14,decimal_places=2)
    fixed_compensation: Decimal = Field(ge=0,max_digits=14,decimal_places=2)
    variable_compensation: Decimal = Field(default=Decimal('0'),ge=0,max_digits=14,decimal_places=2)
    joining_bonus: Decimal = Field(default=Decimal('0'),ge=0,max_digits=14,decimal_places=2)
    currency: str = Field(default='INR',min_length=3,max_length=3)
    benefits: str = Field(default='',max_length=5000)
    service_agreement: str = Field(default='',max_length=5000)
    joining_date: date
    acceptance_deadline: datetime
    authorized_notes: str = Field(default='',max_length=5000)
    @model_validator(mode='after')
    def valid(self):
        if self.acceptance_deadline.tzinfo is None: raise ValueError('Deadline needs timezone offset')
        if self.fixed_compensation + self.variable_compensation != self.annual_ctc: raise ValueError('Annual CTC must equal fixed plus variable compensation; joining bonus is separate')
        if self.joining_date < self.offered_at or self.acceptance_deadline.date() < self.offered_at: raise ValueError('Offer dates are inconsistent')
        return self

class StateInput(Strict):
    status: str = Field(min_length=1,max_length=40)
    expected_version: int = Field(ge=1)
    reason: str = Field(default='',max_length=2000)

class PolicyRules(Strict):
    maximum_active_applications: int | None = Field(default=None,ge=1,le=1000)
    maximum_offers: int | None = Field(default=None,ge=1,le=100)
    maximum_accepted_offers: int | None = Field(default=None,ge=1,le=100)
    block_applications_after_acceptance: bool = False
    minimum_salary_multiplier: Decimal | None = Field(default=None,ge=1,le=100)
    dream_threshold: Decimal | None = Field(default=None,ge=0,max_digits=14,decimal_places=2)
    super_dream_threshold: Decimal | None = Field(default=None,ge=0,max_digits=14,decimal_places=2)
    allow_dream_after_offer: bool = False
    allow_super_dream_after_offer: bool = False
    reapplication_cooling_days: int = Field(default=0,ge=0,le=3650)
    restricted_company_ids: list[UUID] = Field(default_factory=list,max_length=100)

class PolicyInput(Strict):
    name: str = Field(min_length=2,max_length=160)
    rules: PolicyRules

class ExceptionInput(Strict):
    policy_id: UUID
    student_id: UUID
    job_role_id: UUID | None = None
    rule_keys: list[str] = Field(min_length=1,max_length=20)
    reason: str = Field(min_length=5,max_length=2000)
    expires_at: datetime

class BulkInput(Strict):
    kind: Literal['application_status','schedule','attendance','results','offers']
    drive_id: UUID
    payload: dict
    idempotency_key: str = Field(min_length=8,max_length=80)

class RescheduleInput(Strict):
    starts_at: datetime
    expected_version: int = Field(ge=1)
    @model_validator(mode='after')
    def valid(self):
        if self.starts_at.tzinfo is None: raise ValueError('Timezone offset required')
        return self

class CommunicationInput(Strict):
    drive_id: UUID
    subject: str = Field(min_length=3,max_length=200)
    body: str = Field(min_length=10,max_length=20000)
    channel: Literal['email','whatsapp']
    application_statuses: list[str] = Field(default_factory=list,max_length=20)
