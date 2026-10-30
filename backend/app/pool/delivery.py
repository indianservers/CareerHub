"""Durable verification mail. Ambiguous deliveries require reconciliation."""
from sqlalchemy import select, update, delete
from datetime import timedelta
from ..core import settings
from ..models import now
from .models import Verification, ExternalCandidate, CandidateSession


async def process(session):
    await session.execute(update(Verification).where(Verification.expires <= now()).values(encrypted_token=None, delivery_status='expired'))
    await session.execute(update(Verification).where(Verification.delivery_status == 'submitting', Verification.updated_at < now() - timedelta(minutes=5)).values(delivery_status='reconciliation_required'))
    await session.execute(delete(CandidateSession).where(CandidateSession.expires <= now()))
    await session.commit()
    config = settings()
    if not (config.external_delivery_enabled and config.smtp_host and config.mfa_encryption_key):
        return
    from ..mfa import cipher
    from ..communications.providers import SMTPAdapter
    for _ in range(10):
        row = await session.scalar(select(Verification).where(Verification.delivery_status == 'queued', Verification.used.is_(False), Verification.expires > now()).order_by(Verification.created_at).limit(1).with_for_update(skip_locked=True))
        if not row:
            break
        candidate = await session.get(ExternalCandidate, row.candidate_id)
        token = cipher().decrypt(row.encrypted_token.encode()).decode()
        row.delivery_status = 'submitting'
        await session.commit()
        try:
            await SMTPAdapter().send(candidate.email, 'Career Hub candidate verification',
                'Enter this verification code on the registration page: ' + token +
                '\nIt expires in 30 minutes. Ignore this message if you did not request it.', delivery_id=row.id)
            row.delivery_status = 'submitted'
            row.encrypted_token = None
        except Exception:
            row.delivery_status = 'reconciliation_required'
        await session.commit()
