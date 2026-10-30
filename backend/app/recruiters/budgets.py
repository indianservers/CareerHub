"""Cross-process shared credential lane, including search and verification."""
import hashlib
from contextlib import asynccontextmanager
from types import SimpleNamespace
from sqlalchemy import text
from sqlalchemy.ext.asyncio import async_sessionmaker
from fastapi import HTTPException
from ..core import settings
from ..auth_limits import enforce

@asynccontextmanager
async def provider_lane(session,provider):
    from ..database_security import factory
    config=settings();secret=config.hunter_api_key if provider=='hunter' else config.apollo_api_key
    fingerprint=hashlib.sha256((provider+':'+(secret.get_secret_value() if secret else 'unconfigured')).encode()).hexdigest()
    sessions=factory(config.auth_database_url) if config.auth_database_url else async_sessionmaker(session.bind,expire_on_commit=False)
    async with sessions() as budget:
        try:
            if budget.bind.dialect.name=='postgresql':
                acquired=await budget.scalar(text('SELECT pg_try_advisory_xact_lock(:key)'),{'key':int(fingerprint[:15],16)})
                if not acquired:raise HTTPException(429,'Another request for this provider account is in progress',headers={'Retry-After':'2'})
            await enforce(budget,SimpleNamespace(client=SimpleNamespace(host='shared-key')),'recruiters:'+fingerprint,60,commit=False)
            yield
        finally:await budget.commit()
