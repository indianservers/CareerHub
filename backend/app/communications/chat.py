"""Private portal conversations. Auth gateway checks tenant AND membership on every access.

WhatsApp handoffs are external actions; portal messages never claim WhatsApp delivery.
"""
import hashlib
import json
from datetime import datetime, timezone
from typing import Literal
from uuid import UUID

from fastapi import APIRouter, Depends, File, HTTPException, Query, Request, UploadFile
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import DateTime, ForeignKey, Index, String, Text, UniqueConstraint, func, or_, select
from sqlalchemy.orm import Mapped, mapped_column

from ..core import Base, db, settings
from ..models import Institution, Scoped, User, UserRole, RolePermission, Permission, now
from ..security import current, permissions
from ..operations import service as ops
from ..operations.models import HR
from ..storage import service as files
from . import service as messaging

router = APIRouter(prefix='/api/auth/messaging', tags=['Placement conversations'])


class Conversation(Scoped, Base):
    __tablename__ = 'communication_conversations'
    title: Mapped[str] = mapped_column(String(160))
    kind: Mapped[str] = mapped_column(String(20))
    created_by: Mapped[str] = mapped_column(ForeignKey('users.id'))
    contact_id: Mapped[str | None] = mapped_column(ForeignKey('company_hr_contacts.id'))


class Member(Scoped, Base):
    __tablename__ = 'communication_members'
    conversation_id: Mapped[str] = mapped_column(ForeignKey('communication_conversations.id'), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey('users.id'), index=True)
    last_read_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    __table_args__ = (UniqueConstraint('conversation_id', 'user_id'),)


class ChatMessage(Scoped, Base):
    __tablename__ = 'communication_chat_messages'
    conversation_id: Mapped[str] = mapped_column(ForeignKey('communication_conversations.id'), index=True)
    sender_id: Mapped[str] = mapped_column(ForeignKey('users.id'))
    body: Mapped[str] = mapped_column(Text)
    status: Mapped[str] = mapped_column(String(20), default='available')
    scheduled_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    published_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    request_key: Mapped[str] = mapped_column(String(100))
    fingerprint: Mapped[str] = mapped_column(String(64))
    __table_args__ = (UniqueConstraint('conversation_id', 'sender_id', 'request_key'),
                     Index('ix_chat_due', 'status', 'scheduled_at'))


class ChatAttachment(Scoped, Base):
    __tablename__ = 'communication_chat_attachments'
    conversation_id: Mapped[str] = mapped_column(ForeignKey('communication_conversations.id'), index=True)
    message_id: Mapped[str | None] = mapped_column(ForeignKey('communication_chat_messages.id'), index=True)
    uploaded_by: Mapped[str] = mapped_column(ForeignKey('users.id'))
    storage_key: Mapped[str] = mapped_column(String(100))
    filename: Mapped[str] = mapped_column(String(255))
    media_type: Mapped[str] = mapped_column(String(150))
    size_bytes: Mapped[int]


TABLES = (Conversation, Member, ChatMessage, ChatAttachment)


class Strict(BaseModel):
    model_config = ConfigDict(extra='forbid')


class NewConversation(Strict):
    title: str = Field(min_length=1, max_length=160)
    kind: Literal['student', 'tpo', 'hr', 'broadcast']
    user_ids: list[UUID] = Field(default_factory=list, max_length=200)
    contact_id: UUID | None = None

    @field_validator('title')
    @classmethod
    def title_not_blank(cls, value):
        if not value.strip():
            raise ValueError('Enter a conversation title')
        return value.strip()


class NewMessage(Strict):
    body: str = Field(default='', max_length=10000)
    attachment_ids: list[UUID] = Field(default_factory=list, max_length=5)
    scheduled_at: datetime | None = None
    request_key: str = Field(min_length=8, max_length=100)


async def staff(session, actor):
    return 'companies.read' in await permissions(session, actor)


