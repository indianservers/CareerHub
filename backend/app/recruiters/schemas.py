import re
from typing import Literal
from urllib.parse import urlsplit, urlunsplit
from pydantic import Field, field_validator
from ..discovery.schemas import Strict, safe_url, domain
from ..contact_validation import phone

def linkedin(value):
    if not value:return None
    value=safe_url(value);p=urlsplit(value)
    if p.scheme!='https' or p.hostname not in {'linkedin.com','www.linkedin.com'} or not re.fullmatch(r'/(in|company)/[A-Za-z0-9_%.-]+/?',p.path):
        raise ValueError('Use a supplied HTTPS LinkedIn profile or company URL')
    return urlunsplit(('https','www.linkedin.com',p.path.rstrip('/'),'',''))

def email(value):
    if not value:return None
    value=value.strip().lower()
    if not re.fullmatch(r'[^\s@]+@[^\s@]+\.[^\s@]+',value):raise ValueError('Enter a valid business email')
    return value

class Profile(Strict):
    name:str=Field(min_length=2,max_length=160)
    title:str|None=Field(default=None,max_length=120)
    company_name:str|None=Field(default=None,max_length=200)
    company_domain:str|None=Field(default=None,max_length=253)
    city:str|None=Field(default=None,max_length=120)
    country:str|None=Field(default=None,max_length=120)
    linkedin_url:str|None=Field(default=None,max_length=300)
    company_linkedin_url:str|None=Field(default=None,max_length=300)
    source_url:str|None=Field(default=None,max_length=1000)
    work_email:str|None=Field(default=None,max_length=254)
    work_phone:str|None=Field(default=None,max_length=30)
    email_available:bool=False
    name_obfuscated:bool=False
    provider_email_status:str|None=Field(default=None,max_length=80)
    @field_validator('company_domain')
    @classmethod
    def domains(cls,v):return domain(v)
    @field_validator('linkedin_url')
    @classmethod
    def links(cls,v):
        result=linkedin(v)
        if result and not urlsplit(result).path.startswith('/in/'):raise ValueError('A recruiter identity requires a supplied LinkedIn /in/ profile URL')
        return result
    @field_validator('company_linkedin_url')
    @classmethod
    def company_links(cls,v):
        result=linkedin(v)
        if result and not urlsplit(result).path.startswith('/company/'):raise ValueError('Use a supplied LinkedIn company URL')
        return result
    @field_validator('source_url')
    @classmethod
    def sources(cls,v):return safe_url(v)
    @field_validator('work_email')
    @classmethod
    def emails(cls,v):return email(v)
    @field_validator('work_phone')
    @classmethod
    def phones(cls,v):return phone(v)

class Filters(Strict):
    company_name:str=Field(default='',max_length=200)
    company_domain:str=Field(default='',max_length=253)
    company_location:str=Field(default='',max_length=120)
    contact_location:str=Field(default='',max_length=120)
    titles:list[str]=Field(default_factory=list,max_length=10)
    function:str=Field(default='',max_length=100)
    seniority:Literal['','owner','founder','c_suite','partner','vp','head','director','manager','senior','entry','intern']=''
    employment:Literal['','current']=''
    email_available:bool|None=None
    email_status:Literal['','verified','unverified','unavailable']=''
    saved:bool|None=None
    linked:bool|None=None
    @field_validator('company_domain')
    @classmethod
    def domains(cls,v):return domain(v) or ''
    @field_validator('titles')
    @classmethod
    def titles_valid(cls,v):
        if any(not x.strip() or len(x)>120 for x in v):raise ValueError('Use up to ten titles, each 1–120 characters')
        return [x.strip() for x in v]

class Search(Strict):
    provider:Literal['apollo','demo']='apollo'
    filters:Filters=Field(default_factory=Filters)
    page:int=Field(default=1,ge=1,le=10)
    size:int=Field(default=20,ge=1,le=25)
    company_id:str|None=None
    company_prospect_id:str|None=None

class Save(Strict):
    token:str|None=Field(default=None,max_length=20000)
    profile:Profile|None=None
    company_id:str|None=None
    company_prospect_id:str|None=None

class Change(Strict):
    expected_version:int=Field(ge=1)
    owner_id:str|None=None
    status:Literal['new','researching','relevant','archived']|None=None
    tags:list[str]|None=Field(default=None,max_length=30)
    notes:str|None=Field(default=None,max_length=10000)
    overrides:dict|None=None
    company_id:str|None=None
    company_prospect_id:str|None=None
    employment:Literal['provider_reported','officer_confirmed','potentially_outdated','conflicting','unknown']|None=None
    relationship:Literal['not_recorded','request_recorded','connected','no_response','unknown']|None=None
    do_not_contact:bool|None=None
    @field_validator('tags')
    @classmethod
    def valid_tags(cls,v):
        if v and any(not t.strip() or len(t)>60 for t in v):raise ValueError('Tags must contain 1–60 characters')
        return list(dict.fromkeys(t.strip() for t in v)) if v else v

class Billable(Strict):
    ids:list[str]=Field(min_length=1,max_length=5)
    operation:Literal['enrich','verify']
    refresh:bool=False

class Execute(Strict):
    quote:str=Field(max_length=20000)
    confirmed:Literal[True]

class Convert(Strict):
    expected_version:int=Field(ge=1)
    existing_contact_id:str|None=None
    company_id:str|None=None
    confirmed:Literal[True]

PRESETS={'Campus Recruitment':['Campus Recruiter','University Recruiter','Early Careers'], 'Talent Acquisition':['Talent Acquisition'], 'HR Manager':['HR Manager','Human Resources Manager'], 'Recruitment Head':['Head of Recruitment','Recruitment Director'], 'Founder/Co-founder':['Founder','Co-founder'], 'Hiring Manager':['Hiring Manager']}
