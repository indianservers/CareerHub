"""Placement calendar workspace: persisted planning, readiness and availability.

CalendarEvent remains the authoritative schedule. Planning data never bypasses
its institution lock, conflict validation or the interview lifecycle.
"""
from datetime import datetime, timedelta, timezone
from typing import Literal
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, ConfigDict, Field, model_validator
from sqlalchemy import JSON, ForeignKey, String, UniqueConstraint, select
from sqlalchemy.orm import Mapped, mapped_column

from ..core import Base, db
from ..models import Scoped, FilterPreset, now
from ..security import require
from . import service as svc
from .models import CalendarEvent, CalendarResource, Drive
from .schemas import CalendarInput


class CalendarDetail(Scoped, Base):
    __tablename__ = 'calendar_details'
    event_id: Mapped[str] = mapped_column(ForeignKey('calendar_events.id'), unique=True)
    data: Mapped[dict] = mapped_column(JSON, default=dict)
    record_version: Mapped[int] = mapped_column(default=1)


class CalendarBlock(Scoped, Base):
    __tablename__ = 'calendar_blocks'
    title: Mapped[str] = mapped_column(String(200))
    data: Mapped[dict] = mapped_column(JSON, default=dict)
    record_version: Mapped[int] = mapped_column(default=1)


class CalendarPreference(Scoped, Base):
    __tablename__ = 'calendar_preferences'
    user_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    data: Mapped[dict] = mapped_column(JSON, default=dict)
    record_version: Mapped[int] = mapped_column(default=1)
    __table_args__ = (UniqueConstraint('institution_id', 'user_id'),)


class CalendarBooking(Scoped, Base):
    __tablename__ = 'calendar_bookings'
    actor_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)
    data: Mapped[dict] = mapped_column(JSON)
    status: Mapped[str] = mapped_column(String(30), default='pending')
    record_version: Mapped[int] = mapped_column(default=1)


class Strict(BaseModel):
    model_config = ConfigDict(extra='forbid')


class DetailInput(Strict):
    expected_version: int = Field(ge=0)
    notes: str = Field(default='', max_length=4000)
    meeting_url: str = Field(default='', max_length=500)
    checklist: dict[str, bool] = Field(default_factory=dict, max_length=20)
    reminder_minutes: list[int] = Field(default_factory=lambda: [30], max_length=5)
    buffer_minutes: int = Field(default=0, ge=0, le=180)
    predecessor_ids: list[UUID] = Field(default_factory=list, max_length=20)
    rsvp: dict[str, Literal['pending', 'accepted', 'declined', 'tentative']] = Field(default_factory=dict, max_length=100)
    live_state: Literal['scheduled', 'waiting', 'interviewing', 'completed', 'delayed', 'absent'] = 'scheduled'
    series_id: str = Field(default='', max_length=80)
    creation_fingerprint: str = Field(default='', max_length=64)

    @model_validator(mode='after')
    def validate_detail(self):
        if self.meeting_url and not self.meeting_url.startswith('https://'):
            raise ValueError('Meeting links require HTTPS')
        if any(m < 0 or m > 10080 for m in self.reminder_minutes):
            raise ValueError('Reminders must be within one week')
        if any(len(key) > 200 for key in [*self.checklist, *self.rsvp]):
            raise ValueError('Checklist and RSVP labels are too long')
        return self


class BlockInput(Strict):
    title: str = Field(min_length=3, max_length=200)
    starts_at: datetime
    ends_at: datetime
    kind: Literal['exam', 'class', 'holiday', 'break', 'focus', 'out_of_office', 'hold'] = 'exam'
    resource_ids: list[UUID] = Field(default_factory=list, max_length=50)
    department_ids: list[UUID] = Field(default_factory=list, max_length=50)
    coordinator_id: UUID | None = None

    @model_validator(mode='after')
    def ordered(self):
        if not self.starts_at.tzinfo or not self.ends_at.tzinfo or self.ends_at <= self.starts_at:
            raise ValueError('Provide ordered dates with timezone offsets')
        if self.ends_at - self.starts_at > timedelta(days=366):
            raise ValueError('Block may span at most one year')
        return self


class PreferenceInput(Strict):
    expected_version: int = Field(default=0, ge=0)
    date: str = Field(default='', max_length=30)
    view: Literal['month', 'week', 'day', 'agenda', 'resources'] = 'week'
    timezone: str = Field(default='Asia/Kolkata', max_length=80)
    work_start: int = Field(default=9, ge=0, le=23)
    work_end: int = Field(default=18, ge=1, le=24)
    work_days: list[int] = Field(default_factory=lambda: [1, 2, 3, 4, 5], max_length=7)
    filters: dict[str, str] = Field(default_factory=dict, max_length=10)

    @model_validator(mode='after')
    def valid(self):
        if self.work_end <= self.work_start or any(day not in range(1, 8) for day in self.work_days):
            raise ValueError('Choose valid working hours and weekdays')
        if set(self.filters) - {'company', 'department', 'hr', 'status', 'event_type', 'student', 'q', 'mine'}:
            raise ValueError('Unknown calendar filter')
        if any(len(v) > 300 for v in self.filters.values()):
            raise ValueError('Filter is too long')
        try:
            ZoneInfo(self.timezone)
        except ZoneInfoNotFoundError:
            raise ValueError('Choose an IANA timezone')
        return self


