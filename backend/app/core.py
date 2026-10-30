from functools import lru_cache
from pydantic_settings import BaseSettings, SettingsConfigDict
from pydantic import field_validator, model_validator, SecretStr
from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker
from sqlalchemy.orm import DeclarativeBase
from typing import Literal
from urllib.parse import urlsplit
from fastapi import Request
import ssl


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file='.env', extra='ignore')
    database_url: str
    jwt_secret: str
    cors_origins: list[str] = ['http://localhost:5188']
    cookie_secure: bool = False
    storage_path: str = '.runtime/documents'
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


    @field_validator('mfa_encryption_key')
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


_tls={'ssl':ssl.create_default_context()} if settings().environment=='production' else {}
engine = create_async_engine(settings().database_url, pool_pre_ping=True,hide_parameters=True,connect_args=_tls)
Session = async_sessionmaker(engine, expire_on_commit=False)
worker_engine=create_async_engine(settings().worker_database_url,pool_pre_ping=True,hide_parameters=True,connect_args=_tls) if settings().worker_database_url else engine
WorkerSession=async_sessionmaker(worker_engine,expire_on_commit=False)


async def db(request: Request):
    from .database_security import request_session
    async with request_session(request) as session:
        session.info['request_readonly']=request.method in {'GET','HEAD','OPTIONS'}
        yield session
