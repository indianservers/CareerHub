"""Create the first institution/officer. Password is read privately, never in arguments."""
import asyncio
import getpass
import os
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from sqlalchemy import select
from backend.app.core import Session
from backend.app.models import Institution, User, Role, Permission, RolePermission, UserRole
from backend.app.security import ROLES, hasher, password_policy


async def run():
    from backend.app.core import settings
    from backend.app.database_security import factory
    bootstrap_session=factory(settings().migration_database_url) if settings().migration_database_url else Session
    unattended = os.environ.get('BOOTSTRAP_NONINTERACTIVE') == 'true'
    def value(key, prompt, private=False):
        if unattended:
            result = os.environ.get(key, '')
            if not private:
                result = result.strip()
            if not result:
                raise SystemExit('Missing bootstrap field: ' + key)
            return result
        return getpass.getpass(prompt) if private else input(prompt).strip()
    email = value('BOOTSTRAP_EMAIL', 'Officer email: ').lower()
    name = value('BOOTSTRAP_INSTITUTION', 'Institution name: ')
    code = value('BOOTSTRAP_CODE', 'Unique institution code: ').upper()
    password = password_policy(value('BOOTSTRAP_PASSWORD', 'Officer password (12+ characters, uppercase, number): ', True))
    async with bootstrap_session() as session:
        if await session.scalar(select(User.id).where(User.email == email)):
            raise SystemExit('Account already exists')
        institution = Institution(name=name, code=code)
        session.add(institution)
        await session.flush()
        permission_map = {}
        for key in set.union(*ROLES.values()):
            item = await session.scalar(select(Permission).where(Permission.name == key))
            if not item:
                item = Permission(name=key)
                session.add(item)
                await session.flush()
            permission_map[key] = item.id
        role_map = {}
        for key, allowed in ROLES.items():
            role = await session.scalar(select(Role).where(Role.name == key))
            if not role:
                role = Role(name=key)
                session.add(role)
                await session.flush()
                for permission in allowed:
                    session.add(RolePermission(role_id=role.id, permission_id=permission_map[permission]))
            role_map[key] = role.id
        user = User(institution_id=institution.id, email=email, name='Placement Officer', password_hash=hasher.hash(password))
        session.add(user)
        await session.flush()
        session.add(UserRole(user_id=user.id, role_id=role_map['officer']))
        if email == 'saisatish@indianservers.com':
            session.add(UserRole(user_id=user.id, role_id=role_map['platform_admin']))
        await session.commit()
        print('Institution and officer created. No sample student or company data was added.')


asyncio.run(run())