router = APIRouter(prefix='/api/v1/operations/calendar-workspace', tags=['Calendar workspace'])


@router.get('/catalog')
async def catalog(actor=Depends(require('companies.read')), session=Depends(db)):
    from ..models import Company, User, Role, UserRole
    staff = select(UserRole.user_id).join(Role, Role.id == UserRole.role_id).where(Role.name.in_(['officer', 'assistant']))
    return {'companies': [{'id':r.id,'name':r.name} for r in (await session.scalars(select(Company).where(Company.institution_id == actor.institution_id))).all()],
        'users': [{'id':r.id,'name':r.name} for r in (await session.scalars(select(User).where(User.institution_id == actor.institution_id, User.active == True, User.id.in_(staff)))).all()],
        'resources':[svc.raw(r) for r in (await session.scalars(select(CalendarResource).where(CalendarResource.institution_id == actor.institution_id))).all()]}


def utc(value):
    return value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value.astimezone(timezone.utc)


async def planning_conflicts(session, actor, start, end, resources, coordinator=None,
                             departments=None, exclude=None, predecessor_ids=None, student_ids=None):
    """Additional constraints shared by create, suggestion and reschedule paths."""
    from ..student360.placement_models import Interview
    from ..models import Student
    target_students=set(student_ids or [])
    if exclude:
        target_students.update((await session.scalars(select(Interview.student_id).where(
            Interview.institution_id==actor.institution_id,Interview.calendar_event_id==exclude))).all())
    departments=set(departments or [])
    if target_students:
        departments.update(id for id in (await session.scalars(select(Student.department_id).where(
            Student.institution_id==actor.institution_id,Student.id.in_(target_students)))).all() if id)
    blocks = (await session.scalars(select(CalendarBlock).where(
        CalendarBlock.institution_id == actor.institution_id))).all()
    conflicts = []
    for block in blocks:
        data = block.data
        if utc(datetime.fromisoformat(data['starts_at'])) >= utc(end) or utc(datetime.fromisoformat(data['ends_at'])) <= utc(start):
            continue
        scoped = data.get('resource_ids') or data.get('department_ids') or data.get('coordinator_id')
        if not scoped or set(resources) & set(data.get('resource_ids', [])) or set(departments or []) & set(data.get('department_ids', [])) or (coordinator and coordinator == data.get('coordinator_id')):
            conflicts.append({'id': block.id, 'title': block.title, 'reason': data['kind']})
    details = (await session.scalars(select(CalendarDetail).where(
        CalendarDetail.institution_id == actor.institution_id))).all()
    from ..student360.placement_models import Interview
    interview_rows = (await session.execute(select(Interview.calendar_event_id, Interview.student_id).where(
        Interview.institution_id == actor.institution_id, Interview.status.not_in(['cancelled','rescheduled']),
        Interview.calendar_event_id.in_([d.event_id for d in details] + ([exclude] if exclude else []))))).all()
    event_students = {}
    for event_id, student_id in interview_rows:
        event_students.setdefault(event_id,set()).add(student_id)
    target_students |= event_students.get(exclude,set())
    event_ids = [d.event_id for d in details]
    events = {e.id: e for e in (await session.scalars(select(CalendarEvent).where(
        CalendarEvent.institution_id == actor.institution_id, CalendarEvent.id.in_(event_ids),
        CalendarEvent.status != 'cancelled'))).all()} if event_ids else {}
    for detail in details:
        event = events.get(detail.event_id)
        if not event or event.id == exclude:
            continue
        minutes = detail.data.get('buffer_minutes', 0)
        if minutes and (set(resources) & set(event.resource_ids or []) or (coordinator and coordinator == event.coordinator_id) or target_students & event_students.get(event.id,set())):
            if utc(event.starts_at) - timedelta(minutes=minutes) < utc(end) and utc(event.ends_at) + timedelta(minutes=minutes) > utc(start):
                conflicts.append({'id': event.id, 'title': event.title, 'reason': 'Preparation / travel buffer'})
    own = next((d for d in details if d.event_id == exclude), None)
    dependencies = predecessor_ids if predecessor_ids is not None else (own.data.get('predecessor_ids', []) if own else [])
    for predecessor in dependencies:
        event = await svc.get(session, CalendarEvent, str(predecessor), actor)
        if event.id == exclude or utc(event.ends_at) > utc(start) or event.status == 'cancelled':
            conflicts.append({'id': event.id, 'title': event.title, 'reason': 'Required predecessor must finish first'})
    # Moving a predecessor must also respect already configured successors.
    if exclude:
        for detail in details:
            successor = events.get(detail.event_id)
            if exclude in detail.data.get('predecessor_ids', []) and successor and utc(end) > utc(successor.starts_at):
                conflicts.append({'id': successor.id, 'title': successor.title, 'reason': 'Dependent activity starts before this activity finishes'})
    return conflicts


