"""Institution question banks, published mocks and private attempt history."""
from datetime import timedelta, timezone
from random import SystemRandom
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import Field, StringConstraints, model_validator
from sqlalchemy import DateTime, JSON, ForeignKey, Index, UniqueConstraint, func, select
from sqlalchemy.orm import Mapped, mapped_column

from .core import Base, db
from .models import Scoped, now
from .schemas import Strict
from .security import current, permissions, require

router = APIRouter(prefix='/api/auth/quizzes', tags=['Quizzes'])
officer = require('admin.write')


async def participant(actor=Depends(current), session=Depends(db)):
    if not (await permissions(session, actor)).intersection({'companies.read', 'self.read', 'admin.write'}):
        raise HTTPException(403, 'Quiz access required')
    return actor


class Bank(Scoped, Base):
    __tablename__ = 'quiz_banks'
    title: Mapped[str]
    author_id: Mapped[str] = mapped_column(ForeignKey('users.id'))


class Item(Scoped, Base):
    __tablename__ = 'quiz_items'
    bank_id: Mapped[str] = mapped_column(ForeignKey('quiz_banks.id'), index=True)
    content: Mapped[dict] = mapped_column(JSON)


class Mock(Scoped, Base):
    __tablename__ = 'quiz_mocks'
    title: Mapped[str]
    author_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    bank_id: Mapped[str] = mapped_column(ForeignKey('quiz_banks.id'))
    minutes: Mapped[int]
    size: Mapped[int]
    pool: Mapped[list] = mapped_column(JSON)
    published: Mapped[bool] = mapped_column(default=True)


class Attempt(Scoped, Base):
    __tablename__ = 'quiz_attempts'
    __table_args__ = (UniqueConstraint('user_id', 'receipt'),
                      Index('quiz_history', 'user_id', 'completed_at'))
    user_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    mock_id: Mapped[str | None] = mapped_column(ForeignKey('quiz_mocks.id'))
    receipt: Mapped[str | None]
    title: Mapped[str]
    mode: Mapped[str]
    questions: Mapped[list] = mapped_column(JSON)
    choices: Mapped[list | None] = mapped_column(JSON, nullable=True)
    score: Mapped[int | None]
    size: Mapped[int]
    completed_at = mapped_column(DateTime(timezone=True), nullable=True)


TABLES = (Bank, Item, Mock, Attempt)
Title = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)]
Option = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=400)]
Choices = Annotated[list[Annotated[int, Field(strict=True, ge=0, le=3)] | None], Field(max_length=200)]


class Named(Strict):
    title: Title


class Question(Strict):
    prompt: str = Field(min_length=1, max_length=2000)
    options: list[Option] = Field(min_length=4, max_length=4)
    correct: int = Field(ge=0, le=3)
    explanation: str = Field(default='', max_length=2000)

    @model_validator(mode='after')
    def distinct(self):
        if len(set(self.options)) != 4:
            raise ValueError('Enter four different options')
        return self


class Publish(Named):
    size: int = Field(ge=1, le=200)
    minutes: int = Field(ge=1, le=240)


class Submission(Strict):
    choices: Choices


class Practice(Submission):
    receipt: UUID
    timed: bool
    topic: Title
    questions: list[Question] = Field(min_length=1, max_length=30)


async def owned(session, model, key, actor, *, lock=False):
    stmt = select(model).where(model.id == str(key), model.institution_id == actor.institution_id)
    if model is Attempt:
        stmt = stmt.where(Attempt.user_id == actor.id)
    row = await session.scalar(stmt.with_for_update() if lock else stmt)
    if row is None:
        raise HTTPException(404, 'Quiz resource not found')
    return row


@router.get('/banks')
async def banks(actor=Depends(officer), session=Depends(db)):
    count = select(func.count(Item.id)).where(Item.bank_id == Bank.id,
        Item.institution_id == actor.institution_id).scalar_subquery()
    rows = await session.execute(select(Bank, count).where(
        Bank.institution_id == actor.institution_id).order_by(Bank.created_at.desc()))
    return [dict(id=b.id, title=b.title, size=n) for b, n in rows]


@router.post('/banks')
async def create_bank(data: Named, actor=Depends(officer), session=Depends(db)):
    bank = Bank(institution_id=actor.institution_id, author_id=actor.id, title=data.title)
    session.add(bank)
    await session.commit()
    return {'id': bank.id}


@router.post('/banks/{key}/items')
async def add_item(key: UUID, data: Question, actor=Depends(officer), session=Depends(db)):
    bank = await owned(session, Bank, key, actor)
    item = Item(institution_id=actor.institution_id, bank_id=bank.id, content=data.model_dump())
    session.add(item)
    await session.commit()
    return {'id': item.id}