async def participant(actor=Depends(current), session=Depends(db)):
    allowed = await permissions(session, actor)
    if not allowed.intersection({'companies.read', 'self.read'}):
        raise HTTPException(403, 'Placement messaging access required')
    return actor


def staff_ids(institution):
    return select(User.id).join(UserRole, UserRole.user_id == User.id).join(
        RolePermission, RolePermission.role_id == UserRole.role_id).join(
        Permission, Permission.id == RolePermission.permission_id).where(
        User.institution_id == institution, User.active.is_(True), Permission.name == 'companies.read')


async def access(session, actor, identifier, lock=False):
    query = select(Conversation, Member).join(Member, Member.conversation_id == Conversation.id).where(
        Conversation.id == str(identifier), Conversation.institution_id == actor.institution_id,
        Member.institution_id == actor.institution_id, Member.user_id == actor.id)
    if lock:
        query = query.with_for_update()
    result = (await session.execute(query)).first()
    if not result:
        raise HTTPException(404, 'Conversation unavailable')
    if result[0].kind in {'student', 'broadcast'} and await staff(session, actor) and not await messaging.names_visible(session, actor):
        raise HTTPException(403, 'Student confidentiality policy restricts this conversation')
    if result[0].kind == 'hr' and not await staff(session, actor):
        raise HTTPException(403, 'Recruiter conversations are available to placement staff')
    return result


@router.get('/directory')
async def directory(q: str = Query('', max_length=100), actor=Depends(participant), session=Depends(db)):
    is_staff = await staff(session, actor)
    query = select(User).where(User.institution_id == actor.institution_id, User.active.is_(True), User.id != actor.id)
    if not is_staff or not await messaging.names_visible(session, actor):
        query = query.where(User.id.in_(staff_ids(actor.institution_id)))
    if q.strip():
        query = query.where(User.name.ilike('%' + q.strip().replace('%', '').replace('_', '') + '%'))
    users = (await session.scalars(query.order_by(User.name, User.id).limit(100))).all()
    tpo = set((await session.scalars(staff_ids(actor.institution_id))).all())
    contacts = []
    if is_staff:
        query = select(HR).where(HR.institution_id == actor.institution_id, HR.archived_at.is_(None))
        if q.strip():
            query = query.where(HR.full_name.ilike('%' + q.strip().replace('%', '').replace('_', '') + '%'))
        contacts = (await session.scalars(query.order_by(HR.full_name, HR.id).limit(100))).all()
    return {'users': [{'id': u.id, 'name': u.name, 'kind': 'tpo' if u.id in tpo else 'student'} for u in users],
            'contacts': [{'id': r.id, 'name': r.full_name or (r.data or {}).get('name') or 'HR contact',
                          'designation': r.designation, 'whatsapp_number': r.whatsapp_number or ''} for r in contacts],
            'limit': 100}


