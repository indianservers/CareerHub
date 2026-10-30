"""Shared key budgets and a conservative one-request provider lane across replicas."""
import hashlib
from contextlib import asynccontextmanager
from types import SimpleNamespace
from fastapi import HTTPException
from sqlalchemy import text
from sqlalchemy.ext.asyncio import async_sessionmaker
from ..core import settings
from ..auth_limits import enforce

class ProviderBudget:
    def __init__(self,session,actor,provider,operation):
        self.session=session;self.actor=actor;self.provider=provider;self.operation=operation
    async def __call__(self):
        from .router import budget
        return await budget(self.session,self.actor,self.provider,self.operation)
    @asynccontextmanager
    async def guard(self):
        from ..database_security import factory
        config=settings()
        sessions=factory(config.auth_database_url) if config.auth_database_url else async_sessionmaker(self.session.bind,expire_on_commit=False)
        fingerprint=hashlib.sha256((config.crunchbase_api_key.get_secret_value() if config.crunchbase_api_key else 'unconfigured').encode()).hexdigest()
        lane=int(fingerprint[:15],16)
        async with sessions() as session:
            try:
                if session.bind.dialect.name=='postgresql':
                    acquired=await session.scalar(text('SELECT pg_try_advisory_xact_lock(:lane)'),{'lane':lane})
                    if not acquired:raise HTTPException(429,'Another provider request is in progress; retry shortly',headers={'Retry-After':'1'})
                await enforce(session,SimpleNamespace(client=SimpleNamespace(host='shared-key')),'discovery:'+fingerprint,180,commit=False)
                yield
            finally:
                # Attempted failed requests consume quota too; no business data is written here.
                await session.commit()