@router.get('/banks/{key}/items')
async def items(key: UUID, offset: int = Query(0, ge=0), actor=Depends(officer), session=Depends(db)):
    bank = await owned(session, Bank, key, actor)
    return list(await session.scalars(select(Item.content).where(Item.bank_id == bank.id,
        Item.institution_id == actor.institution_id).order_by(Item.created_at.desc(), Item.id).offset(offset).limit(20)))


@router.post('/banks/{key}/publish')
async def publish(key: UUID, data: Publish, actor=Depends(officer), session=Depends(db)):
    bank = await owned(session, Bank, key, actor)
    pool = list(await session.scalars(select(Item.content).where(
        Item.institution_id == actor.institution_id, Item.bank_id == bank.id)))
    if data.size > len(pool):
        raise HTTPException(422, 'Add more questions or reduce the quiz size')
    mock = Mock(institution_id=actor.institution_id, author_id=actor.id, bank_id=bank.id,
                pool=pool, **data.model_dump())
    session.add(mock)
    await session.commit()
    return {'id': mock.id}


@router.get('/mocks')
async def mocks(actor=Depends(participant), session=Depends(db)):
    rows = await session.execute(select(Mock.id, Mock.title, Mock.size, Mock.minutes).where(
        Mock.institution_id == actor.institution_id, Mock.published).order_by(Mock.created_at.desc()))
    return [dict(row) for row in rows.mappings()]


@router.post('/mocks/{key}/withdraw')
async def withdraw(key: UUID, actor=Depends(officer), session=Depends(db)):
    mock = await owned(session, Mock, key, actor)
    mock.published = False
    await session.commit()
    return {'published': False}


@router.post('/mocks/{key}/start')
async def start(key: UUID, actor=Depends(participant), session=Depends(db)):
    mock = await owned(session, Mock, key, actor)
    if not mock.published:
        raise HTTPException(404, 'Quiz withdrawn')
    questions = SystemRandom().sample(mock.pool, mock.size)
    attempt = Attempt(institution_id=actor.institution_id, user_id=actor.id, mock_id=mock.id,
                      title=mock.title, mode='Published mock', questions=questions, size=mock.size)
    session.add(attempt)
    await session.commit()
    return dict(id=attempt.id, minutes=mock.minutes, title=mock.title,
                questions=[dict(prompt=q['prompt'], options=q['options']) for q in questions])


def grade(attempt, choices):
    if len(choices) != attempt.size:
        raise HTTPException(422, 'Expected one response per question')
    attempt.choices = choices
    attempt.score = sum(q['correct'] == choice for q, choice in zip(attempt.questions, choices))
    attempt.completed_at = now()


def review(attempt):
    return dict(id=attempt.id, title=attempt.title, mode=attempt.mode, score=attempt.score,
                questions=attempt.questions, choices=attempt.choices, completed_at=attempt.completed_at)


@router.post('/attempts/{key}/submit')
async def submit(key: UUID, data: Submission, actor=Depends(participant), session=Depends(db)):
    attempt = await owned(session, Attempt, key, actor, lock=True)
    if not attempt.completed_at:
        mock = await owned(session, Mock, attempt.mock_id, actor)
        deadline = attempt.created_at.replace(tzinfo=timezone.utc) + timedelta(minutes=mock.minutes)
        # Allow delivery of the automatic submission after the browser timer expires.
        grade(attempt, data.choices if now() <= deadline + timedelta(seconds=15) else [None]*attempt.size)
        await session.commit()
    return review(attempt)


@router.post('/practice')
async def practice(data: Practice, actor=Depends(participant), session=Depends(db)):
    # Client-generated practice is deliberately separate from officer-authored scores.
    existing = await session.scalar(select(Attempt).where(Attempt.user_id == actor.id,
        Attempt.institution_id == actor.institution_id, Attempt.receipt == str(data.receipt)))
    if existing:
        return review(existing)
    attempt = Attempt(institution_id=actor.institution_id, user_id=actor.id, receipt=str(data.receipt),
                      title=data.topic, mode='Timed practice' if data.timed else 'Practice',
                      questions=[q.model_dump() for q in data.questions], size=len(data.questions))
    grade(attempt, data.choices)
    session.add(attempt)
    await session.commit()
    return review(attempt)


@router.get('/history')
async def history(offset: int = Query(0, ge=0), actor=Depends(participant), session=Depends(db)):
    rows = await session.execute(select(Attempt.id, Attempt.title, Attempt.mode, Attempt.size,
        Attempt.score, Attempt.completed_at).where(Attempt.user_id == actor.id,
        Attempt.institution_id == actor.institution_id, Attempt.completed_at.is_not(None))
        .order_by(Attempt.completed_at.desc(), Attempt.id).offset(offset).limit(20))
    return [dict(row) for row in rows.mappings()]


@router.get('/history/{key}')
async def detail(key: UUID, actor=Depends(participant), session=Depends(db)):
    attempt = await owned(session, Attempt, key, actor)
    if not attempt.completed_at:
        raise HTTPException(404, 'Attempt not submitted')
    return review(attempt)