@router.get('/state')
async def state(actor=Depends(require('companies.read')), session=Depends(db)):
    preference = await session.scalar(select(CalendarPreference).where(
        CalendarPreference.institution_id == actor.institution_id, CalendarPreference.user_id == actor.id))
    views = (await session.scalars(select(FilterPreset).where(
        FilterPreset.institution_id == actor.institution_id, FilterPreset.user_id == actor.id))).all()
    blocks = (await session.scalars(select(CalendarBlock).where(CalendarBlock.institution_id == actor.institution_id))).all()
    return {'preference': svc.raw(preference) if preference else None,
            'views': [svc.raw(v) for v in views if v.filters.get('context') == 'calendar'],
            'blocks': [svc.raw(b) for b in blocks],
            'integrations': {'status_endpoint':'/api/v1/operations/calendar-connections',
                             'ics': 'available', 'external_delivery': False}}


@router.put('/preferences')
async def preferences(data: PreferenceInput, request: Request, actor=Depends(require('companies.read')), session=Depends(db)):
    await svc.lock_calendar(session, actor)
    row = await session.scalar(select(CalendarPreference).where(
        CalendarPreference.institution_id == actor.institution_id, CalendarPreference.user_id == actor.id))
    if row:
        await svc.version(session, row, data.expected_version)
    elif data.expected_version:
        raise HTTPException(409, 'Calendar preferences changed; reload')
    else:
        row = CalendarPreference(institution_id=actor.institution_id, user_id=actor.id)
        session.add(row)
    row.data = data.model_dump(exclude={'expected_version'})
    await session.flush()
    await session.commit()
    return svc.raw(row)


@router.post('/views', status_code=201)
async def save_view(data: dict, actor=Depends(require('companies.read')), session=Depends(db)):
    if set(data) != {'name', 'state'} or not isinstance(data['name'], str) or not 1 <= len(data['name'].strip()) <= 100:
        raise HTTPException(422, 'Provide a view name and calendar state')
    try:
        validated = PreferenceInput.model_validate(data['state'])
    except ValueError:
        raise HTTPException(422, 'Invalid calendar view state')
    row = FilterPreset(institution_id=actor.institution_id, user_id=actor.id, name=data['name'].strip(),
                       filters={'context': 'calendar', 'state': validated.model_dump(exclude={'expected_version'})})
    session.add(row)
    await session.commit()
    return svc.raw(row)


@router.post('/blocks', status_code=201)
async def add_block(data: BlockInput, request: Request, actor=Depends(require('companies.write')), session=Depends(db)):
    await svc.lock_calendar(session, actor)
    for resource in data.resource_ids:
        await svc.get(session, CalendarResource, str(resource), actor)
    from ..models import Department
    for department in data.department_ids:
        await svc.get(session, Department, str(department), actor)
    await svc.links(session, actor, {'coordinator_id': str(data.coordinator_id) if data.coordinator_id else None})
    row = CalendarBlock(institution_id=actor.institution_id, title=data.title,
                        data=data.model_dump(mode='json', exclude={'title'}))
    session.add(row)
    await session.flush()
    svc.audit(session, request, actor, 'block.create', row)
    await session.commit()
    return svc.raw(row)


@router.delete('/blocks/{id}')
async def delete_block(id: UUID, request: Request, actor=Depends(require('companies.write')), session=Depends(db)):
    await svc.lock_calendar(session, actor)
    row = await svc.get(session, CalendarBlock, str(id), actor)
    svc.audit(session, request, actor, 'block.delete', row)
    await session.delete(row)
    await session.commit()
    return {'deleted': True}


@router.get('/events/{id}')
async def detail(id: UUID, actor=Depends(require('companies.read')), session=Depends(db)):
    event = await svc.get(session, CalendarEvent, str(id), actor)
    row = await session.scalar(select(CalendarDetail).where(CalendarDetail.event_id == event.id,
                                                           CalendarDetail.institution_id == actor.institution_id))
    from ..student360.placement_models import Interview
    interview = await session.scalar(select(Interview).where(Interview.calendar_event_id == event.id,
                                                            Interview.institution_id == actor.institution_id))
    event_data=svc.raw(event)
    if event.drive_id:
        drive=await svc.get(session,Drive,event.drive_id,actor)
        event_data['company_id']=event_data.get('company_id') or drive.company_id
        event_data['hr_contact_id']=event_data.get('hr_contact_id') or drive.hr_contact_id
    return {'event': event_data, 'detail': svc.raw(row) if row else None,
            'interview': svc.raw(interview) if interview else None,
            'affected_students': await svc.affected(session, actor, event.drive_id) if event.drive_id else []}


