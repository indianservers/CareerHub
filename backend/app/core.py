from functools import lru_cache
from pydantic_settings import BaseSettings, SettingsConfigDict
from pydantic import field_validator, model_validator, SecretStr
from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker
from sqlalchemy.orm import DeclarativeBase


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file='.env', extra='ignore')
    database_url: str = 'postgresql+asyncpg://placement:placement@localhost:55434/placement'
    jwt_secret: str
    cors_origins: list[str] = ['http://localhost:5188']
    cookie_secure: bool = False
    storage_path: str = '.runtime/documents'
    reset_outbox: str = '.runtime/reset-outbox'
    environment: str = 'development'
    api_host: str = '127.0.0.1'
    api_port: int = 8018
    log_level: str = 'info'
    malware_scanner: str | None = None
    whatsapp_app_secret: SecretStr | None = None
    whatsapp_verify_token: SecretStr | None = None
    smtp_sender: str = ''

    @field_validator('jwt_secret')
    @classmethod
    def strong_secret(cls, value):
        if len(value) < 32:
            raise ValueError('JWT_SECRET must contain at least 32 characters')
        return value

    @model_validator(mode='after')
    def production_security(self):
        if self.environment == 'production' and (not self.cookie_secure or any(not origin.startswith('https://') for origin in self.cors_origins)):
            raise ValueError('Production requires secure cookies and HTTPS CORS origins')
        return self


@lru_cache
def settings():
    return Settings()


class Base(DeclarativeBase):
    pass


engine = create_async_engine(settings().database_url, pool_pre_ping=True)
Session = async_sessionmaker(engine, expire_on_commit=False)


async def db():
    async with Session() as session:
        yield session
