from datetime import datetime
from decimal import Decimal
from uuid import UUID
from typing import Literal
from pydantic import Field, model_validator
from ..student360.schemas import Strict
from ..contact_validation import phone


class CompanyInput(Strict):
    contact_email:str|None=Field(default=None,max_length=254)
    contact_phone:str|None=Field(default=None,max_length=30)
    city:str|None=Field(default=None,max_length=100)
    state:str|None=Field(default=None,max_length=100)
    country:str|None=Field(default=None,max_length=100)
    postal_code:str|None=Field(default=None,max_length=20)

    @model_validator(mode='after')
    def contact_details(self):
        if self.contact_email and ('@' not in self.contact_email or any(c.isspace() for c in self.contact_email)):
            raise ValueError('Enter a valid company email')
        if self.contact_phone: phone(self.contact_phone)
        return self

    description:str|None=Field(default=None,max_length=5000)
    address:str|None=Field(default=None,max_length=2000)
    notes:str|None=Field(default=None,max_length=5000)
    tags:str|None=Field(default=None,max_length=1000)
    hiring_status:Literal['active_hiring','closed','unknown']='unknown'
    name:str=Field(min_length=2,max_length=200)
    legal_name:str|None=Field(default=None,max_length=200)
    trading_name:str|None=Field(default=None,max_length=200)
    website:str=Field(default='',max_length=300)
    industry:str=Field(default='',max_length=100)
    sector:str|None=Field(default=None,max_length=120)
    headquarters:str|None=Field(default=None,max_length=200)
    company_size:str|None=Field(default=None,max_length=80)
    status:Literal['prospect','contacted','interested','confirmed','active','completed','archived']='prospect'
    hiring_preferences:str|None=Field(default=None,max_length=5000)
    relationship_owner_id:UUID|None=None


class HRInput(Strict):
    responsibilities:str|None=Field(default=None,max_length=5000)
    reporting_to:str|None=Field(default=None,max_length=160)
    availability:str|None=Field(default=None,max_length=500)

    alternate_email:str|None=Field(default=None,max_length=254)
    office_phone:str|None=Field(default=None,max_length=30)
    extension:str|None=Field(default=None,max_length=15)
    linkedin_url:str|None=Field(default=None,max_length=300)
    assigned_owner_id:UUID|None=None
    tags:str|None=Field(default=None,max_length=1000)
    notes:str|None=Field(default=None,max_length=5000)
    full_name:str=Field(min_length=2,max_length=160)
    designation:str|None=Field(default=None,max_length=120)
    department:str|None=Field(default=None,max_length=120)
    official_email:str|None=Field(default=None,max_length=254)
    business_phone:str|None=Field(default=None,max_length=30)
    whatsapp_number:str|None=Field(default=None,max_length=30)
    preferred_channel:Literal['email','phone','whatsapp','other']='email'
    office_location:str|None=Field(default=None,max_length=180)
    contact_status:Literal['active','inactive']='active'
    is_primary:bool=False

    @model_validator(mode='after')
    def contact_formats(self):
        for field in ['business_phone','whatsapp_number','office_phone']:
            if getattr(self,field):phone(getattr(self,field))
        return self


class JobInput(Strict):
    hr_contact_ids:list[UUID]=Field(default_factory=list,max_length=30)
    internship_duration_months:int|None=Field(default=None,ge=1,le=60)
    monthly_stipend:Decimal|None=Field(default=None,ge=0,max_digits=14,decimal_places=2)
    conversion_conditions:str|None=Field(default=None,max_length=5000)
    company_id:UUID
    job_title:str=Field(min_length=2,max_length=200)
    job_code:str=Field(min_length=1,max_length=60)
    description:str=Field(min_length=10,max_length=15000)
    employment_type:Literal['full_time','internship','contract','internship_to_full_time']='full_time'
    work_arrangement:Literal['onsite','remote','hybrid']='onsite'
    locations:list[str]=Field(default_factory=list,max_length=30)
    eligible_degree_programs:list[UUID]=Field(default_factory=list,max_length=50)
    eligible_branches:list[str]=Field(default_factory=list,max_length=50)
    graduation_batch:list[int]=Field(default_factory=list,max_length=20)
    minimum_class10_percentage:Decimal|None=Field(default=None,ge=0,le=100)
    minimum_class12_percentage:Decimal|None=Field(default=None,ge=0,le=100)
    minimum_diploma_percentage:Decimal|None=Field(default=None,ge=0,le=100)
    minimum_degree_cgpa:Decimal|None=Field(default=None,ge=0,le=100)
    minimum_degree_percentage:Decimal|None=Field(default=None,ge=0,le=100)
    maximum_active_backlogs:int|None=Field(default=None,ge=0)
    maximum_historical_backlogs:int|None=Field(default=None,ge=0)
    maximum_education_gap_months:int|None=Field(default=None,ge=0)
    required_skills:list[str]=Field(default_factory=list,max_length=100)
    preferred_skills:list[str]=Field(default_factory=list,max_length=100)
    fixed_compensation:Decimal=Field(default=Decimal('0.00'),ge=0,max_digits=14,decimal_places=2)
    variable_compensation:Decimal=Field(default=Decimal('0.00'),ge=0,max_digits=14,decimal_places=2)
    currency:str=Field(default='INR',min_length=3,max_length=3)
    service_agreement:str|None=Field(default=None,max_length=5000)
    vacancies:int=Field(gt=0,le=100000)
    application_deadline:datetime
    recruitment_process:str=Field(default='',max_length=5000)
    required_documents:list[str]=Field(default_factory=list,max_length=30)
    status:Literal['draft','open','closed','archived']='draft'

    @model_validator(mode='after')
    def timezone(self):
        if self.application_deadline.tzinfo is None: raise ValueError('Application deadline needs a timezone offset')
        if self.employment_type in {'internship','internship_to_full_time'} and (self.internship_duration_months is None or self.monthly_stipend is None):
            raise ValueError('Internships require duration and monthly stipend (zero for unpaid)')
        if self.employment_type=='internship_to_full_time' and not (self.conversion_conditions or '').strip():
            raise ValueError('Record internship conversion conditions')
        return self


