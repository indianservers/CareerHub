from datetime import datetime
from typing import Literal
from uuid import UUID
from zoneinfo import ZoneInfo,ZoneInfoNotFoundError
from pydantic import Field,model_validator,field_validator
from ..discovery.schemas import Strict,safe_url

STAGES=['researching','ready_to_contact','contacted','replied','meeting_planned','drive_planned','hiring_in_progress','relationship_active','closed']
Purpose=Literal['introduction','campus_proposal','internship_proposal','follow_up','meeting_request','candidate_submission']
class OpportunityInput(Strict):
    company_id:UUID
    title:str=Field(min_length=3,max_length=200)
    contact_ids:list[UUID]=Field(default_factory=list,max_length=50)
    requirement_id:UUID|None=None
    shortlist_id:UUID|None=None
    owner_id:UUID|None=None
    next_action:str=Field(default='',max_length=500)
    due_at:datetime|None=None
    notes:str=Field(default='',max_length=10000)
    expected_version:int|None=Field(default=None,ge=1)
    acknowledge_duplicate:bool=False
    @field_validator('due_at')
    @classmethod
    def aware(cls,v):
        if v and v.tzinfo is None:raise ValueError('Use an explicit timezone offset')
        return v
class StageInput(Strict):
    stage:Literal['researching','ready_to_contact','contacted','replied','meeting_planned','drive_planned','hiring_in_progress','relationship_active','closed']
    reason:str=Field(min_length=3,max_length=2000)
    expected_version:int=Field(ge=1)
class DraftInput(Strict):
    purpose:Purpose='introduction'
    contact_ids:list[UUID]=Field(min_length=1,max_length=100)
    subject:str=Field(min_length=1,max_length=200)
    body:str=Field(min_length=1,max_length=20000)
    template_id:UUID|None=None
    submission_id:UUID|None=None
    meeting_id:UUID|None=None
    expected_version:int|None=Field(default=None,ge=1)
    @field_validator('subject')
    @classmethod
    def header(cls,v):
        if any(c in v for c in '\r\n'):raise ValueError('Subject must be one line')
        return v
class Review(Strict):
    expected_version:int=Field(ge=1)
    reason:str=Field(min_length=3,max_length=2000)
    action:Literal['request_review','approve','return']='approve'
class Send(Strict):
    idempotency_key:str=Field(min_length=8,max_length=100)
    fingerprint:str=Field(min_length=64,max_length=64)
    confirmed:Literal[True]
class EventInput(Strict):
    kind:Literal['call','reply_received','note']
    notes:str=Field(min_length=3,max_length=5000)
    contact_id:UUID|None=None
    occurred_at:datetime
    request_key:str=Field(min_length=8,max_length=80)
    @field_validator('occurred_at')
    @classmethod
    def aware(cls,v):
        if v.tzinfo is None:raise ValueError('Record an explicit timezone offset')
        return v
class FollowInput(Strict):
    title:str=Field(min_length=3,max_length=200)
    contact_id:UUID|None=None
    assigned_to:UUID|None=None
    due_at:datetime
    priority:Literal['low','normal','high']='normal'
    notes:str=Field(min_length=3,max_length=5000)
    @field_validator('due_at')
    @classmethod
    def aware(cls,v):
        if v.tzinfo is None:raise ValueError('Due time needs a timezone offset')
        return v
class MeetingInput(Strict):
    title:str=Field(min_length=3,max_length=200)
    starts_at:datetime
    ends_at:datetime
    timezone:str='Asia/Kolkata'
    contact_ids:list[UUID]=Field(default_factory=list,max_length=50)
    user_ids:list[UUID]=Field(default_factory=list,max_length=50)
    location:str=Field(default='',max_length=500)
    meeting_url:str|None=None
    notes:str=Field(default='',max_length=5000)
    outcome:str=Field(default='',max_length=5000)
    status:Literal['draft','scheduled','completed','cancelled']='draft'
    request_key:str=Field(min_length=8,max_length=100)
    expected_version:int|None=Field(default=None,ge=1)
    @model_validator(mode='after')
    def valid(self):
        if self.starts_at.tzinfo is None or self.ends_at.tzinfo is None or self.ends_at<=self.starts_at:raise ValueError('Use ordered timestamps with explicit offsets')
        try:ZoneInfo(self.timezone)
        except ZoneInfoNotFoundError:raise ValueError('Use an IANA timezone')
        if self.meeting_url:self.meeting_url=safe_url(self.meeting_url)
        return self
class SubmissionInput(Strict):
    shortlist_id:UUID
    student_ids:list[UUID]=Field(min_length=1,max_length=500)
    fields:list[str]=Field(default_factory=lambda:['name','department','graduation_year','outcome','alignment'],min_length=1,max_length=12)
class WatchInput(Strict):
    kind:Literal['company','prospect','saved_search','requirement','contact']
    target_id:UUID
    frequency_hours:Literal[6,24,168]=24
    paused:bool=False
    in_app:bool=True
    digest:bool=False
    expected_version:int|None=Field(default=None,ge=1)
class Policy(Strict):
    batch_limit:int=Field(default=50,ge=1,le=500)
    daily_limit:int=Field(default=200,ge=1,le=5000)
    user_daily_limit:int=Field(default=100,ge=1,le=1000)
    sender:str=Field(default='',max_length=254)
    mode:Literal['local','external']='local'
    enabled:bool=True
    expected_version:int=Field(default=0,ge=0)
