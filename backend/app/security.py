import hashlib
import secrets
import uuid
import json
import logging
from datetime import timedelta, timezone
import jwt
from argon2 import PasswordHasher
from fastapi import Depends, HTTPException, Request, Response
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from sqlalchemy import select, update,func
from sqlalchemy.ext.asyncio import AsyncSession
from .core import db, settings
from .models import User, UserRole, RolePermission, Permission, Refresh, now

hasher = PasswordHasher()
bearer = HTTPBearer(auto_error=False)
ALL = {'outreach.send','outreach.approve','outreach.share','matching.run', 'matching.approve', 'matching.export', 'contacts.enrich', 'contacts.verify', 'students.read', 'students.write', 'students.archive', 'academics.write', 'companies.read',
       'companies.write', 'documents.read', 'documents.write', 'admin.write', 'users.write', 'audit.read', 'reports.read'}
ROLES = {'officer': ALL, 'assistant': ALL - {'outreach.send','outreach.approve','outreach.share','matching.approve', 'matching.export', 'contacts.enrich', 'contacts.verify', 'students.archive', 'admin.write', 'users.write', 'audit.read', 'documents.read', 'academics.write'},
         'student': {'self.read', 'self.write'}, 'platform_admin': {'platform.manage'}}


def password_policy(value):
    if len(value) < 12 or not any(c.isupper() for c in value) or not any(c.isdigit() for c in value):
        raise HTTPException(422, 'Password needs 12 characters, an uppercase letter and a digit')
    return value


async def permissions(session, user):
    from .models import Institution
    if await session.scalar(select(Institution.status).where(Institution.id == user.institution_id)) != 'active':
        return set()
    key=('permissions',user.id)
    if key not in session.info:
        session.info[key]=set((await session.scalars(select(Permission.name).join(RolePermission, RolePermission.permission_id == Permission.id)
            .join(UserRole, UserRole.role_id == RolePermission.role_id).where(UserRole.user_id == user.id))).all())
    return session.info[key]


def decode_access(token):
    payload = jwt.decode(token, settings().jwt_secret, algorithms=['HS256'], audience=settings().jwt_audience,
        issuer=settings().jwt_issuer, options={'require':['exp','iat','nbf','sub','sid','iss','aud','jti']})
    # Validate identifiers before passing signed claims to UUID database columns.
    for key in ('sub', 'sid'):
        value = payload[key]
        if not isinstance(value, str):
            raise jwt.InvalidTokenError('Invalid session identifier')
        try:
            payload[key] = str(uuid.UUID(value))
        except ValueError:
            raise jwt.InvalidTokenError('Invalid session identifier') from None
    return payload


async def live_session(session,user,record):
    if not user or not user.active or not record or record.revoked or record.user_id!=user.id:return False
    from .models import Institution
    institution = await session.get(Institution, user.institution_id, populate_existing=True)
    if not institution or institution.status != 'active':return False
    allowed=await permissions(session,user)
    staff=bool(allowed.intersection({'students.read','companies.read','admin.write','users.write','platform.manage'}))
    if staff and settings().require_staff_mfa and not record.mfa_verified:return False
    idle=settings().privileged_idle_minutes if staff else settings().student_idle_minutes
    if record.expires.replace(tzinfo=timezone.utc)<=now() or record.updated_at.replace(tzinfo=timezone.utc)<now()-timedelta(minutes=idle):return False
    first=await session.scalar(select(func.min(Refresh.created_at)).where(Refresh.family==record.family,Refresh.user_id==user.id))
    hours=settings().privileged_session_hours if staff else 168
    return bool(first and first.replace(tzinfo=timezone.utc)+timedelta(hours=hours)>now())


