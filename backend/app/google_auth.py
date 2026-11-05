"""Exchange a verified Firebase Google identity for a normal portal session."""
import asyncio
from datetime import timezone

import jwt
from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel, Field, ConfigDict
from sqlalchemy import select

from .core import db, settings
from .models import User, Institution, now
from .security import guard_origin, issue, permissions
from .mfa import MFAFactor, challenge
from .auth_limits import enforce
from .operations.service import audit

PROJECT = 'trainingplacement-c10df'
keys = jwt.PyJWKClient(
    'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com',
    cache_jwk_set=True, lifespan=3600, timeout=10,
)
router = APIRouter(prefix='/api/auth', tags=['Authentication'])


class GoogleLogin(BaseModel):
    model_config = ConfigDict(extra='forbid')
    id_token: str = Field(min_length=20, max_length=16000)
    remember: bool = True


def verify_identity(token):
    key = keys.get_signing_key_from_jwt(token).key
    claims = jwt.decode(token, key, algorithms=['RS256'], audience=PROJECT,
                        issuer='https://securetoken.google.com/' + PROJECT,
                        options={'require': ['exp', 'iat', 'sub', 'aud', 'iss', 'auth_time']})
    if (claims.get('email_verified') is not True or not claims.get('email')
            or claims.get('firebase', {}).get('sign_in_provider') != 'google.com'
            or not claims['sub'] or len(claims['sub']) > 128
            or claims['auth_time'] > now().timestamp()
            or now().timestamp() - claims['auth_time'] > 300):
        raise jwt.InvalidTokenError('A recent verified Google sign-in is required')
    return claims


@router.post('/google')
async def google_login(data: GoogleLogin, request: Request, response: Response, session=Depends(db)):
    guard_origin(request)
    await enforce(session, request, 'google-login', 30)
    try:
        claims = await asyncio.to_thread(verify_identity, data.id_token)
    except jwt.PyJWKClientConnectionError:
        raise HTTPException(503, 'Google verification is temporarily unavailable. Try again.')
    except (jwt.PyJWTError, ValueError, KeyError, TypeError):
        raise HTTPException(401, 'Google sign-in could not be verified. Sign in again.')
    user = await session.scalar(select(User).where(User.email == claims['email'].strip().lower()).with_for_update())
    if (not user or not user.active or
            user.locked_until and user.locked_until.replace(tzinfo=timezone.utc) > now()):
        raise HTTPException(403, 'Use the Google account for your approved CampusHub account. Contact your placement administrator for access.')
    institution = await session.get(Institution, user.institution_id)
    if not institution or institution.status != 'active':
        raise HTTPException(403, 'Your college is not active. Contact the platform administrator.')
    factor = await session.scalar(select(MFAFactor).where(MFAFactor.user_id == user.id))
    staff = bool((await permissions(session, user)) & {'students.read', 'companies.read', 'admin.write', 'users.write', 'platform.manage'})
    audit(session, request, user, 'auth.google', user)
    if factor and factor.enabled or settings().require_staff_mfa and staff:
        return await challenge(session, user, data.remember)
    return await issue(session, user, response, remember=data.remember)
