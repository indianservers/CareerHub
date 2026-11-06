"""Optional, fail-closed PostgreSQL connection separation for deployed portals.

The authentication connection mints short-lived opaque contexts after checking
the signed token against live account, permission and session records. Portal
connections cannot mint contexts or select the context table themselves.
"""
import hashlib,secrets
from contextlib import asynccontextmanager
from datetime import timedelta,timezone
from functools import lru_cache
from fastapi import HTTPException
from sqlalchemy import event,select,text
from sqlalchemy.ext.asyncio import create_async_engine,async_sessionmaker
from sqlalchemy.orm import Session as SyncSession
from .core import settings,database_engine_options
engines=[]

async def verify_deployment_roles():
    """Fail startup when production credentials can bypass the portal boundary."""
    from .database_roles import ROLES
    config=settings()
    urls={'runtime':config.database_url,'auth':config.auth_database_url,
          'student_read':config.student_database_url,'student_write':config.student_write_database_url,
          'worker':config.worker_database_url,'migration':config.migration_database_url}
    for kind,url in urls.items():
        async with factory(url,kind=='student_read')() as session:
            role=(await session.execute(text('SELECT current_user AS name,rolsuper,rolcreaterole,rolcreatedb,rolbypassrls FROM pg_roles WHERE rolname=current_user'))).mappings().one()
            if role['name']!=ROLES[kind] or any(role[key] for key in ['rolsuper','rolcreaterole','rolcreatedb','rolbypassrls']):
                raise RuntimeError('Unsafe database service account: '+kind)
            memberships=await session.scalar(text('SELECT count(*) FROM pg_auth_members WHERE member=(SELECT oid FROM pg_roles WHERE rolname=current_user)'))
            if memberships:raise RuntimeError('Database service account has inherited privileges: '+kind)
            if kind!='migration':
                owned=await session.scalar(text("SELECT count(*) FROM pg_class WHERE relnamespace='public'::regnamespace AND relowner=(SELECT oid FROM pg_roles WHERE rolname=current_user)"))
                if owned:raise RuntimeError('Runtime service account owns database objects: '+kind)
            protected=(await session.execute(text("SELECT relrowsecurity,relforcerowsecurity FROM pg_class WHERE oid='public.students'::regclass"))).one()
            if not all(protected):raise RuntimeError('Student row security is not enforced')
            if kind=='student_read':
                writable=await session.scalar(text("SELECT count(*) FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relkind IN ('r','p','v') AND (has_table_privilege(current_user,c.oid,'INSERT,UPDATE,DELETE,TRUNCATE') OR has_any_column_privilege(current_user,c.oid,'INSERT,UPDATE'))"))
                create=await session.scalar(text("SELECT has_schema_privilege(current_user,'public','CREATE') OR has_database_privilege(current_user,current_database(),'TEMP')"))
                readonly=await session.scalar(text('SHOW default_transaction_read_only'))
                if writable or create or readonly!='on':raise RuntimeError('Student database credentials are not read only')

@lru_cache
def factory(url,readonly=False):
    engine=create_async_engine(url,**database_engine_options(url))
    engines.append(engine)
    from .storage.sessions import BusinessSession
    return async_sessionmaker(engine,class_=BusinessSession,expire_on_commit=False,autoflush=not readonly)

@event.listens_for(SyncSession,'after_begin')
def install_context(session,transaction,connection):
    if session.info.get('portal_readonly'):
        connection.execute(text('SET TRANSACTION READ ONLY'))
    if connection.dialect.name=='postgresql':
        connection.execute(text("SELECT set_config('statement_timeout',:timeout,true),set_config('idle_in_transaction_session_timeout','60000',true)"),{'timeout':str(settings().database_statement_timeout_ms)})
    token=session.info.get('portal_context')
    if token:
        connection.execute(text("SELECT set_config('app.context_token',:token,true)"),{'token':token})

@asynccontextmanager
async def request_session(request):
    from .core import Session
    from .models import User,Refresh,Student,now
    from .security import decode_access,permissions,live_session
    config=settings()
    if not config.student_database_url:
        async with Session() as session:yield session
        return
    auth=factory(config.auth_database_url)
    if request.url.path.startswith('/api/auth/'):
        async with auth() as session:yield session
        return
    header=request.headers.get('authorization','')
    scheme, _, token = header.partition(' ')
    if scheme.lower() != 'bearer' or not token:
        async with factory(config.student_database_url,True)() as session:yield session
        return
    try:claims=decode_access(token)
    except Exception:raise HTTPException(401,'Session expired. Please sign in again')
    async with auth() as auth_session:
        user=await auth_session.get(User,claims['sub'])
        refresh=await auth_session.get(Refresh,claims['sid'])
        if not await live_session(auth_session,user,refresh):
            raise HTTPException(401,'Session expired. Please sign in again')
        allowed=await permissions(auth_session,user)
        staff=bool(allowed.intersection({'students.read','companies.read','admin.write','users.write','platform.manage'}))
        student_id=await auth_session.scalar(select(Student.id).where(Student.user_id==user.id,Student.institution_id==user.institution_id))
        nonce=secrets.token_urlsafe(48);digest=hashlib.sha256(nonce.encode()).hexdigest()
        await auth_session.execute(text('INSERT INTO portal_security.request_contexts (digest,institution_id,user_id,student_id,actor_kind,expires) VALUES (:digest,:institution,:user,:student,:kind,:expires)'),
            {'digest':digest,'institution':user.institution_id,'user':user.id,'student':student_id,'kind':'staff'if staff else 'student','expires':now()+timedelta(minutes=3)})
        await auth_session.commit()
    readonly=not staff and request.method in {'GET','HEAD','OPTIONS'}
    url=config.database_url if staff else config.student_database_url if readonly else config.student_write_database_url
    try:
        async with factory(url,readonly)() as session:
            session.info.update(portal_context=nonce,portal_readonly=readonly,authenticated_actor=user)
            session.info[('permissions',user.id)]=set(allowed)
            yield session
    finally:
        async with auth() as cleanup:
            await cleanup.execute(text('DELETE FROM portal_security.request_contexts WHERE digest=:digest OR expires<:now'),{'digest':digest,'now':now()})
            await cleanup.commit()

async def commit_access_audit(session):
    """Write access telemetry through the narrow auth service for read portals."""
    if not session.info.get('portal_readonly'):
        await session.commit();return
    from .models import Audit
    from .student360.models import DocumentAccessLog
    records=list(session.new)
    if session.dirty or session.deleted or any(not isinstance(row,(Audit,DocumentAccessLog)) for row in records):
        raise RuntimeError('Read portal attempted a business-record write')
    async with factory(settings().auth_database_url)() as audit:
        for row in records:
            session.expunge(row);audit.add(row)
        await audit.commit()

async def dispose_factories():
    # Used by disposable database verification and controlled application shutdown.
    for engine in engines:await engine.dispose()
    engines.clear();factory.cache_clear()