async def current(request: Request, credentials: HTTPAuthorizationCredentials | None = Depends(bearer), session: AsyncSession = Depends(db)):
    if session.info.get('authenticated_actor') is not None:
        user=session.info['authenticated_actor'];request.state.actor_id=user.id
        session.info['tenant_id']=user.institution_id
        from .setup_checklist import enforce
        await enforce(request,session,user,await permissions(session,user))
        return user
    try:
        if not credentials:
            raise ValueError()
        payload = decode_access(credentials.credentials)
        user = await session.get(User, payload['sub'])
        token_session = await session.get(Refresh, payload['sid'])
        if not await live_session(session,user,token_session):
            raise ValueError()
        request.state.actor_id=user.id
        if not request.url.path.startswith('/api/auth/'):
            session.info['tenant_id'] = user.institution_id
        from .setup_checklist import enforce
        await enforce(request,session,user,await permissions(session,user))
        return user
    except (jwt.PyJWTError, ValueError, KeyError):
        raise HTTPException(401, 'Session expired. Please sign in again')


def require(permission):
    async def dependency(request:Request,user=Depends(current), session=Depends(db)):
        if permission not in await permissions(session, user):
            logging.getLogger('placement.security').warning(json.dumps({'event':'authz.denied','actor_id':user.id,
                'institution_id':user.institution_id,'permission':permission,'request_id':getattr(request.state,'correlation_id',None)}))
            raise HTTPException(403, 'You do not have permission for this action')
        return user
    return dependency


def guard_origin(request: Request):
    origin = request.headers.get('origin')
    if origin and origin not in settings().cors_origins:
        raise HTTPException(403, 'Origin is not allowed')
    if not origin and request.headers.get('sec-fetch-site')=='cross-site':
        raise HTTPException(403, 'Cross-site authentication request is not allowed')


async def issue(session, user, response: Response, family=None, remember=True, mfa_verified=False):
    from .models import Institution
    institution = await session.get(Institution, user.institution_id, populate_existing=True)
    if not institution or institution.status != 'active':
        raise HTTPException(403, 'Your college is not active. Contact the platform administrator.')
    raw = secrets.token_urlsafe(48)
    allowed=await permissions(session,user)
    hours=settings().privileged_session_hours if allowed.intersection({'students.read','companies.read','admin.write','users.write','platform.manage'}) else 168
    first=await session.scalar(select(func.min(Refresh.created_at)).where(Refresh.family==family,Refresh.user_id==user.id)) if family else None
    expires=(first.replace(tzinfo=timezone.utc) if first else now())+timedelta(hours=hours)
    record = Refresh(user_id=user.id, digest=hashlib.sha256(raw.encode()).hexdigest(), family=family or str(uuid.uuid4()), expires=expires,mfa_verified=mfa_verified)
    session.add(record)
    await session.flush()
    token = jwt.encode({'sub': user.id, 'sid': record.id, 'aud': settings().jwt_audience, 'iss':settings().jwt_issuer,
        'iat':now(),'nbf':now(),'jti':str(uuid.uuid4()),'exp': min(expires,now() + timedelta(minutes=15))}, settings().jwt_secret, algorithm='HS256')
    response.set_cookie('placement_refresh', raw, max_age=604800 if remember else None, httponly=True, secure=settings().cookie_secure, samesite='strict', path='/api/auth')
    response.set_cookie('placement_remember','1' if remember else '0',max_age=604800 if remember else None,httponly=True,secure=settings().cookie_secure,samesite='strict',path='/api/auth')
    await session.commit()
    return {'access_token': token, 'token_type': 'bearer'}


async def rotate(request, response, session):
    guard_origin(request)
    raw = request.cookies.get('placement_refresh', '')
    record = await session.scalar(select(Refresh).where(Refresh.digest == hashlib.sha256(raw.encode()).hexdigest()).with_for_update())
    if not record:
        raise HTTPException(401, 'Invalid refresh session')
    if record.revoked:
        await session.execute(update(Refresh).where(Refresh.family == record.family).values(revoked=True))
        await session.commit()
        raise HTTPException(401, 'Session reuse detected; sign in again')
    if record.expires.replace(tzinfo=timezone.utc) < now():
        raise HTTPException(401, 'Session expired')
    user = await session.get(User, record.user_id)
    if not await live_session(session,user,record):
        await session.execute(update(Refresh).where(Refresh.family==record.family).values(revoked=True))
        await session.commit()
        raise HTTPException(401, 'Session expired. Please sign in again')
    record.revoked = True
    return await issue(session, user, response, record.family,remember=request.cookies.get('placement_remember','1')!='0',mfa_verified=record.mfa_verified)