@router.put('/events/{id}')
async def save_detail(id: UUID, data: DetailInput, request: Request, actor=Depends(require('companies.write')), session=Depends(db)):
    await svc.lock_calendar(session, actor)
    event = await svc.get(session, CalendarEvent, str(id), actor)
    buffer = timedelta(minutes=data.buffer_minutes)
    conflicts = await planning_conflicts(session, actor, utc(event.starts_at)-buffer, utc(event.ends_at)+buffer,
        event.resource_ids, event.coordinator_id, event.department_ids, event.id,
        [str(v) for v in data.predecessor_ids])
    conflicts += [svc.raw(row) for row in await svc.conflicts(session,actor,utc(event.starts_at)-buffer,
        utc(event.ends_at)+buffer,event.resource_ids,event.coordinator_id,event.id)]
    if conflicts:
        raise HTTPException(409, {'message': 'Resolve planning conflicts first', 'conflicts': conflicts})
    row = await session.scalar(select(CalendarDetail).where(CalendarDetail.event_id == event.id,
                                                           CalendarDetail.institution_id == actor.institution_id))
    if row:
        await svc.version(session, row, data.expected_version)
    elif data.expected_version:
        raise HTTPException(409, 'Event details changed; reload')
    else:
        row = CalendarDetail(institution_id=actor.institution_id, event_id=event.id)
        session.add(row)
    original_fingerprint = row.data.get('creation_fingerprint','') if row.data else ''
    row.data = {**data.model_dump(mode='json', exclude={'expected_version'}), 'creation_fingerprint':original_fingerprint}
    await session.flush()
    svc.audit(session, request, actor, 'detail.update', row)
    await session.commit()
    return svc.raw(row)


class SlotInput(Strict):
    drive_id: UUID
    starts_at: datetime
    ends_at: datetime
    duration_minutes: int = Field(default=30, ge=5, le=480)
    buffer_minutes: int = Field(default=0, ge=0, le=180)
    resource_ids: list[UUID] = Field(default_factory=list, max_length=30)
    coordinator_id: UUID | None = None
    timezone: str = 'Asia/Kolkata'
    work_start: int = Field(default=9, ge=0, le=23)
    work_end: int = Field(default=18, ge=1, le=24)
    work_days: list[int] = Field(default_factory=lambda: [1, 2, 3, 4, 5], max_length=7)

    @model_validator(mode='after')
    def valid(self):
        if not self.starts_at.tzinfo or not self.ends_at.tzinfo or not timedelta(0) < self.ends_at - self.starts_at <= timedelta(days=14):
            raise ValueError('Choose a timezone-aware search window of up to 14 days')
        PreferenceInput(timezone=self.timezone, work_start=self.work_start, work_end=self.work_end, work_days=self.work_days)
        return self


@router.post('/slots')
async def slots(data: SlotInput, actor=Depends(require('companies.read')), session=Depends(db)):
    drive = await svc.get(session, Drive, str(data.drive_id), actor)
    resources = [str(v) for v in data.resource_ids]
    await svc.validate_event(session, actor, {'resource_ids': resources, 'coordinator_id': str(data.coordinator_id) if data.coordinator_id else None}, drive)
    zone = ZoneInfo(data.timezone)
    students = [r['id'] for r in await svc.affected(session,actor,drive.id)]
    cursor = data.starts_at
    result = []
    # Bounded search, deterministic chronological ranking; no invented availability.
    while cursor + timedelta(minutes=data.duration_minutes) <= data.ends_at and len(result) < 20:
        end = cursor + timedelta(minutes=data.duration_minutes)
        local, local_end = cursor.astimezone(zone), end.astimezone(zone)
        if local.isoweekday() in data.work_days and local.hour >= data.work_start and local_end.date() == local.date() and (local_end.hour * 60 + local_end.minute) <= data.work_end * 60:
            start_buffer = cursor - timedelta(minutes=data.buffer_minutes)
            end_buffer = end + timedelta(minutes=data.buffer_minutes)
            collisions = await svc.conflicts(session, actor, start_buffer, end_buffer, resources,
                str(data.coordinator_id) if data.coordinator_id else None, drive_id=drive.id)
            planning = await planning_conflicts(session, actor, start_buffer, end_buffer, resources,
                str(data.coordinator_id) if data.coordinator_id else None, student_ids=students)
            if not collisions and not planning:
                result.append({'starts_at': cursor, 'ends_at': end,
                    'reason': 'No recorded candidate, resource, coordinator or blackout conflict; within working hours'})
        cursor += timedelta(minutes=15)
    return {'items': result, 'scope': 'Internal recorded availability only; external calendars are not connected'}


class SeriesInput(Strict):
    event: CalendarInput
    count: int = Field(default=1, ge=1, le=52)
    interval_days: int = Field(default=7, ge=1, le=365)
    idempotency_key: str = Field(min_length=16, max_length=80)
    buffer_minutes: int = Field(default=0, ge=0, le=180)


