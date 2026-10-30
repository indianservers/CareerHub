import hashlib
import secrets
import uuid
from datetime import timedelta, timezone
import jwt
from argon2 import PasswordHasher
from fastapi import Depends, HTTPException, Request, Response
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession
from .core import db, settings
from .models import User, UserRole, RolePermission, Permission, Refresh, now

hasher = PasswordHasher()
bearer = HTTPBearer(auto_error=False)
ALL = {'students.read', 'students.write', 'students.archive', 'academics.write', 'companies.read',
       'companies.write', 'documents.read', 'documents.write', 'admin.write', 'users.write', 'audit.read', 'reports.read'}
ROLES = {'officer': ALL, 'assistant': ALL - {'students.archive', 'admin.write', 'users.write', 'audit.read', 'documents.read', 'academics.write'},
         'student': {'self.read', 'self.write'}}


def password_policy(value):
    if len(value) < 12 or not any(c.isupper() for c in value) or not any(c.isdigit() for c in value):
        raise HTTPException(422, 'Password needs 12 characters, an uppercase letter and a digit')
    return value


async def permissions(session, user):
    key=('permissions',user.id)
    if key not in session.info:
        session.info[key]=set((await session.scalars(select(Permission.name).join(RolePermission, RolePermission.permission_id == Permission.id)
            .join(UserRole, UserRole.role_id == RolePermission.role_id).where(UserRole.user_id == user.id))).all())
    return session.info[key]


async def current(credentials: HTTPAuthorizationCredentials | None = Depends(bearer), session: AsyncSession = Depends(db)):
    try:
        if not credentials:
            raise ValueError()
        payload = jwt.decode(credentials.credentials, settings().jwt_secret, algorithms=['HS256'], audience='placement-api')
        user = await session.get(User, payload['sub'])
        token_session = await session.get(Refresh, payload['sid'])
        if not user or not user.active or not token_session or token_session.revoked:
            raise ValueError()
        return user
    except (jwt.PyJWTError, ValueError, KeyError):
        raise HTTPException(401, 'Session expired. Please sign in again')


def require(permission):
    async def dependency(user=Depends(current), session=Depends(db)):
        if permission not in await permissions(session, user):
            raise HTTPException(403, 'You do not have permission for this action')
        return user
    return dependency


def guard_origin(request: Request):
    origin = request.headers.get('origin')
    if origin and origin not in settings().cors_origins:
        raise HTTPException(403, 'Origin is not allowed')


async def issue(session, user, response: Response, family=None, remember=True):
    raw = secrets.token_urlsafe(48)
    record = Refresh(user_id=user.id, digest=hashlib.sha256(raw.encode()).hexdigest(), family=family or str(uuid.uuid4()), expires=now() + timedelta(days=7))
    session.add(record)
    await session.flush()
    token = jwt.encode({'sub': user.id, 'sid': record.id, 'aud': 'placement-api', 'exp': now() + timedelta(minutes=15)}, settings().jwt_secret, algorithm='HS256')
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
    if not user or not user.active:
        raise HTTPException(401, 'Account disabled')
    record.revoked = True
    return await issue(session, user, response, record.family,remember=request.cookies.get('placement_remember','1')!='0')
