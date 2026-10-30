from datetime import datetime
from decimal import Decimal
from typing import Literal
from zoneinfo import ZoneInfo,ZoneInfoNotFoundError
from uuid import UUID
from pydantic import Field,field_validator,model_validator
from ..discovery.schemas import Strict,safe_url
from ..operations.eligibility import validate_rule

class Skill(Strict):
    name:str=Field(min_length=1,max_length=120)
    minimum_proficiency:Literal['any','beginner','intermediate','advanced','expert']='any'
    evidence:Literal['declared','document_supported','assessment_supported','officer_reviewed']='declared'

class Academic(Strict):
    level:Literal['class10','class12','diploma','degree','semester']
    minimum:Decimal=Field(ge=0,le=100,allow_inf_nan=False)
    unit:Literal['percentage','cgpa']
    scale:Decimal|None=Field(default=None,gt=0,le=100,allow_inf_nan=False)
    semester:int|None=Field(default=None,ge=1,le=20)
    @model_validator(mode='after')
    def valid(self):
        if self.unit=='cgpa' and (self.scale is None or self.minimum>self.scale):raise ValueError('CGPA thresholds require an explicit scale and a value within it')
        if (self.level=='semester')!=(self.semester is not None):raise ValueError('Semester conditions require a semester number')
        return self

ALLOWED_RULE_FIELDS={'graduation_year','course_id','department_id','specialization_id','active_backlogs','historical_backlogs','backlog_attempts','internship_months','certifications'}
def approved_expression(value):
    if value is None:return None
    parsed=validate_rule(value)
    def visit(n):
        if 'op'in n:
            for c in n['children']:visit(c)
        elif n['field'] not in ALLOWED_RULE_FIELDS:raise ValueError('Only whitelisted job-related fields are allowed; use explicit academic thresholds for grading')
    visit(parsed);return parsed

class Criteria(Strict):
    role_title:str=Field(min_length=2,max_length=200)
    description:str=Field(default='',max_length=20000)
    open_eligibility:bool=False
    hiring_type:Literal['unknown','internship','full_time','apprenticeship','other']='unknown'
    graduation_years:list[int]=Field(default_factory=list,max_length=20)
    course_ids:list[str]=Field(default_factory=list,max_length=100)
    department_ids:list[str]=Field(default_factory=list,max_length=100)
    academics:list[Academic]=Field(default_factory=list,max_length=30)
    required_semesters:list[int]=Field(default_factory=list,max_length=20)
    active_backlog_limit:int|None=Field(default=None,ge=0,le=100)
    historical_backlog_limit:int|None=Field(default=None,ge=0,le=100)
    required_skills:list[Skill]=Field(default_factory=list,max_length=50)
    preferred_skills:list[Skill]=Field(default_factory=list,max_length=50)
    location:str=Field(default='',max_length=200)
    work_mode:Literal['unknown','onsite','hybrid','remote']='unknown'
    compensation_min:Decimal|None=Field(default=None,ge=0,allow_inf_nan=False)
    compensation_max:Decimal|None=Field(default=None,ge=0,allow_inf_nan=False)
    compensation_currency:str=Field(default='INR',min_length=3,max_length=3)
    compensation_period:Literal['unknown','hour','month','year','total']='unknown'
    deadline:datetime|None=None
    timezone:str='Asia/Kolkata'
    openings:int|None=Field(default=None,ge=1,le=100000)
    additional_rules:dict|None=None
    source_url:str|None=None
    ambiguities:list[str]=Field(default_factory=list,max_length=30)
    @field_validator('additional_rules')
    @classmethod
    def rules(cls,v):return approved_expression(v)
    @field_validator('source_url')
    @classmethod
    def url(cls,v):return safe_url(v)
    @model_validator(mode='after')
    def valid(self):
        if self.deadline and self.deadline.tzinfo is None:raise ValueError('Deadline requires an explicit UTC offset')
        try:ZoneInfo(self.timezone)
        except ZoneInfoNotFoundError:raise ValueError('Choose a valid IANA timezone')
        if self.compensation_min is not None and self.compensation_max is not None and self.compensation_min>self.compensation_max:raise ValueError('Compensation minimum exceeds maximum')
        if any(not 1900<=x<=2200 for x in self.graduation_years):raise ValueError('Invalid graduation year')
        if any(not 1<=x<=20 for x in self.required_semesters):raise ValueError('Semester numbers must be 1–20')
        names=[x.name.casefold() for x in self.required_skills+self.preferred_skills]
        if len(names)!=len(set(names)):raise ValueError('Each skill must occur once across required/preferred criteria')
        return self

