"""Explicitly grant platform management to an existing, trusted account.

Run from a protected terminal using migration credentials. College APIs cannot
grant this permission. No automatic elevation of existing college officers.
"""
import argparse
import asyncio
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from sqlalchemy import select
from backend.app.core import Session, settings
from backend.app.database_security import factory
from backend.app.models import Permission, Role, RolePermission, User, UserRole


async def run(email):
    sessions = factory(settings().migration_database_url) if settings().migration_database_url else Session
    async with sessions() as session:
        user = await session.scalar(select(User).where(User.email == email.strip().lower(), User.active.is_(True)))
        if not user:
            raise SystemExit('Active account not found. Create a dedicated trusted account first.')
        permission = await session.scalar(select(Permission).where(Permission.name == 'platform.manage'))
        if not permission:
            permission = Permission(name='platform.manage')
            session.add(permission)
            await session.flush()
        role = await session.scalar(select(Role).where(Role.name == 'platform_admin'))
        if not role:
            role = Role(name='platform_admin')
            session.add(role)
            await session.flush()
        if not await session.get(RolePermission, (role.id, permission.id)):
            session.add(RolePermission(role_id=role.id, permission_id=permission.id))
        if not await session.get(UserRole, (user.id, role.id)):
            session.add(UserRole(user_id=user.id, role_id=role.id))
        await session.commit()
        print('Platform management granted. Sign in again to refresh permissions.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--email', default='saisatish@indianservers.com')
    asyncio.run(run(parser.parse_args().email))
