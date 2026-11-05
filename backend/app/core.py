from functools import lru_cache
from pydantic_settings import BaseSettings, SettingsConfigDict
from pydantic import field_validator, model_validator, SecretStr, Field
from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker
from sqlalchemy.orm import DeclarativeBase
from typing import Literal
from urllib.parse import urlsplit
from fastapi import Request
import ssl


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=('.env', '.runtime/storage-oauth.env'), extra='ignore')
    database_url: str
    jwt_secret: str
    cors_origins: list[str] = ['http://localhost:5188']
    cookie_secure: bool = False
    storage_path: str = '.runtime/documents'
    google_drive_client_id: str = ''
    google_drive_client_secret: SecretStr | None = None
    google_drive_redirect_uri: str = ''
    google_drive_encryption_key: SecretStr | None = None
    google_drive_credentials_path: str = '.runtime/drive-private'
    storage_encryption_key: SecretStr | None = None
    storage_max_file_bytes: int = Field(default=30_000_000, ge=1_000_000, le=100_000_000)
    onedrive_client_id: str = ''
    onedrive_client_secret: SecretStr | None = None
    onedrive_redirect_uri: str = ''
    onedrive_tenant: str = 'common'
    box_client_id: str = ''
    box_client_secret: SecretStr | None = None
    box_redirect_uri: str = ''
    dropbox_client_id: str = ''
    dropbox_client_secret: SecretStr | None = None
    dropbox_redirect_uri: str = ''
    calendar_google_client_id: str = ''
    calendar_google_client_secret: SecretStr | None = None
    calendar_google_redirect_uri: str = ''
    calendar_outlook_client_id: str = ''
    calendar_outlook_client_secret: SecretStr | None = None
    calendar_outlook_redirect_uri: str = ''
    calendar_encryption_key: SecretStr | None = None
    calendar_credentials_path: str = '.runtime/calendar-private'
    reset_outbox: str = '.runtime/reset-outbox'
    environment: Literal['development', 'test', 'production'] = 'development'
    jwt_issuer: str = 'campushub'
    jwt_audience: str = 'placement-api'
    privileged_idle_minutes: int = 30
    privileged_session_hours: int = 24
    student_idle_minutes: int = 1440
    max_request_bytes: int = 12_000_000
    request_timeout_seconds: int = 120
    database_statement_timeout_ms: int = 60000
    database_pool_size: int = Field(default=5, ge=1, le=20)
    database_max_overflow: int = Field(default=10, ge=0, le=20)
    database_pool_timeout: int = Field(default=30, ge=1, le=120)
    allowed_hosts: list[str] = ['localhost', '127.0.0.1', '[::1]', 'testserver']
    auth_database_url: str | None = None
    student_database_url: str | None = None
    student_write_database_url: str | None = None
    migration_database_url: str | None = None
    worker_database_url: str | None = None
    api_host: str = '127.0.0.1'
    api_port: int = 8018
    log_level: str = 'info'
    malware_scanner: str | None = None
    whatsapp_app_secret: SecretStr | None = None
    whatsapp_verify_token: SecretStr | None = None
    smtp_sender: str = ''
    external_delivery_enabled: bool = False
    smtp_host: str = ''
    smtp_port: int = 465
    smtp_username: str = ''
    smtp_password: SecretStr | None = None
    smtp_tls: Literal['ssl','starttls'] = 'ssl'
    whatsapp_access_token: SecretStr | None = None
    whatsapp_phone_number_id: str = ''
    whatsapp_api_version: str = 'v23.0'
    mfa_encryption_key: SecretStr | None = None
    require_staff_mfa: bool = False
    recovery_email_enabled: bool = False
    onboarding_enabled: bool = True
    student_onboarding_enabled: bool = False
    onboarding_outbox: str = '.runtime/onboarding-outbox'
    outreach_demo: bool = False
    outreach_test_webhook_secret: SecretStr | None = None
    placement_matching_demo: bool = False
    matching_ai_url: str = ''
    ruhi_api_url: str = ''
    ruhi_api_key: SecretStr | None = None
    ruhi_model: str = ''
    ruhi_daily_user: int = Field(default=30, ge=1, le=1000)
    ruhi_daily_tenant: int = Field(default=300, ge=1, le=10000)
    matching_ai_key: SecretStr | None = None
    matching_ai_daily_user: int = Field(default=20,ge=1,le=1000)
    matching_ai_daily_tenant: int = Field(default=100,ge=1,le=10000)
    matching_max_students: int = Field(default=50000,ge=100,le=100000)
    contact_discovery_demo: bool = False
    apollo_api_key: SecretStr | None = None
    apollo_display_allowed: bool = False
    apollo_retention_allowed: bool = False
    hunter_api_key: SecretStr | None = None
    contact_user_daily_credits: int = Field(default=20,ge=1,le=10000)
    contact_tenant_daily_credits: int = Field(default=100,ge=1,le=100000)
    apollo_enrich_estimate: int = Field(default=1,ge=1,le=100)
    hunter_verify_estimate: int = Field(default=1,ge=1,le=100)
    company_discovery_demo: bool = False
    crunchbase_api_key: SecretStr | None = None
    crunchbase_display_allowed: bool = False
    crunchbase_retention_allowed: bool = False
    discovery_requests_per_minute: int = Field(default=10,ge=1,le=100)
    discovery_requests_per_day: int = Field(default=100,ge=1,le=10000)
    discovery_max_pages: int = Field(default=10,ge=1,le=20)
    discovery_ai_url: str = ''
    discovery_ai_key: SecretStr | None = None


    @field_validator('google_drive_redirect_uri')
    @classmethod
    def valid_drive_redirect(cls, value):
        if value:
            parsed = urlsplit(value)
            local = parsed.scheme == 'http' and parsed.hostname in {'localhost', '127.0.0.1', '::1'}
            if (parsed.scheme != 'https' and not local) or not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment:
                raise ValueError('Google Drive callback requires HTTPS (or HTTP loopback for development)')
        return value


    @field_validator('mfa_encryption_key', 'google_drive_encryption_key')
    @classmethod
    def valid_mfa_key(cls,value):
        if value:
            from cryptography.fernet import Fernet
            Fernet(value.get_secret_value().encode())
        return value

    @field_validator('jwt_secret')
    @classmethod
    def strong_secret(cls, value):
        if len(value) < 32:
            raise ValueError('JWT_SECRET must contain at least 32 characters')
        return value

    @model_validator(mode='after')
    def production_security(self):
        for origin in self.cors_origins:
            parsed=urlsplit(origin)
            if parsed.scheme not in {'http','https'} or not parsed.hostname or parsed.username or parsed.password or parsed.path not in {'','/'} or parsed.query or parsed.fragment or '*' in origin:
                raise ValueError('CORS origins must be explicit HTTP(S) origins')
        if not 1000 <= self.database_statement_timeout_ms <= 300000:raise ValueError('Invalid database statement timeout')
        if self.max_request_bytes < 1024 or not 1 <= self.request_timeout_seconds <= 300:
            raise ValueError('Invalid request limits')
        if self.environment == 'production' and (not self.cookie_secure or any(not origin.startswith('https://') for origin in self.cors_origins)):
            raise ValueError('Production requires secure cookies and HTTPS CORS origins')
        role_urls=[self.auth_database_url,self.student_database_url,self.student_write_database_url,self.migration_database_url,self.worker_database_url]
        if any(role_urls) and not all(role_urls):raise ValueError('Configure all separate database service connections together')
        if self.environment=='production' and not all(role_urls):raise ValueError('Production requires separate runtime, authentication, student read/write, worker and migration connections')
        if self.environment=='production':
            from sqlalchemy.engine import make_url
            if len({make_url(url).username for url in [self.database_url,*role_urls]})!=6:raise ValueError('Database service accounts must be distinct')
        if self.environment=='production' and (not self.mfa_encryption_key or not self.require_staff_mfa):
            raise ValueError('Production requires MFA_ENCRYPTION_KEY and REQUIRE_STAFF_MFA=true')
        return self


@lru_cache
def settings():
    return Settings()


class Base(DeclarativeBase):
    pass


def database_engine_options(url):
    config = settings()
    options = {'pool_pre_ping': True, 'hide_parameters': True,
               'connect_args': {'ssl': ssl.create_default_context()} if config.environment == 'production' else {}}
    if url.startswith('postgresql'):
        options.update(pool_size=config.database_pool_size,
                       max_overflow=config.database_max_overflow,
                       pool_timeout=config.database_pool_timeout)
    return options


engine = create_async_engine(settings().database_url, **database_engine_options(settings().database_url))
from .storage.sessions import BusinessSession
Session = async_sessionmaker(engine, class_=BusinessSession, expire_on_commit=False)
worker_engine=create_async_engine(settings().worker_database_url,**database_engine_options(settings().worker_database_url)) if settings().worker_database_url else engine
WorkerSession=async_sessionmaker(worker_engine,class_=BusinessSession,expire_on_commit=False)


async def db(request: Request):
    from .database_security import request_session
    async with request_session(request) as session:
        session.info['request_readonly']=request.method in {'GET','HEAD','OPTIONS'}
        yield session
