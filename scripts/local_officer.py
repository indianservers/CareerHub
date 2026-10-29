"""Create local development administrator with a generated password in ignored storage."""
import asyncio
import secrets
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from sqlalchemy import select
from backend.app.core import Session
from backend.app.models import Institution, User, Role, Permission, RolePermission, UserRole
from backend.app.security import ROLES, hasher


async def run():
    async with Session() as session:
        if await session.scalar(select(User.id).limit(1)):
            print('An account already exists; no changes made.')
            return
        institution = Institution(name='Your Institution', code='CAMPUS')
        session.add(institution)
        await session.flush()
        permission_map = {}
        for key in set.union(*ROLES.values()):
            item = Permission(name=key)
            session.add(item)
            await session.flush()
            permission_map[key] = item.id
        role_map = {}
        for key, allowed in ROLES.items():
            role = Role(name=key)
            session.add(role)
            await session.flush()
            for permission in allowed:
                session.add(RolePermission(role_id=role.id, permission_id=permission_map[permission]))
            role_map[key] = role.id
        password = 'Campus9!' + secrets.token_urlsafe(18)
        user = User(institution_id=institution.id, email='officer@campus.local', name='Placement Officer', password_hash=hasher.hash(password))
        session.add(user)
        await session.flush()
        session.add(UserRole(user_id=user.id, role_id=role_map['officer']))
        await session.commit()
        Path('.runtime/access.txt').write_text('Local development account\nEmail: officer@campus.local\nPassword: ' + password + '\n')
        print('Local administrator created. Credentials are in .runtime/access.txt. No sample business data added.')


asyncio.run(run())
