from datetime import datetime
from sqlalchemy import String, Text, JSON, ForeignKey, UniqueConstraint, DateTime
from sqlalchemy.orm import Mapped, mapped_column
from ..core import Base
from ..models import Scoped

class Prospect(Scoped, Base):
    __tablename__='recruiter_prospects'
    identity:Mapped[str]=mapped_column(String(350))
    profile:Mapped[dict]=mapped_column(JSON)
    overrides:Mapped[dict]=mapped_column(JSON,default=dict)
    origin:Mapped[str]=mapped_column(String(30),default='manual')
    owner_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    status:Mapped[str]=mapped_column(String(30),default='new',index=True)
    tags:Mapped[list]=mapped_column(JSON,default=list)
    notes:Mapped[str]=mapped_column(Text,default='')
    company_id:Mapped[str|None]=mapped_column(ForeignKey('companies.id'))
    company_prospect_id:Mapped[str|None]=mapped_column(ForeignKey('company_prospects.id'))
    contact_id:Mapped[str|None]=mapped_column(ForeignKey('company_hr_contacts.id'))
    employment:Mapped[str]=mapped_column(String(30),default='unknown')
    relationship:Mapped[str]=mapped_column(String(30),default='not_recorded')
    do_not_contact:Mapped[bool]=mapped_column(default=False)
    record_version:Mapped[int]=mapped_column(default=1)
    __table_args__=(UniqueConstraint('institution_id','identity'),)

class Source(Scoped, Base):
    __tablename__='recruiter_sources'
    prospect_id:Mapped[str]=mapped_column(ForeignKey('recruiter_prospects.id'),index=True)
    provider:Mapped[str]=mapped_column(String(30))
    external_id:Mapped[str]=mapped_column(String(200))
    facts:Mapped[dict]=mapped_column(JSON)
    fetched_at:Mapped[datetime]=mapped_column(DateTime(timezone=True))
    __table_args__=(UniqueConstraint('institution_id','provider','external_id'),)

class Verification(Scoped, Base):
    __tablename__='contact_verifications'
    prospect_id:Mapped[str]=mapped_column(ForeignKey('recruiter_prospects.id'),index=True)
    method:Mapped[str]=mapped_column(String(40))
    subject_hash:Mapped[str]=mapped_column(String(64))
    result:Mapped[str]=mapped_column(String(40))
    provider_result:Mapped[str]=mapped_column(String(80))
    checked_at:Mapped[datetime|None]=mapped_column(DateTime(timezone=True))
    source:Mapped[str|None]=mapped_column(String(1000))

class Activity(Scoped, Base):
    __tablename__='recruiter_activities'
    prospect_id:Mapped[str]=mapped_column(ForeignKey('recruiter_prospects.id'),index=True)
    actor_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    kind:Mapped[str]=mapped_column(String(40))
    detail:Mapped[dict]=mapped_column(JSON,default=dict)

class SavedSearch(Scoped, Base):
    __tablename__='recruiter_searches'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    name:Mapped[str]=mapped_column(String(120))
    query:Mapped[dict]=mapped_column(JSON)
    __table_args__=(UniqueConstraint('institution_id','user_id','name'),)

class Usage(Scoped, Base):
    """Durable dispatch ledger. An uncertain paid attempt is never automatically retried."""
    __tablename__='recruiter_usage'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    prospect_id:Mapped[str|None]=mapped_column(ForeignKey('recruiter_prospects.id'))
    operation:Mapped[str]=mapped_column(String(30))
    fingerprint:Mapped[str]=mapped_column(String(64))
    status:Mapped[str]=mapped_column(String(30),default='submitting')
    units:Mapped[int]=mapped_column(default=1)
    retry_after:Mapped[int|None]
    __table_args__=(UniqueConstraint('institution_id','operation','fingerprint'),)

class Import(Scoped, Base):
    __tablename__='recruiter_imports'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    digest:Mapped[str]=mapped_column(String(64))
    rows:Mapped[list]=mapped_column(JSON)
    result:Mapped[dict|None]=mapped_column(JSON)
    __table_args__=(UniqueConstraint('institution_id','user_id','digest'),)