@router.post('/series', status_code=201)
async def create_series(data: SeriesInput, request: Request, actor=Depends(require('companies.write')), session=Depends(db)):
    import hashlib, json
    fingerprint=hashlib.sha256(json.dumps(data.model_dump(mode='json'),sort_keys=True).encode()).hexdigest()
    await svc.lock_calendar(session, actor)
    existing = (await session.scalars(select(CalendarDetail).where(CalendarDetail.institution_id == actor.institution_id,
        CalendarDetail.data['series_id'].as_string() == data.idempotency_key))).all()
    if existing:
        if any(d.data.get('creation_fingerprint')!=fingerprint for d in existing):
            raise HTTPException(409,'This request key was already used for different activity settings')
        return {'items': [svc.raw(await svc.get(session, CalendarEvent, d.event_id, actor)) for d in existing], 'replayed': True}
    values = svc.values(data.event.model_dump())
    drive = await svc.get(session, Drive, values['drive_id'], actor)
    await svc.validate_event(session, actor, values, drive)
    expected_attendees=values.pop('expected_attendees',0)
    result = []
    for index in range(data.count):
        start = values['starts_at'] + timedelta(days=data.interval_days * index)
        end = values['ends_at'] + timedelta(days=data.interval_days * index)
        buffer = timedelta(minutes=data.buffer_minutes)
        collisions = await svc.conflicts(session, actor, start-buffer, end+buffer, values['resource_ids'], values.get('coordinator_id'), drive_id=drive.id,hr_contact_id=values.get('hr_contact_id'))
        planning = await planning_conflicts(session, actor, start-buffer, end+buffer, values['resource_ids'], values.get('coordinator_id'), values['department_ids'])
        if collisions or planning:
            raise HTTPException(409, {'message': f'Occurrence {index + 1} conflicts; nothing was created',
                'conflicts': [svc.raw(row) for row in collisions] + planning})
        row = CalendarEvent(institution_id=actor.institution_id, participants={'expected_attendees':expected_attendees}, **{**values, 'starts_at': start, 'ends_at': end})
        session.add(row)
        await session.flush()
        session.add(CalendarDetail(institution_id=actor.institution_id, event_id=row.id,
            data=DetailInput(expected_version=0, buffer_minutes=data.buffer_minutes, series_id=data.idempotency_key,creation_fingerprint=fingerprint).model_dump(mode='json', exclude={'expected_version'})))
        svc.audit(session, request, actor, 'series.create', row)
        result.append(svc.raw(row))
    await session.commit()
    return {'items': result}


class BatchInput(Strict):
    round_id: UUID
    application_ids: list[UUID] = Field(min_length=1, max_length=200)
    starts_at: datetime
    ends_at: datetime
    buffer_minutes: int = Field(default=5, ge=0, le=60)
    panels: list[dict[str, str]] = Field(min_length=1, max_length=12)
    timezone: str = Field(default='Asia/Kolkata', max_length=80)
    work_start: int = Field(default=9, ge=0, le=23)
    work_end: int = Field(default=18, ge=1, le=24)
    work_days: list[int] = Field(default_factory=lambda: [1,2,3,4,5], max_length=7)

    @model_validator(mode='after')
    def valid(self):
        if len(set(self.application_ids)) != len(self.application_ids):
            raise ValueError('Duplicate candidates')
        if not self.starts_at.tzinfo or not self.ends_at.tzinfo or not timedelta(0) < self.ends_at-self.starts_at <= timedelta(days=14):
            raise ValueError('Choose an ordered scheduling window of up to 14 days')
        if self.work_end <= self.work_start or any(d not in range(1,8) for d in self.work_days):
            raise ValueError('Invalid working hours')
        PreferenceInput(timezone=self.timezone,work_start=self.work_start,work_end=self.work_end,work_days=self.work_days)
        for panel in self.panels:
            if set(panel) - {'interviewer_id', 'resource_id', 'venue', 'meeting_url', 'interviewer_name'}:
                raise ValueError('Unknown panel field')
            if any(len(v) > 500 for v in panel.values()):
                raise ValueError('Panel value too long')
            if not panel.get('interviewer_id') and not panel.get('interviewer_name'):
                raise ValueError('Assign an interviewer to each panel')
        return self