class Save(Strict):
    criteria:Criteria
    company_id:str|None=None
    company_prospect_id:str|None=None
    job_opening_id:str|None=None
    source_id:str|None=None
    owner_id:str|None=None
    expected_version:int|None=Field(default=None,ge=1)

class Cohort(Strict):
    graduation_year:int|None=Field(default=None,ge=1900,le=2200)
    course_id:str|None=None
    department_id:str|None=None
    skills:list[str]=Field(default_factory=list,max_length=20)
    preferred_location:str=Field(default='',max_length=120)
    work_mode:Literal['','onsite','hybrid','remote']=''
    student_ids:list[str]|None=Field(default=None,max_length=20000)
    @field_validator('course_id','department_id')
    @classmethod
    def ids(cls,v):return str(UUID(v)) if v else v
    @field_validator('student_ids')
    @classmethod
    def student_ids_valid(cls,v):return sorted(set(str(UUID(x)) for x in v)) if v is not None else None

class Config(Strict):
    required_weight:int=Field(default=60,ge=0,le=100)
    preferred_weight:int=Field(default=25,ge=0,le=100)
    evidence_weight:int=Field(default=15,ge=0,le=100)
    aliases:dict[str,str]=Field(default_factory=dict,max_length=300)
    approved_course_equivalents:dict[str,list[str]]=Field(default_factory=dict,max_length=100)
    certification_skills:dict[str,list[str]]=Field(default_factory=dict,max_length=100)
    assessment_pass_percent:int=Field(default=60,ge=0,le=100)
    @model_validator(mode='after')
    def valid(self):
        if self.required_weight+self.preferred_weight+self.evidence_weight!=100:raise ValueError('Weights must sum to 100')
        self.aliases={k.strip():v.strip() for k,v in self.aliases.items()}
        if len({k.casefold() for k in self.aliases})!=len(self.aliases):raise ValueError('Alias names must be unique without case differences')
        for mapping in (self.certification_skills,self.approved_course_equivalents):
            if any(not key.strip() or len(key)>200 or len(values)>100 or any(not v.strip() or len(v)>200 for v in values) for key,values in mapping.items()):raise ValueError('Mapping keys and values must be bounded, nonempty names')
        for alias,canonical in self.aliases.items():
            if not alias.strip() or not canonical.strip() or len(alias)>120 or len(canonical)>120:raise ValueError('Aliases require bounded skill names')
            if {alias.casefold(),canonical.casefold()}=={'java','javascript'}:raise ValueError('Java and JavaScript are distinct skills')
            if canonical.casefold() in {k.casefold() for k in self.aliases} and canonical.casefold()!=alias.casefold():raise ValueError('Aliases must map directly to canonical names, without chains')
        return self

class Proposal(Strict):
    criteria:Criteria
    evidence:list[dict]=Field(default_factory=list,max_length=100)
    missing:list[str]=Field(default_factory=list,max_length=40)

class SourceText(Strict):
    name:str=Field(default='Pasted job description',max_length=200)
    text:str=Field(min_length=10,max_length=50000)

class Select(Strict):
    student_ids:list[str]=Field(min_length=1,max_length=500)
    action:Literal['include','remove','review','select','reject']
    reason:str=Field(min_length=3,max_length=2000)
    notes:str=Field(default='',max_length=4000)
    reviewer_id:str|None=None
    expected_version:int=Field(ge=1)
