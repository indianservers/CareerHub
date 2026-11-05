from datetime import datetime
from sqlalchemy import Boolean, CheckConstraint, DateTime, ForeignKey, Integer, String, Text, UniqueConstraint, Uuid
from sqlalchemy.orm import Mapped, mapped_column
from ..core import Base
from ..models import Scoped


class Connection(Scoped, Base):
    __tablename__ = 'storage_connections'
    provider: Mapped[str] = mapped_column(String(20))
    account_id: Mapped[str] = mapped_column(String(200))
    label: Mapped[str] = mapped_column(String(200))
    root_id: Mapped[str] = mapped_column(String(300))
    root_name: Mapped[str] = mapped_column(String(200))
    client_id: Mapped[str] = mapped_column(String(300))
    encrypted_tokens: Mapped[str] = mapped_column(Text)
    state: Mapped[str] = mapped_column(String(32), default='connected')
    connected_by: Mapped[str] = mapped_column(ForeignKey('users.id'))
    last_error: Mapped[str | None] = mapped_column(String(100))
    legacy: Mapped[bool] = mapped_column(Boolean, default=False)
    __table_args__ = (UniqueConstraint('institution_id', 'provider', 'account_id'),
        CheckConstraint("provider IN ('google_drive','onedrive','box','dropbox')"))


class Policy(Scoped, Base):
    __tablename__ = 'storage_policies'
    module: Mapped[str] = mapped_column(String(60))
    provider: Mapped[str] = mapped_column(String(20), default='google_drive')
    connection_id: Mapped[str | None] = mapped_column(ForeignKey('storage_connections.id'))
    folder_id: Mapped[str | None] = mapped_column(String(300))
    folder_name: Mapped[str | None] = mapped_column(String(200))
    updated_by: Mapped[str] = mapped_column(ForeignKey('users.id'))
    __table_args__ = (UniqueConstraint('institution_id', 'module'),)


class OAuthAttempt(Scoped, Base):
    __tablename__ = 'storage_oauth_attempts'
    provider: Mapped[str] = mapped_column(String(20))
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    connection_id: Mapped[str | None] = mapped_column(ForeignKey('storage_connections.id'))
    state_digest: Mapped[str] = mapped_column(String(64), unique=True)
    encrypted_payload: Mapped[str] = mapped_column(Text)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    received: Mapped[bool] = mapped_column(Boolean, default=False)
    completed: Mapped[bool] = mapped_column(Boolean, default=False)


class StoredFile(Scoped, Base):
    __tablename__ = 'stored_files'
    operation_key: Mapped[str | None] = mapped_column(String(64), unique=True, index=True)
    document_category: Mapped[str | None] = mapped_column(String(60))
    student_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False), index=True)
    company_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False))
    offer_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False))
    placement_drive_id: Mapped[str | None] = mapped_column(Uuid(as_uuid=False))
    provider: Mapped[str] = mapped_column(String(20))
    connection_id: Mapped[str | None] = mapped_column(ForeignKey('storage_connections.id'))
    cloud_file_id: Mapped[str | None] = mapped_column(String(400))
    cloud_folder_id: Mapped[str | None] = mapped_column(String(300))
    cloud_path: Mapped[str | None] = mapped_column(String(600))
    original_filename: Mapped[str] = mapped_column(String(255))
    mime_type: Mapped[str] = mapped_column(String(150))
    size_bytes: Mapped[int] = mapped_column(Integer)
    checksum: Mapped[str] = mapped_column(String(64))
    module: Mapped[str] = mapped_column(String(60))
    record_type: Mapped[str] = mapped_column(String(80), default='')
    record_id: Mapped[str | None] = mapped_column(String(100))
    uploaded_by: Mapped[str | None] = mapped_column(ForeignKey('users.id'))
    status: Mapped[str] = mapped_column(String(30), default='uploading', index=True)
    deletion_state: Mapped[str] = mapped_column(String(30), default='active')
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    error_code: Mapped[str | None] = mapped_column(String(100))
    attempts: Mapped[int] = mapped_column(Integer, default=0)
    provider_revision: Mapped[str | None] = mapped_column(String(200))
    legacy_key: Mapped[str | None] = mapped_column(String(200))
    legacy_subdirectory: Mapped[str] = mapped_column(String(100), default='')
    migrated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    __table_args__ = (UniqueConstraint('institution_id', 'legacy_key', 'legacy_subdirectory'),
        CheckConstraint('size_bytes >= 0'),)