async def execute_batch(data, session, actor, request, fixed=None):
    from ..lifecycle import service as lifecycle
    from ..lifecycle.schemas import ScheduleInput
    from ..student360.placement_models import InterviewRound, JobRole, Application
    round = await svc.get(session, InterviewRound, str(data.round_id), actor)
    role = await svc.get(session, JobRole, round.job_role_id, actor)
    cursors = [data.starts_at for _ in data.panels]
    output, plan = [], []
    for index, application_id in enumerate(data.application_ids):
        application = await svc.get(session, Application, str(application_id), actor)
        found = False
        # Distribute candidates in stable input order; slots are earliest-first
        # across panels, with authoritative lifecycle validation per candidate.
        candidates = sorted(range(len(cursors)), key=lambda i: (cursors[i], i))
        for panel_index in candidates:
            panel = data.panels[panel_index]
            cursor = cursors[panel_index]
            if fixed:
                saved = fixed[index]
                panel_index = saved['panel_index']
                panel = data.panels[panel_index]
                cursor = datetime.fromisoformat(saved['starts_at'])
            while cursor + timedelta(minutes=round.duration_minutes) <= data.ends_at:
                end = cursor + timedelta(minutes=round.duration_minutes)
                local, local_end = cursor.astimezone(ZoneInfo(data.timezone)), end.astimezone(ZoneInfo(data.timezone))
                if local.isoweekday() not in data.work_days or local.hour < data.work_start or local_end.date()!=local.date() or local_end.hour*60+local_end.minute>data.work_end*60:
                    if fixed: raise HTTPException(409, 'Working constraints changed; preview again')
                    cursor += timedelta(minutes=15)
                    continue
                payload = {'round_id': str(data.round_id), 'application_ids': [str(application_id)],
                    'starts_at': cursor.isoformat(), 'resource_ids': [panel['resource_id']] if panel.get('resource_id') else [],
                    **{k:v for k,v in panel.items() if k != 'resource_id' and v}}
                planning = await planning_conflicts(session, actor, cursor-timedelta(minutes=data.buffer_minutes),
                    end+timedelta(minutes=data.buffer_minutes), payload['resource_ids'], panel.get('interviewer_id'), student_ids=[application.student_id])
                if planning:
                    if fixed: raise HTTPException(409, 'Planning constraints changed; preview again')
                    cursor += timedelta(minutes=15)
                    continue
                savepoint = await session.begin_nested()
                try:
                    created = await lifecycle.schedule(session, actor, ScheduleInput.model_validate(payload), request)
                    await savepoint.commit()
                except HTTPException as exc:
                    await savepoint.rollback()
                    # Only temporal collisions may be searched around. Invalid
                    # candidate progression must be reported rather than skipped.
                    message = str(exc.detail).lower()
                    if fixed or exc.status_code != 409 or 'conflict' not in message:
                        raise
                    cursor += timedelta(minutes=15)
                    continue
                output.extend(created)
                for interview in created:
                    session.add(CalendarDetail(institution_id=actor.institution_id,event_id=interview['calendar_event_id'],
                        data=DetailInput(expected_version=0,buffer_minutes=data.buffer_minutes).model_dump(mode='json',exclude={'expected_version'})))
                await session.flush()
                plan.append({'panel_index': panel_index, 'starts_at': cursor.isoformat()})
                cursors[panel_index] = end + timedelta(minutes=data.buffer_minutes)
                found = True
                break
            if found or fixed:
                break
        if not found:
            raise HTTPException(409, f'No valid slot for candidate {index+1}; extend the window or add panels')
    return output, plan, role.drive_id


@router.post('/batch/preview')
async def batch_preview(data: BatchInput, request: Request, actor=Depends(require('companies.write')), session=Depends(db)):
    from ..lifecycle.models import BulkOperation
    from ..student360.placement_models import Application
    import secrets
    await svc.lock_calendar(session, actor)
    versions = {}
    for id in data.application_ids:
        row = await svc.get(session, Application, str(id), actor)
        versions[row.id] = row.record_version or 1
    savepoint = await session.begin_nested()
    try:
        changes, plan, drive_id = await execute_batch(data, session, actor, request)
    finally:
        await savepoint.rollback()
    row = BulkOperation(institution_id=actor.institution_id, actor_id=actor.id, drive_id=drive_id,
        kind='calendar_batch', idempotency_key=secrets.token_hex(16), expires_at=now()+timedelta(minutes=5),
        payload={'input':data.model_dump(mode='json'), 'plan':plan, 'versions':versions}, preview=changes)
    session.add(row)
    await session.flush()
    svc.audit(session, request, actor, 'batch.preview', row)
    await session.commit()
    return svc.raw(row)


@router.post('/batch/{id}/confirm')
async def batch_confirm(id: UUID, request: Request, actor=Depends(require('companies.write')), session=Depends(db)):
    from ..lifecycle.models import BulkOperation
    from ..student360.placement_models import Application
    await svc.lock_calendar(session, actor)
    row = await svc.get(session, BulkOperation, str(id), actor, True)
    if row.actor_id != actor.id or row.kind != 'calendar_batch':
        raise HTTPException(404, 'Batch preview not found')
    if row.status == 'completed':
        return svc.raw(row)
    if utc(row.expires_at) < now():
        raise HTTPException(409, 'Preview expired; preview again')
    for id, version in row.payload['versions'].items():
        app = await svc.get(session, Application, id, actor, True)
        if (app.record_version or 1) != version:
            raise HTTPException(409, 'Candidate changed; preview again')
    changes, _, _ = await execute_batch(BatchInput.model_validate(row.payload['input']), session, actor, request, row.payload['plan'])
    row.status = 'completed'
    row.result = {'items':changes, 'successes':len(changes)}
    svc.audit(session, request, actor, 'batch.confirm', row)
    await session.commit()
    return svc.raw(row)


class IcsInput(Strict):
    drive_id: UUID
    content: str = Field(min_length=20, max_length=1_000_000)


