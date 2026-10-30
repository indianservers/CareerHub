"""Institution scoped local communications, consent and durable delivery ledger."""
from datetime import datetime
from sqlalchemy import String, Text, JSON, ForeignKey, UniqueConstraint, DateTime, Index
from sqlalchemy.orm import Mapped, mapped_column
from ..core import Base
from ..models import Scoped

class MessageTemplate(Scoped, Base):
    __tablename__='communication_templates'
    key:Mapped[str]=mapped_column(String(80))
    name:Mapped[str]=mapped_column(String(160))
    channel:Mapped[str]=mapped_column(String(20))
    subject:Mapped[str]=mapped_column(String(200))
    body:Mapped[str]=mapped_column(Text)
    provider_template:Mapped[str|None]=mapped_column(String(160))
    language:Mapped[str]=mapped_column(String(15),default='en')
    approved:Mapped[bool]=mapped_column(default=False)
    record_version:Mapped[int]=mapped_column(default=1)
    __table_args__=(UniqueConstraint('institution_id','key','channel'),)

class ChannelConfiguration(Scoped, Base):
    __tablename__='communication_channels'
    channel:Mapped[str]=mapped_column(String(20))
    mode:Mapped[str]=mapped_column(String(20),default='local')
    sender:Mapped[str]=mapped_column(String(254),default='')
    enabled:Mapped[bool]=mapped_column(default=True)
    record_version:Mapped[int]=mapped_column(default=1)
    __table_args__=(UniqueConstraint('institution_id','channel'),)

class CommunicationConsent(Scoped, Base):
    __tablename__='communication_consents'
    student_id:Mapped[str]=mapped_column(ForeignKey('students.id'))
    channel:Mapped[str]=mapped_column(String(20))
    allowed:Mapped[bool]=mapped_column(default=False)
    source:Mapped[str]=mapped_column(String(200))
    changed_by:Mapped[str]=mapped_column(ForeignKey('users.id'))
    __table_args__=(UniqueConstraint('institution_id','student_id','channel'),)

class MessageBatch(Scoped, Base):
    __tablename__='communication_batches'
    actor_id:Mapped[str]=mapped_column(ForeignKey('users.id'))
    idempotency_key:Mapped[str]=mapped_column(String(100))
    fingerprint:Mapped[str]=mapped_column(String(64))
    channel:Mapped[str]=mapped_column(String(20))
    status:Mapped[str]=mapped_column(String(30),default='queued')
    audience:Mapped[dict]=mapped_column(JSON)
    __table_args__=(UniqueConstraint('institution_id','actor_id','idempotency_key'),)

class MessageDelivery(Scoped, Base):
    __tablename__='communication_deliveries'
    batch_id:Mapped[str|None]=mapped_column(ForeignKey('communication_batches.id'),index=True)
    event_id:Mapped[str|None]=mapped_column(ForeignKey('placement_notification_events.id'))
    student_id:Mapped[str]=mapped_column(ForeignKey('students.id'),index=True)
    user_id:Mapped[str|None]=mapped_column(ForeignKey('users.id'),index=True)
    channel:Mapped[str]=mapped_column(String(20))
    subject:Mapped[str]=mapped_column(String(200))
    body:Mapped[str]=mapped_column(Text)
    provider_payload:Mapped[dict|None]=mapped_column(JSON)
    category:Mapped[str]=mapped_column(String(80),default='placement')
    priority:Mapped[str]=mapped_column(String(20),default='normal')
    status:Mapped[str]=mapped_column(String(30),default='queued')
    read_at:Mapped[datetime|None]=mapped_column(DateTime(timezone=True))
    attempts:Mapped[int]=mapped_column(default=0)
    next_attempt_at:Mapped[datetime|None]=mapped_column(DateTime(timezone=True))
    provider_id:Mapped[str|None]=mapped_column(String(200),unique=True)
    error_code:Mapped[str|None]=mapped_column(String(80))
    __table_args__=(UniqueConstraint('event_id','student_id','channel'),)

Index('ix_delivery_worker',MessageDelivery.status,MessageDelivery.next_attempt_at)
