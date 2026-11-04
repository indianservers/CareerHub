"""Durable, encrypted account-recovery outbox using the authentication account."""
import asyncio,logging
from datetime import timedelta
from sqlalchemy import select
from .core import settings,Session
from .models import PasswordReset,User,now

async def process(session,limit=10):
    config=settings()
    stale=(await session.scalars(select(PasswordReset).where(PasswordReset.delivery_status=='submitting',PasswordReset.updated_at<now()-timedelta(minutes=5)).with_for_update(skip_locked=True))).all()
    for row in stale:row.delivery_status='reconciliation_required'
    expired=(await session.scalars(select(PasswordReset).where(PasswordReset.encrypted_token.is_not(None),(PasswordReset.expires<=now())|(PasswordReset.used.is_(True))).limit(100).with_for_update(skip_locked=True))).all()
    for row in expired:row.encrypted_token=None;row.delivery_status='expired' if not row.used else 'invalidated'
    await session.commit()
    if not (config.recovery_email_enabled and config.external_delivery_enabled and config.smtp_host):return 0
    from .mfa import cipher
    from .communications.providers import SMTPAdapter
    count=0
    for _ in range(limit):
        row=await session.scalar(select(PasswordReset).where(PasswordReset.delivery_status=='queued',PasswordReset.used.is_(False),PasswordReset.expires>now()).order_by(PasswordReset.created_at).limit(1).with_for_update(skip_locked=True))
        if not row:break
        user=await session.get(User,row.user_id,populate_existing=True)
        if not user or not user.active:
            row.delivery_status='suppressed';row.encrypted_token=None;await session.commit();continue
        try:token=cipher().decrypt(row.encrypted_token.encode()).decode()
        except Exception:
            row.delivery_status='configuration_error';await session.commit();continue
        row.delivery_status='submitting';row.delivery_attempts+=1
        await session.commit()
        try:
            result=await SMTPAdapter().send(user.email,'CampusHub password reset','Your password reset token is '+token+' . It expires in 30 minutes. If you did not request this, ignore this message.',delivery_id=row.id)
            row.delivery_status='submitted';row.provider_id=result['provider_id'];row.encrypted_token=None
        except Exception:
            row.delivery_status='reconciliation_required'
        await session.commit();count+=1
    return count

async def run():
    if settings().auth_database_url:
        from .database_security import factory
        sessions=factory(settings().auth_database_url)
    else:sessions=Session
    while True:
        try:
            async with sessions() as session:
                await process(session)
                from .onboarding import process_delivery
                await process_delivery(session)
                from .pool.delivery import process as process_candidate_verification
                await process_candidate_verification(session)
        except asyncio.CancelledError:raise
        except Exception:logging.getLogger('placement.security').error('Account recovery outbox iteration failed; no secret content logged')
        await asyncio.sleep(2)