def parse_ics(content):
    """Read bounded concrete VEVENTs. Never silently discard recurrence rules."""
    import re
    lines = re.sub(r'\r?\n[ \t]', '', content).replace('\r\n', '\n').split('\n')
    rows, fields = [], None
    def date_value(name):
        if name not in fields:
            raise ValueError(f'{name} is required')
        params, value = fields[name]
        if params.get('VALUE') == 'DATE' or len(value) == 8:
            return datetime.strptime(value, '%Y%m%d').replace(tzinfo=timezone.utc)
        if value.endswith('Z'):
            return datetime.strptime(value, '%Y%m%dT%H%M%SZ').replace(tzinfo=timezone.utc)
        if 'TZID' not in params:
            raise ValueError('Floating event times are unsupported; include UTC or an IANA TZID')
        zone = ZoneInfo(params['TZID'].strip('"'))
        return datetime.strptime(value, '%Y%m%dT%H%M%S').replace(tzinfo=zone).astimezone(timezone.utc)
    for line in lines:
        if line == 'BEGIN:VEVENT':
            if fields is not None: raise ValueError('Nested events are invalid')
            fields = {}
        elif line == 'END:VEVENT':
            if fields is None: raise ValueError('Unexpected event end')
            if any(key in fields for key in ['RRULE', 'RDATE', 'EXDATE', 'RECURRENCE-ID']):
                raise ValueError('Expand recurring events in the source calendar before import')
            start, end = date_value('DTSTART'), date_value('DTEND')
            title = fields.get('SUMMARY', ({}, 'Imported activity'))[1]
            title = title.replace('\\n', ' ').replace('\\N', ' ').replace('\\,', ',').replace('\\;', ';').replace('\\\\', '\\')
            if not 3 <= len(title) <= 200 or end <= start:
                raise ValueError('Event needs a 3–200 character title and ordered start/end')
            uid = fields.get('UID', ({}, ''))[1]
            if not uid: raise ValueError('Every event needs a UID for duplicate protection')
            rows.append({'title': title, 'starts_at': start, 'ends_at': end, 'uid': uid})
            if len(rows) > 200: raise ValueError('Import up to 200 events')
            fields = None
        elif fields is not None and ':' in line:
            key, value = line.split(':', 1)
            parts = key.split(';')
            name = parts[0].upper()
            if name in {'BEGIN', 'END'}: continue
            fields[name] = ({p.split('=', 1)[0].upper(): p.split('=', 1)[1] for p in parts[1:] if '=' in p}, value)
    if fields is not None or not rows:
        raise ValueError('Choose a complete ICS file with concrete events')
    if len({r['uid'] for r in rows}) != len(rows):
        raise ValueError('Duplicate event UIDs')
    return rows


@router.post('/ics/preview')
async def ics_preview(data: IcsInput, actor=Depends(require('companies.write')), session=Depends(db)):
    await svc.get(session, Drive, str(data.drive_id), actor)
    try:
        rows = parse_ics(data.content)
    except (ValueError, ZoneInfoNotFoundError) as exc:
        raise HTTPException(422, str(exc))
    return {'items': rows, 'notifications_sent': False}


@router.post('/ics/commit', status_code=201)
async def ics_commit(data: IcsInput, request: Request, actor=Depends(require('companies.write')), session=Depends(db)):
    import hashlib
    await svc.lock_calendar(session, actor)
    drive = await svc.get(session, Drive, str(data.drive_id), actor)
    await svc.validate_event(session, actor, {}, drive)
    try:
        imported = parse_ics(data.content)
    except (ValueError, ZoneInfoNotFoundError) as exc:
        raise HTTPException(422, str(exc))
    output = []
    for item in imported:
        key = 'ics-' + hashlib.sha256((drive.id + ':' + item['uid']).encode()).hexdigest()
        old = await session.scalar(select(CalendarDetail).where(CalendarDetail.institution_id == actor.institution_id,
            CalendarDetail.data['series_id'].as_string() == key))
        if old:
            event = await svc.get(session, CalendarEvent, old.event_id, actor)
            if utc(event.starts_at) != utc(item['starts_at']) or utc(event.ends_at) != utc(item['ends_at']) or event.title != item['title']:
                raise HTTPException(409, 'An imported UID changed; reschedule its existing event explicitly')
            output.append(svc.raw(event))
            continue
        conflicts = await planning_conflicts(session, actor, item['starts_at'], item['ends_at'], [])
        conflicts += [svc.raw(row) for row in await svc.conflicts(session, actor, item['starts_at'], item['ends_at'], [], drive_id=drive.id)]
        if conflicts:
            raise HTTPException(409, {'message': 'Import conflicts; no new events were committed', 'conflicts': conflicts})
        event = CalendarEvent(institution_id=actor.institution_id, drive_id=drive.id, title=item['title'],
            starts_at=item['starts_at'], ends_at=item['ends_at'], event_type='company_visit', resource_ids=[], department_ids=[])
        session.add(event)
        await session.flush()
        session.add(CalendarDetail(institution_id=actor.institution_id, event_id=event.id,
            data=DetailInput(expected_version=0, series_id=key).model_dump(mode='json', exclude={'expected_version'})))
        svc.audit(session, request, actor, 'ics.import', event)
        output.append(svc.raw(event))
    await session.commit()
    return {'items': output, 'notifications_sent': False}


class BookingInput(SlotInput):
    title: str = Field(min_length=3, max_length=200)
    expires_hours: int = Field(default=24, ge=1, le=168)


