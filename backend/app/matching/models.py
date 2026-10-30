from datetime import datetime
from sqlalchemy import String, Text, JSON, ForeignKey, UniqueConstraint, DateTime
from sqlalchemy.orm import Mapped,mapped_column
from ..core import Base
from ..models import Scoped
from ..operations.models import Shortlist,ShortlistMember
from ..student360.models import fk,add_columns

class Requirement(Scoped,Base):
    __tablename__='hiring_requirements'
    company_id:Mapped[str|None]=mapped_column(ForeignKey('companies.id'))
    company_prospect_id:Mapped[str|None]=mapped_column(ForeignKey('company_prospects.id'))
    job_opening_id:Mapped[str|None]=mapped_column(ForeignKey('company_job_openings.id'))
    rule_set_id:Mapped[str]=mapped_column(ForeignKey('eligibility_rule_sets.id'))
    title:Mapped[str]=mapped_column(String(200))
    owner_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    status:Mapped[str]=mapped_column(String(20),default='draft')
    record_version:Mapped[int]=mapped_column(default=1)
    demo:Mapped[bool]=mapped_column(default=False)

class Version(Scoped,Base):
    __tablename__='hiring_requirement_versions'
    requirement_id:Mapped[str]=mapped_column(ForeignKey('hiring_requirements.id'),index=True)
    number:Mapped[int]
    rule_id:Mapped[str]=mapped_column(ForeignKey('drive_eligibility_rules.id'))
    data:Mapped[dict]=mapped_column(JSON)
    corrections:Mapped[dict]=mapped_column(JSON,default=dict)
    source_id:Mapped[str|None]=mapped_column(ForeignKey('hiring_requirement_sources.id'))
    created_by:Mapped[str]=mapped_column(ForeignKey('users.id'))
    approved_by:Mapped[str|None]=mapped_column(ForeignKey('users.id'))
    approved_at:Mapped[datetime|None]=mapped_column(DateTime(timezone=True))
    __table_args__=(UniqueConstraint('requirement_id','number'),)

class Source(Scoped,Base):
    __tablename__='hiring_requirement_sources'
    actor_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    name:Mapped[str]=mapped_column(String(200))
    text:Mapped[str]=mapped_column(Text)
    locations:Mapped[list]=mapped_column(JSON)
    digest:Mapped[str]=mapped_column(String(64))
    proposal:Mapped[dict|None]=mapped_column(JSON)
    extraction_version:Mapped[str|None]=mapped_column(String(60))
    demo:Mapped[bool]=mapped_column(default=False)

class Configuration(Scoped,Base):
    __tablename__='placement_matching_configurations'
    version:Mapped[int]
    data:Mapped[dict]=mapped_column(JSON)
    approved_by:Mapped[str]=mapped_column(ForeignKey('users.id'))
    __table_args__=(UniqueConstraint('institution_id','version'),)

class Run(Scoped,Base):
    __tablename__='placement_match_runs'
    requirement_version_id:Mapped[str]=mapped_column(ForeignKey('hiring_requirement_versions.id'))
    actor_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    job_id:Mapped[str|None]=mapped_column(ForeignKey('export_jobs.id',use_alter=True,name='fk_matching_run_job'))
    fingerprint:Mapped[str]=mapped_column(String(64))
    input_revision:Mapped[str]=mapped_column(String(64))
    cohort:Mapped[dict]=mapped_column(JSON)
    configuration:Mapped[dict]=mapped_column(JSON)
    status:Mapped[str]=mapped_column(String(20),default='queued')
    counts:Mapped[dict]=mapped_column(JSON,default=dict)
    error:Mapped[str|None]=mapped_column(String(300))
    __table_args__=(UniqueConstraint('institution_id','fingerprint'),)

class Result(Scoped,Base):
    __tablename__='placement_student_matches'
    run_id:Mapped[str]=mapped_column(ForeignKey('placement_match_runs.id'),index=True)
    student_id:Mapped[str]=mapped_column(ForeignKey('students.id'),index=True)
    evaluation_id:Mapped[str]=mapped_column(ForeignKey('student_eligibility_evaluations.id'))
    outcome:Mapped[str]=mapped_column(String(20),index=True)
    snapshot:Mapped[dict]=mapped_column(JSON)
    input_hash:Mapped[str]=mapped_column(String(64))
    explanation:Mapped[list]=mapped_column(JSON)
    alignment:Mapped[dict]=mapped_column(JSON)
    __table_args__=(UniqueConstraint('run_id','student_id'),)

class Activity(Scoped,Base):
    __tablename__='placement_matching_activities'
    actor_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    requirement_id:Mapped[str|None]=mapped_column(ForeignKey('hiring_requirements.id'))
    kind:Mapped[str]=mapped_column(String(60))
    detail:Mapped[dict]=mapped_column(JSON,default=dict)

class AIUsage(Scoped,Base):
    __tablename__='placement_ai_usage'
    actor_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    task:Mapped[str]=mapped_column(String(60))
    status:Mapped[str]=mapped_column(String(30),default='attempted')
    template:Mapped[str]=mapped_column(String(40))

class Brief(Scoped,Base):
    __tablename__='company_research_briefs'
    identity:Mapped[str]=mapped_column(String(100))
    fingerprint:Mapped[str]=mapped_column(String(64))
    facts:Mapped[dict]=mapped_column(JSON)
    suggestions:Mapped[dict]=mapped_column(JSON)
    actor_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    __table_args__=(UniqueConstraint('institution_id','identity','fingerprint'),)

Shortlist.__table__.c.job_role_id.nullable=True
setattr(Shortlist,'requirement_version_id',fk('hiring_requirement_versions.id'))
setattr(Shortlist,'match_run_id',fk('placement_match_runs.id'))
add_columns(ShortlistMember,{'review_data':JSON})