class DriveInput(Strict):
    company_id:UUID
    title:str=Field(min_length=3,max_length=200)
    description:str=Field(default='',max_length=15000)
    academic_year:str=Field(default='',max_length=20)
    eligible_batch_ids:list[UUID]=Field(default_factory=list,max_length=100)
    meeting_url:str|None=Field(default=None,max_length=500)
    internal_notes:str|None=Field(default=None,max_length=5000)
    assistant_id:UUID|None=None
    hr_contact_id:UUID|None=None
    backup_hr_contact_id:UUID|None=None
    relationship_owner_id:UUID|None=None
    coordinator_id:UUID|None=None
    campus_id:UUID|None=None
    mode:Literal['on_campus','off_campus','online','hybrid']='on_campus'
    venue:str|None=Field(default=None,max_length=200)
    application_start:datetime
    application_end:datetime
    scheduled_at:datetime

    @model_validator(mode='after')
    def dates(self):
        if self.backup_hr_contact_id and self.backup_hr_contact_id==self.hr_contact_id:raise ValueError('Primary and backup HR contacts must differ')
        if self.meeting_url and not self.meeting_url.startswith('https://'):raise ValueError('Meeting links require HTTPS')
        if any(value.tzinfo is None for value in [self.application_start,self.application_end,self.scheduled_at]):
            raise ValueError('Drive timestamps require timezone offsets')
        if self.application_end<=self.application_start or self.scheduled_at<self.application_start:
            raise ValueError('Invalid application window or drive schedule')
        return self


class CalendarInput(Strict):
    expected_attendees:int=Field(default=0,ge=0,le=20000)
    drive_id:UUID
    title:str=Field(min_length=3,max_length=200)
    event_type:Literal['company_visit','pre_placement_talk','application_deadline','online_assessment','aptitude_test','group_discussion','technical_interview','hr_interview','offer_announcement','joining_deadline']
    starts_at:datetime
    ends_at:datetime
    coordinator_id:UUID|None=None
    hr_contact_id:UUID|None=None
    department_ids:list[UUID]=Field(default_factory=list,max_length=50)
    resource_ids:list[UUID]=Field(default_factory=list,max_length=50)

    @model_validator(mode='after')
    def dates(self):
        if self.starts_at.tzinfo is None or self.ends_at.tzinfo is None or self.ends_at<=self.starts_at:
            raise ValueError('Calendar events require ordered timestamps with timezone offsets')
        return self


class RuleSetInput(Strict):
    name:str=Field(min_length=1,max_length=160)
    company_id:UUID|None=None
    job_role_id:UUID|None=None
    is_template:bool=False
    draft:bool=False
    expression:dict


class RuleVersionInput(Strict):
    expression:dict|None=None
    restore_version_id:UUID|None=None
    draft:bool=False

    @model_validator(mode='after')
    def source(self):
        if (self.expression is None)==(self.restore_version_id is None):
            raise ValueError('Supply either an expression or a restore source')
        return self


class EvaluationInput(Strict):
    student_ids:list[UUID]|None=Field(default=None,max_length=20000)
    preview_only:bool=False


class ShortlistInput(Strict):
    name:str=Field(min_length=1,max_length=160)
    job_role_id:UUID
    rule_version_id:UUID
    student_ids:list[UUID]|None=Field(default=None,max_length=20000)
    finalized:bool=False
    filters:dict=Field(default_factory=dict)


class DriveStatusInput(Strict):
    status:Literal['scheduled','approved','published','applications_open','applications_closed','in_progress','completed','postponed','cancelled','archived']
    expected_version:int=Field(ge=1)
    reason:str|None=Field(default=None,max_length=2000)