@router.post('/conversations', status_code=201)
async def create_conversation(data: NewConversation, request: Request, actor=Depends(participant), session=Depends(db)):
    is_staff = await staff(session, actor)
    if not (await permissions(session, actor)).intersection({'companies.write', 'self.write'}):
        raise HTTPException(403, 'Messaging write permission required')
    if is_staff and 'companies.write' not in await permissions(session, actor):
        raise HTTPException(403, 'Placement communication write permission required')
    ids = {str(i) for i in data.user_ids} - {actor.id}
    selected = set((await session.scalars(select(User.id).where(User.institution_id == actor.institution_id,
        User.active.is_(True), User.id.in_(ids)))).all()) if ids else set()
    if ids != selected:
        raise HTTPException(404, 'A selected account is unavailable')
    tpo = set((await session.scalars(staff_ids(actor.institution_id))).all())
    if not is_staff and (data.kind != 'student' or len(ids) != 1 or not ids.issubset(tpo) or data.contact_id):
        raise HTTPException(403, 'Students may start a conversation with one placement staff member')
    if is_staff and not ids.issubset(tpo) and not await messaging.names_visible(session, actor):
        raise HTTPException(403, 'Student confidentiality policy restricts this conversation')
    if data.kind == 'tpo' and not ids.issubset(tpo):
        raise HTTPException(422, 'Select placement staff for a TPO conversation')
    if data.kind == 'hr':
        if not data.contact_id or not ids.issubset(tpo):
            raise HTTPException(422, 'Recruiter conversations need a contact and may include only placement staff')
        contact = await session.scalar(select(HR).where(HR.id == str(data.contact_id),
            HR.institution_id == actor.institution_id, HR.archived_at.is_(None)))
        if not contact:
            raise HTTPException(404, 'Recruiter contact unavailable')
    elif data.contact_id:
        raise HTTPException(422, 'Contacts can only be linked to recruiter conversations')
    elif not ids:
        raise HTTPException(422, 'Select at least one recipient')
    row = Conversation(institution_id=actor.institution_id, title=data.title, kind=data.kind,
        created_by=actor.id, contact_id=str(data.contact_id) if data.contact_id else None)
    session.add(row)
    await session.flush()
    for identifier in ids | {actor.id}:
        session.add(Member(institution_id=actor.institution_id, conversation_id=row.id, user_id=identifier))
    ops.audit(session, request, actor, 'communication.conversation_create', row, {'kind': row.kind, 'members': len(ids) + 1})
    await session.commit()
    return {'id': row.id}


@router.get('/conversations')
async def conversations(actor=Depends(participant), session=Depends(db)):
    rows = (await session.execute(select(Conversation, Member).join(Member, Member.conversation_id == Conversation.id).where(
        Conversation.institution_id == actor.institution_id, Member.user_id == actor.id,
        Member.institution_id == actor.institution_id).order_by(Conversation.updated_at.desc(), Conversation.id).limit(200))).all()
    ids = [row.id for row, _ in rows]
    latest_query = select(ChatMessage.conversation_id, ChatMessage.body, ChatMessage.published_at,
        func.row_number().over(partition_by=ChatMessage.conversation_id,
            order_by=[ChatMessage.published_at.desc(), ChatMessage.id.desc()]).label('rank')).where(
        ChatMessage.institution_id == actor.institution_id, ChatMessage.conversation_id.in_(ids),
        ChatMessage.status == 'available').subquery()
    latest = {r.conversation_id: r for r in (await session.execute(select(latest_query).where(latest_query.c.rank == 1))).all()}
    unread = dict((await session.execute(select(ChatMessage.conversation_id, func.count(ChatMessage.id)).join(
        Member, Member.conversation_id == ChatMessage.conversation_id).where(
        Member.user_id == actor.id, Member.institution_id == actor.institution_id,
        ChatMessage.institution_id == actor.institution_id, ChatMessage.conversation_id.in_(ids),
        ChatMessage.status == 'available', ChatMessage.sender_id != actor.id,
        or_(Member.last_read_at.is_(None), ChatMessage.published_at > Member.last_read_at)
    ).group_by(ChatMessage.conversation_id))).all())
    counts = dict((await session.execute(select(Member.conversation_id, func.count(Member.id)).where(
        Member.institution_id == actor.institution_id, Member.conversation_id.in_(ids)).group_by(Member.conversation_id))).all())
    result = []
    is_staff = await staff(session, actor)
    names_visible = not is_staff or await messaging.names_visible(session, actor)
    for row, member in rows:
        if row.kind in {'student', 'broadcast'} and not names_visible or row.kind == 'hr' and not is_staff:
            continue
        last = latest.get(row.id)
        result.append({'id': row.id, 'title': row.title, 'kind': row.kind, 'member_count': counts.get(row.id, 0),
            'unread': unread.get(row.id, 0), 'preview': last.body[:120] if last else 'Start the conversation',
            'updated_at': last.published_at if last else row.created_at})
    return {'items': result, 'limit': 200}


