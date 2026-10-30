"""Database-backed authentication budgets shared by all API replicas."""
import hashlib
from datetime import timedelta
from fastapi import HTTPException
from sqlalchemy import String,DateTime,select,delete
from sqlalchemy.orm import Mapped,mapped_column
from .core import Base
from .models import now
class AuthBudget(Base):
    __tablename__='auth_request_budgets'
    key:Mapped[str]=mapped_column(String(64),primary_key=True)
    window:Mapped[object]=mapped_column(DateTime(timezone=True),index=True)
    hits:Mapped[int]=mapped_column(default=1)

async def enforce(session,request,bucket,limit=30,commit=True):
    address=request.client.host if request.client else 'unknown'
    key=hashlib.sha256((bucket+':'+address).encode()).hexdigest()
    timestamp=now();window=timestamp.replace(second=0,microsecond=0)
    from sqlalchemy import case
    if session.bind.dialect.name=='postgresql':from sqlalchemy.dialects.postgresql import insert
    else:from sqlalchemy.dialects.sqlite import insert
    statement=insert(AuthBudget).values(key=key,window=window,hits=1)
    statement=statement.on_conflict_do_update(index_elements=['key'],set_={'window':window,'hits':case((AuthBudget.window==window,AuthBudget.hits+1),else_=1)}).returning(AuthBudget.hits)
    hits=await session.scalar(statement)
    await session.execute(delete(AuthBudget).where(AuthBudget.window<timestamp-timedelta(hours=1)))
    if commit:await session.commit()
    if hits>limit:raise HTTPException(429,'Too many attempts. Try again in one minute.')
