"""Commit file associations only after the business transaction succeeds."""
import logging
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import inspect


class BusinessSession(AsyncSession):
    async def commit(self):
        candidates = [row for row in list(self.new) + list(self.dirty) if row.__class__.__module__ != 'backend.app.storage.models']
        await self.flush()
        bindings = list(self.info.get('storage_bindings', []))
        for row in candidates:
            for column in row.__table__.columns:
                if column.key not in {'storage_key','file_key','logo_reference','profile_photo_reference'}: continue
                value = inspect(row).dict.get(column.key)
                if isinstance(value, str) and value.startswith('cf:'):
                    bindings.append((value[3:], None, row.__tablename__, str(row.id), getattr(row, 'uploaded_by', None), getattr(row, 'institution_id', None)))
        await super().commit()
        self.info.pop('storage_bindings', None)
        if bindings:
            from .service import finalize
            try:
                await finalize(bindings)
            except Exception:
                # The business commit already succeeded. Never report rollback or
                # delete its file. Uploaded metadata remains durable/reconcilable.
                logging.getLogger('placement.storage').error('File association finalization deferred')

    async def rollback(self):
        self.info.pop('storage_bindings', None)
        await super().rollback()