@router.get('/conversations/{identifier}')
async def conversation(identifier: UUID, before: UUID | None = None, actor=Depends(participant), session=Depends(db)):
    row, own = await access(session, actor, identifier)
    members = (await session.execute(select(Member, User.name).join(User, User.id == Member.user_id).where(
        Member.conversation_id == row.id, Member.institution_id == actor.institution_id))).all()
    query = select(ChatMessage).where(ChatMessage.conversation_id == row.id, ChatMessage.institution_id == actor.institution_id,
        or_(ChatMessage.status == 'available', ChatMessage.sender_id == actor.id))
    order_at = func.coalesce(ChatMessage.published_at, ChatMessage.created_at)
    if before:
        cursor = await session.scalar(query.where(ChatMessage.id == str(before)))
        if not cursor:
            raise HTTPException(404, 'Message cursor unavailable')
        cursor_at = cursor.published_at or cursor.created_at
        query = query.where(or_(order_at < cursor_at,
            (order_at == cursor_at) & (ChatMessage.id < cursor.id)))
    messages = (await session.scalars(query.order_by(order_at.desc(), ChatMessage.id.desc()).limit(51))).all()
    page = messages[:50]
    attachments = (await session.scalars(select(ChatAttachment).where(ChatAttachment.institution_id == actor.institution_id,
        ChatAttachment.message_id.in_([m.id for m in page])))).all() if page else []
    names = {member.user_id: name for member, name in members}
    visible_members = members
    if row.kind == 'broadcast' and not await staff(session, actor):
        tpo = set((await session.scalars(staff_ids(actor.institution_id))).all())
        visible_members = [(m, name) for m, name in members if m.user_id == actor.id or m.user_id in tpo]
    contact = await session.get(HR, row.contact_id) if row.contact_id else None
    return {'id': row.id, 'title': row.title, 'kind': row.kind,
        'contact': {'name': contact.full_name, 'whatsapp_number': contact.whatsapp_number or ''} if contact else None,
        'member_count': len(members),
        'members': [{'id': m.user_id, 'name': name, 'last_read_at': m.last_read_at} for m, name in visible_members],
        'can_send': bool((await permissions(session, actor)).intersection({'companies.write', 'self.write'})) and (row.kind != 'broadcast' or await staff(session, actor)),
        'next_before': page[-1].id if len(messages) > 50 else None,
        'messages': [{'id': m.id, 'sender_id': m.sender_id, 'sender_name': names.get(m.sender_id, 'Former member'),
            'body': m.body, 'status': m.status, 'created_at': m.created_at, 'published_at': m.published_at,
            'scheduled_at': m.scheduled_at, 'read_count': sum(1 for member, _ in members if member.user_id != m.sender_id and member.last_read_at and m.published_at and member.last_read_at.replace(tzinfo=timezone.utc) >= m.published_at.replace(tzinfo=timezone.utc)),
            'attachments': [{'id': a.id, 'filename': a.filename, 'size_bytes': a.size_bytes} for a in attachments if a.message_id == m.id]}
            for m in reversed(page)]}


