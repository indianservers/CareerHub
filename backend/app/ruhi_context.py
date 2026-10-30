"""Actor-bound query context; conversational history never authorizes data access."""
from datetime import timedelta
from typing import Literal
import jwt
from fastapi import HTTPException
from pydantic import BaseModel, ConfigDict, Field
from .core import settings
from .models import now

class Context(BaseModel):
    model_config = ConfigDict(extra='forbid')
    command_id: str = Field(max_length=80)
    query: str = Field(default='', max_length=100)
    page: int = Field(default=1, ge=1, le=100000)
    count_only: bool = False
    direction: Literal['asc', 'desc'] | None = None

def seal(context, actor):
    return jwt.encode({'iss': settings().jwt_issuer, 'aud': 'ruhi-query-context',
        'sub': actor.id, 'institution_id': actor.institution_id,
        'exp': now() + timedelta(minutes=15), 'state': context.model_dump()},
        settings().jwt_secret, algorithm='HS256')

def unseal(token, actor):
    try:
        value = jwt.decode(token, settings().jwt_secret, algorithms=['HS256'],
            audience='ruhi-query-context', issuer=settings().jwt_issuer,
            options={'require': ['sub', 'institution_id', 'exp', 'state']})
        if value['sub'] != actor.id or value['institution_id'] != actor.institution_id:
            raise ValueError()
        return Context.model_validate(value['state'])
    except (jwt.InvalidTokenError, ValueError, KeyError):
        raise HTTPException(409, 'Ruhi query context expired or is invalid. Run the original command again.')

FOLLOW_UPS = {'next': 'next', 'next page': 'next', 'show more': 'next',
    'previous page': 'previous', 'previous': 'previous',
    'count these': 'count', 'how many are there': 'count',
    'show these records': 'records', 'sort ascending': 'asc',
    'sort descending': 'desc', 'highest first': 'desc', 'lowest first': 'asc'}

def follow_up(message):
    return FOLLOW_UPS.get(' '.join(message.strip().lower().rstrip('.?!').split()))
