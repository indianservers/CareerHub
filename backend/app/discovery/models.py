"""Phase 1 discovery models. Normalized licensed facts only; no raw payloads."""
from sqlalchemy import String, Text, JSON, ForeignKey, UniqueConstraint, Index, DateTime
from sqlalchemy.orm import Mapped, mapped_column
from ..core import Base
from ..models import Scoped

class Prospect(Scoped, Base):
    __tablename__='company_prospects'
    identity:Mapped[str]=mapped_column(String(350))
    domain:Mapped[str|None]=mapped_column(String(253),index=True)
    name:Mapped[str]=mapped_column(String(200),index=True)
    profile:Mapped[dict]=mapped_column(JSON)
    overrides:Mapped[dict]=mapped_column(JSON,default=dict)
    owner_id:Mapped[str]=mapped_column(ForeignKey('users.id'),index=True)
    saved_by:Mapped[str]=mapped_column(ForeignKey('users.id'))
    status:Mapped[str]=mapped_column(String(30),default='new',index=True)
    tags:Mapped[list]=mapped_column(JSON,default=list)
    notes:Mapped[str]=mapped_column(Text,default='')
    company_id:Mapped[str|None]=mapped_column(ForeignKey('companies.id'),index=True)
    converted_by:Mapped[str|None]=mapped_column(ForeignKey('users.id'))
    converted_at:Mapped[__import__('datetime').datetime|None]=mapped_column(DateTime(timezone=True))
    record_version:Mapped[int]=mapped_column(default=1)
    __table_args__=(UniqueConstraint('institution_id','identity'),Index('uq_prospect_domain','institution_id','domain',unique=True))

class Source(Scoped, Base):
    __tablename__='company_prospect_sources'
    prospect_id:Mapped[str]=mapped_column(ForeignKey('company_prospects.id'),index=True)
    provider:Mapped[str]=mapped_column(String(30))
    external_id:Mapped[str]=mapped_column(String(200))
    source_url:Mapped[str|None]=mapped_column(String(1000))
    fetched_at:Mapped[__import__('datetime').datetime]=mapped_column(DateTime(timezone=True))
    facts:Mapped[dict]=mapped_column(JSON)
    __table_args__=(UniqueConstraint('institution_id','provider','external_id'),)

class SavedSearch(Scoped, Base):
    __tablename__='company_discovery_searches'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'),index=True)
    name:Mapped[str]=mapped_column(String(120))
    query:Mapped[dict]=mapped_column(JSON)
    deleted:Mapped[bool]=mapped_column(default=False)
    record_version:Mapped[int]=mapped_column(default=1)
    __table_args__=(UniqueConstraint('institution_id','user_id','name'),)

class Activity(Scoped, Base):
    __tablename__='company_prospect_activities'
    prospect_id:Mapped[str]=mapped_column(ForeignKey('company_prospects.id'),index=True)
    actor_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    kind:Mapped[str]=mapped_column(String(40))
    detail:Mapped[dict]=mapped_column(JSON,default=dict)

class Usage(Scoped, Base):
    __tablename__='company_discovery_usage'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'),index=True)
    provider:Mapped[str]=mapped_column(String(30))
    operation:Mapped[str]=mapped_column(String(30))
    status:Mapped[str]=mapped_column(String(30),default='reserved')
    units:Mapped[int]=mapped_column(default=1)

class Import(Scoped, Base):
    __tablename__='company_prospect_imports'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    digest:Mapped[str]=mapped_column(String(64))
    rows:Mapped[list]=mapped_column(JSON)
    committed:Mapped[bool]=mapped_column(default=False)
    result:Mapped[dict|None]=mapped_column(JSON)
    __table_args__=(UniqueConstraint('institution_id','user_id','digest'),)