@router.post('/conversations/{identifier}/messages', status_code=201)
async def send(identifier: UUID, data: NewMessage, request: Request, actor=Depends(participant), session=Depends(db)):
    row, _ = await access(session, actor, identifier, True)
    allowed = await permissions(session, actor)
    if not allowed.intersection({'companies.write', 'self.write'}) or await staff(session, actor) and 'companies.write' not in allowed or row.kind == 'broadcast' and not await staff(session, actor):
        raise HTTPException(403, 'You cannot post to this conversation')
    if not data.body.strip() and not data.attachment_ids:
        raise HTTPException(422, 'Enter a message or add an attachment')
    fingerprint = hashlib.sha256(json.dumps(data.model_dump(mode='json'), sort_keys=True).encode()).hexdigest()
    existing = await session.scalar(select(ChatMessage).where(ChatMessage.conversation_id == row.id,
        ChatMessage.sender_id == actor.id, ChatMessage.request_key == data.request_key))
    if existing:
        if existing.fingerprint != fingerprint:
            raise HTTPException(409, 'Request key already used for different content')
        return {'id': existing.id, 'status': existing.status}
    if data.scheduled_at and (data.scheduled_at.tzinfo is None or data.scheduled_at <= now()):
        raise HTTPException(422, 'Schedule a future time including its timezone')
    attachments = (await session.scalars(select(ChatAttachment).where(ChatAttachment.id.in_([str(i) for i in data.attachment_ids]),
        ChatAttachment.institution_id == actor.institution_id, ChatAttachment.conversation_id == row.id,
        ChatAttachment.uploaded_by == actor.id, ChatAttachment.message_id.is_(None)).with_for_update())).all() if data.attachment_ids else []
    if len(attachments) != len(set(data.attachment_ids)):
        raise HTTPException(404, 'An attachment is unavailable or already used')
    message = ChatMessage(institution_id=actor.institution_id, conversation_id=row.id, sender_id=actor.id,
        body=data.body.strip(), scheduled_at=data.scheduled_at, status='scheduled' if data.scheduled_at else 'available',
        published_at=None if data.scheduled_at else now(), request_key=data.request_key, fingerprint=fingerprint)
    session.add(message)
    await session.flush()
    for attachment in attachments:
        attachment.message_id = message.id
    if not data.scheduled_at:
        row.updated_at = now()
    ops.audit(session, request, actor, 'communication.chat_schedule' if data.scheduled_at else 'communication.chat_send', message,
        {'conversation_id': row.id, 'attachment_count': len(attachments)})
    await session.commit()
    return {'id': message.id, 'status': message.status}


class ReadThrough(Strict):
    message_id: UUID


@router.post('/conversations/{identifier}/read')
async def mark_read(identifier: UUID, data: ReadThrough, actor=Depends(participant), session=Depends(db)):
    _, member = await access(session, actor, identifier, True)
    message = await session.scalar(select(ChatMessage).where(ChatMessage.id == str(data.message_id),
        ChatMessage.conversation_id == str(identifier), ChatMessage.institution_id == actor.institution_id,
        ChatMessage.status == 'available'))
    if not message:
        raise HTTPException(404, 'Message unavailable')
    if not member.last_read_at or message.published_at.replace(tzinfo=timezone.utc) > member.last_read_at.replace(tzinfo=timezone.utc):
        member.last_read_at = message.published_at
    await session.commit()
    return {'read': True}


@router.post('/conversations/{identifier}/messages/{message_id}/cancel')
async def cancel(identifier: UUID, message_id: UUID, request: Request, actor=Depends(participant), session=Depends(db)):
    await access(session, actor, identifier)
    message = await session.scalar(select(ChatMessage).where(ChatMessage.id == str(message_id),
        ChatMessage.conversation_id == str(identifier), ChatMessage.institution_id == actor.institution_id,
        ChatMessage.sender_id == actor.id).with_for_update())
    if not message:
        raise HTTPException(404, 'Message unavailable')
    if message.status != 'scheduled':
        raise HTTPException(409, 'Only scheduled messages can be cancelled')
    message.status = 'cancelled'
    ops.audit(session, request, actor, 'communication.chat_cancel', message)
    await session.commit()
    return {'status': message.status}


