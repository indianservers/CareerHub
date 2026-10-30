import os
import re
from sqlalchemy.engine import make_url
from uuid import uuid5, NAMESPACE_DNS

def ident(name):
    return str(uuid5(NAMESPACE_DNS, "placement.tests." + name))

import pytest_asyncio
from httpx import AsyncClient, ASGITransport
from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker
from backend.app.core import Base, db
from backend.app.main import app, login_attempts
from backend.app.models import Institution, User, Role, Permission, RolePermission, UserRole, Student, Company
from backend.app.security import ROLES, hasher


@pytest_asyncio.fixture
async def client():
    login_attempts.clear()
    test_url = os.environ.get('TEST_DATABASE_URL', 'sqlite+aiosqlite:///:memory:')
    if not test_url.startswith('sqlite') and not re.fullmatch(r'placement_test(?:_[a-z0-9_]+)?', make_url(test_url).database or ''):
        raise RuntimeError('Refusing destructive test setup outside placement_test')
    engine = create_async_engine(test_url)
    async with engine.begin() as connection:
        await connection.run_sync(Base.metadata.drop_all)
        await connection.run_sync(Base.metadata.create_all)
    factory = async_sessionmaker(engine, expire_on_commit=False)
    async with factory() as session:
        institution = Institution(id=ident('campus-a'), name='Test College', code='TEST')
        other = Institution(id=ident('campus-b'), name='Other College', code='OTHER')
        session.add_all([institution, other])
        await session.flush()
        permission_map = {}
        for name in set.union(*ROLES.values()):
            permission = Permission(name=name)
            session.add(permission)
            await session.flush()
            permission_map[name] = permission.id
        for name, allowed in ROLES.items():
            role = Role(id=ident('role.'+name), name=name)
            session.add(role)
            await session.flush()
            for permission in allowed:
                session.add(RolePermission(role_id=role.id, permission_id=permission_map[permission]))
            user = User(id=ident(name), institution_id=institution.id, name=name, email=name+'@test.local', password_hash=hasher.hash('TestPassword123!'))
            session.add(user)
            await session.flush()
            session.add(UserRole(user_id=user.id, role_id=role.id))
        session.add_all([Student(id=ident('own'), institution_id=institution.id, user_id=ident('student'), full_name='Own Student', roll_number='A1', registration_number='REG1'),
            Student(id=ident('peer'), institution_id=institution.id, full_name='Other Student', roll_number='A2', registration_number='REG2'),
            Student(id=ident('foreign'), institution_id=other.id, full_name='Foreign Student', roll_number='B1', registration_number='REG3')])
        session.add(Company(id=ident('foreign-company'),institution_id=other.id,name='Foreign Company',normalized_name='foreigncompany',record_version=1))
        outsider=User(id=ident('otherofficer'),institution_id=other.id,name='Other Officer',email='otherofficer@test.local',password_hash=hasher.hash('TestPassword123!'))
        session.add(outsider);await session.flush();session.add(UserRole(user_id=outsider.id,role_id=ident('role.officer')))
        await session.commit()
    async def override():
        async with factory() as session:
            yield session
    app.dependency_overrides[db] = override
    async with AsyncClient(transport=ASGITransport(app=app), base_url='http://testserver') as client:
        yield client
    app.dependency_overrides.clear()
    await engine.dispose()


async def sign_in(client, role='officer'):
    response = await client.post('/api/auth/login', json={'email': role+'@test.local', 'password': 'TestPassword123!'})
    assert response.status_code == 200, response.text
    client.headers['Authorization'] = 'Bearer ' + response.json()['access_token']
    return response