@router.post('/bookings', status_code=201)
async def create_booking(data: BookingInput, request: Request, actor=Depends(require('companies.write')), session=Depends(db)):
    import hashlib, secrets
    result = await slots(SlotInput.model_validate(data.model_dump(exclude={'title', 'expires_hours'})), actor, session)
    if not result['items']:
        raise HTTPException(409, 'No available slots for this booking window')
    token = secrets.token_urlsafe(32)
    row = CalendarBooking(institution_id=actor.institution_id, actor_id=actor.id,
        token_hash=hashlib.sha256(token.encode()).hexdigest(), data={
            'title': data.title, 'drive_id': str(data.drive_id), 'timezone': data.timezone,
            'resource_ids': [str(v) for v in data.resource_ids],
            'coordinator_id': str(data.coordinator_id) if data.coordinator_id else None,
            'buffer_minutes':data.buffer_minutes,
            'slots': svc.jsonable(result['items'][:10]),
            'expires_at':(now()+timedelta(hours=data.expires_hours)).isoformat()})
    session.add(row)
    await session.flush()
    svc.audit(session, request, actor, 'booking.create', row)
    await session.commit()
    return {'id':row.id, 'path':'/public/calendar/'+token, 'expires_at':row.data['expires_at'], 'notifications_sent':False}


async def booking_by_token(session, token):
    import hashlib
    if not 30 <= len(token) <= 100: raise HTTPException(404, 'Booking not found')
    row = await session.scalar(select(CalendarBooking).where(CalendarBooking.token_hash == hashlib.sha256(token.encode()).hexdigest()))
    if not row: raise HTTPException(404, 'Booking not found')
    if datetime.fromisoformat(row.data['expires_at']) <= now():
        raise HTTPException(410, 'Booking link expired; ask the placement office for a new link')
    return row


@router.get('/booking/public/{token}')
async def public_booking(token: str, session=Depends(db)):
    row = await booking_by_token(session, token)
    # A bearer link exposes only its invitation, never the institution calendar.
    return {'title':row.data['title'], 'timezone':row.data['timezone'], 'status':row.status,
            'slots':row.data['slots'], 'expires_at':row.data['expires_at']}


class BookingResponse(Strict):
    response: Literal['accepted', 'declined', 'tentative']
    slot: int = Field(default=0, ge=0, le=9)
    name: str = Field(min_length=2, max_length=150)


@router.post('/booking/public/{token}')
async def respond_booking(token: str, data: BookingResponse, request: Request, session=Depends(db)):
    from types import SimpleNamespace
    from ..models import User
    row = await booking_by_token(session, token)
    actor = await session.get(User, row.actor_id)
    if not actor or not actor.active or actor.institution_id != row.institution_id:
        raise HTTPException(410, 'Booking organizer is unavailable')
    from ..security import permissions
    if 'companies.write' not in await permissions(session,actor):
        raise HTTPException(410,'Booking organizer can no longer schedule activities')
    await svc.lock_calendar(session, actor)
    await session.refresh(row)
    if row.status in {'accepted','declined'}:
        raise HTTPException(409, 'This invitation was already answered')
    if data.slot >= len(row.data['slots']):
        raise HTTPException(422, 'Choose an offered slot')
    if data.response == 'accepted':
        choice = row.data['slots'][data.slot]
        start, end = datetime.fromisoformat(choice['starts_at']), datetime.fromisoformat(choice['ends_at'])
        if start <= now(): raise HTTPException(409, 'This slot has passed; ask for a new invitation')
        drive = await svc.get(session, Drive, row.data['drive_id'], actor)
        await svc.validate_event(session, actor, row.data, drive)
        buffer = timedelta(minutes=row.data.get('buffer_minutes', 0))
        collisions = await svc.conflicts(session, actor, start-buffer, end+buffer, row.data['resource_ids'], row.data['coordinator_id'], drive_id=drive.id)
        planning = await planning_conflicts(session, actor, start-buffer, end+buffer, row.data['resource_ids'], row.data['coordinator_id'])
        if collisions or planning: raise HTTPException(409, 'This slot is no longer available; choose another offered slot')
        event = CalendarEvent(institution_id=row.institution_id, drive_id=drive.id, title=row.data['title'],
            starts_at=start, ends_at=end, resource_ids=row.data['resource_ids'], department_ids=[],
            coordinator_id=row.data['coordinator_id'], event_type='company_visit')
        session.add(event)
        await session.flush()
        session.add(CalendarDetail(institution_id=row.institution_id,event_id=event.id,
            data=DetailInput(expected_version=0,buffer_minutes=row.data.get('buffer_minutes',0),rsvp={data.name:'accepted'}).model_dump(mode='json',exclude={'expected_version'})))
        row.data = {**row.data, 'event_id':event.id, 'selected_slot':data.slot}
    row.status = data.response
    row.record_version += 1
    svc.audit(session, request, actor, 'booking.response', row, {'response':data.response})
    await session.commit()
    return {'status':row.status, 'notifications_sent':False}