@router.post('/conversations/{identifier}/attachments', status_code=201)
async def upload(identifier: UUID, file: UploadFile = File(...), actor=Depends(participant), session=Depends(db)):
    row, _ = await access(session, actor, identifier)
    if row.kind == 'broadcast' and not await staff(session, actor):
        raise HTTPException(403, 'Only placement staff can attach files to broadcasts')
    if not (await permissions(session, actor)).intersection({'companies.write', 'self.write'}):
        raise HTTPException(403, 'Messaging write permission required')
    content = await file.read(min(settings().storage_max_file_bytes, 10 * 1024 * 1024) + 1)
    if not content or len(content) > min(settings().storage_max_file_bytes, 10 * 1024 * 1024):
        raise HTTPException(413, 'Choose a non-empty file up to 10 MB')
    from pathlib import Path
    filename = Path((file.filename or 'attachment').replace('\\', '/')).name[:255].replace('\r', '').replace('\n', '')
    mime = {'pdf': 'application/pdf', 'png': 'image/png', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg',
            'txt': 'text/plain'}.get(filename.rsplit('.', 1)[-1].lower())
    if not mime:
        raise HTTPException(422, 'Choose a PDF, PNG, JPG or text file')
    if mime == 'image/png' and not content.startswith(b'\x89PNG\r\n\x1a\n') or mime == 'image/jpeg' and not content.startswith(b'\xff\xd8\xff'):
        raise HTTPException(422, 'File content does not match its type')
    key = await files.put(content, actor.institution_id, filename, mime, module='communications',
        record_type='conversation', record_id=row.id, uploaded_by=actor.id)
    attachment = ChatAttachment(institution_id=actor.institution_id, conversation_id=row.id,
        uploaded_by=actor.id, storage_key=key, filename=filename, media_type=mime, size_bytes=len(content))
    session.add(attachment)
    await session.commit()
    return {'id': attachment.id, 'filename': filename, 'size_bytes': len(content)}


@router.get('/conversations/{identifier}/attachments/{attachment_id}')
async def download(identifier: UUID, attachment_id: UUID, actor=Depends(participant), session=Depends(db)):
    await access(session, actor, identifier)
    attachment = await session.scalar(select(ChatAttachment).where(ChatAttachment.id == str(attachment_id),
        ChatAttachment.conversation_id == str(identifier), ChatAttachment.institution_id == actor.institution_id))
    if not attachment:
        raise HTTPException(404, 'Attachment unavailable')
    message = await session.get(ChatMessage, attachment.message_id) if attachment.message_id else None
    if attachment.uploaded_by != actor.id and (not message or message.status != 'available'):
        raise HTTPException(404, 'Attachment unavailable')
    from fastapi.responses import Response
    from urllib.parse import quote
    return Response(await files.read(attachment.storage_key, actor.institution_id), media_type=attachment.media_type,
        headers={'Content-Disposition': "attachment; filename*=UTF-8''" + quote(attachment.filename, safe=''),
                 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff'})


async def publish_due(session, limit=100):
    """Publish once under row locks; suppressed tenants/senders never release reminders."""
    rows = (await session.scalars(select(ChatMessage).where(ChatMessage.status == 'scheduled',
        ChatMessage.scheduled_at <= now()).order_by(ChatMessage.scheduled_at).limit(limit).with_for_update(skip_locked=True))).all()
    for message in rows:
        institution = await session.get(Institution, message.institution_id)
        sender = await session.get(User, message.sender_id)
        member = await session.scalar(select(Member.id).where(Member.conversation_id == message.conversation_id,
            Member.user_id == message.sender_id, Member.institution_id == message.institution_id))
        if not institution or institution.status != 'active' or not sender or not sender.active or not member:
            message.status = 'blocked'
            continue
        conversation = await session.get(Conversation, message.conversation_id)
        allowed = await permissions(session, sender)
        if not allowed.intersection({'companies.write', 'self.write'}) or conversation.kind in {'hr', 'broadcast', 'tpo'} and 'companies.write' not in allowed:
            message.status = 'blocked'
            continue
        message.status = 'available'
        message.published_at = now()
        conversation.updated_at = message.published_at
    await session.commit()
    return len(rows)
