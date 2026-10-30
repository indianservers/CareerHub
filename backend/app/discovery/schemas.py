from datetime import date
from typing import Literal
from urllib.parse import urlsplit,urlunsplit
import ipaddress,re
from pydantic import BaseModel,Field,field_validator,model_validator,ConfigDict

class Strict(BaseModel):
    model_config=ConfigDict(extra='forbid',str_strip_whitespace=True)

def safe_url(value):
    if not value:return None
    p=urlsplit(value)
    if p.scheme not in {'http','https'} or not p.hostname or p.username or p.password or p.port not in {None,80,443}:raise ValueError('Use a public HTTP(S) URL without credentials')
    host=p.hostname.encode('idna').decode().lower().rstrip('.')
    try:ipaddress.ip_address(host);raise ValueError('Use a public website hostname, not an IP address')
    except ValueError as e:
        if str(e).startswith('Use a public'):raise
    if '.' not in host or host.endswith(('.local','.localhost','.internal')) or not re.fullmatch(r'[a-z0-9.-]+',host):raise ValueError('Use a public website hostname')
    return urlunsplit((p.scheme,host,p.path,p.query,''))

def domain(value):
    if not value:return None
    return urlsplit(safe_url(value if '://' in value else 'https://'+value)).hostname.removeprefix('www.')

class Profile(Strict):
    name:str=Field(min_length=2,max_length=200)
    website:str|None=Field(default=None,max_length=1000)
    linkedin_url:str|None=Field(default=None,max_length=1000)
    source_url:str|None=Field(default=None,max_length=1000)
    logo_url:str|None=Field(default=None,max_length=1000)
    description:str|None=Field(default=None,max_length=5000)
    industry:str|None=Field(default=None,max_length=150)
    country:str|None=Field(default=None,max_length=120)
    region:str|None=Field(default=None,max_length=120)
    city:str|None=Field(default=None,max_length=120)
    company_type:Literal['startup','sme','enterprise','unknown']='unknown'
    employee_range:str|None=Field(default=None,max_length=80)
    founded_year:int|None=Field(default=None,ge=1600,le=date.today().year)
    funding_stage:str|None=Field(default=None,max_length=100)
    funding_date:date|None=None
    funding_amount:float|None=Field(default=None,ge=0,allow_inf_nan=False)
    funding_currency:str|None=Field(default=None,min_length=3,max_length=3)
    operating_status:str|None=Field(default=None,max_length=40)
    # Phase 1 does not infer hiring or retain contact/personal information.
    @field_validator('website','linkedin_url','source_url','logo_url')
    @classmethod
    def urls(cls,v):return safe_url(v)

class Filters(Strict):
    keyword:str=Field(default='',max_length=200)
    country:str=Field(default='',max_length=120)
    region:str=Field(default='',max_length=120)
    city:str=Field(default='',max_length=120)
    industry:str=Field(default='',max_length=150)
    company_type:Literal['','startup','sme','enterprise','unknown']=''
    employee_range:str=Field(default='',max_length=80)
    founded_min:int|None=Field(default=None,ge=1600,le=date.today().year)
    founded_max:int|None=Field(default=None,ge=1600,le=date.today().year)
    funding_stage:str=Field(default='',max_length=100)
    funding_from:date|None=None
    funding_to:date|None=None
    funding_min:float|None=Field(default=None,ge=0,allow_inf_nan=False)
    funding_max:float|None=Field(default=None,ge=0,allow_inf_nan=False)
    operating_status:str=Field(default='',max_length=40)
    has_website:bool|None=None
    saved:bool|None=None
    in_companies:bool|None=None
    @model_validator(mode='after')
    def ranges(self):
        for low,high in [('founded_min','founded_max'),('funding_min','funding_max'),('funding_from','funding_to')]:
            if getattr(self,low) is not None and getattr(self,high) is not None and getattr(self,low)>getattr(self,high):raise ValueError(low+' exceeds '+high)
        return self

class Search(Strict):
    provider:Literal['crunchbase','demo']='crunchbase'
    filters:Filters=Field(default_factory=Filters)
    sort:Literal['relevance','name','-name','rank']='relevance'
    size:int=Field(default=20,ge=1,le=25)
    cursor:str|None=Field(default=None,max_length=6000)

class Save(Strict):
    token:str=Field(max_length=20000)

class Change(Strict):
    expected_version:int=Field(ge=1)
    owner_id:str|None=None
    status:Literal['new','researching','shortlisted','archived']|None=None
    tags:list[str]|None=Field(default=None,max_length=30)
    notes:str|None=Field(default=None,max_length=10000)
    overrides:dict|None=None
    @field_validator('tags')
    @classmethod
    def tags_valid(cls,v):
        if v and any(not x or len(x)>60 for x in v):raise ValueError('Tags need 1–60 characters')
        return list(dict.fromkeys(v)) if v is not None else v

class Convert(Strict):
    expected_version:int=Field(ge=1)
    company_id:str|None=None
    confirm_possible_duplicates:bool=False
    fields:dict=Field(default_factory=dict)
