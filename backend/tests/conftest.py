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
async def client(monkeypatch):
    login_attempts.clear()
    test_url = os.environ.get('TEST_DATABASE_URL', 'sqlite+aiosqlite:///:memory:')
    if not test_url.startswith('sqlite') and not re.fullmatch(r'placement_test(?:_[a-z0-9_]+)?', make_url(test_url).database or ''):
        raise RuntimeError('Refusing destructive test setup outside placement_test')
    engine = create_async_engine(test_url)
    async with engine.begin() as connection:
        await connection.run_sync(Base.metadata.drop_all)
        await connection.run_sync(Base.metadata.create_all)
    from backend.app.storage.sessions import BusinessSession
    factory = async_sessionmaker(engine, class_=BusinessSession, expire_on_commit=False)
    from .storage_support import configure,seed
    configure(monkeypatch,factory)
    async with factory() as session:
        institution = Institution(id=ident('campus-a'), name='Test College', code='TEST',config={'student_branches':['CSE','ECE'],'academic_year':{'start_year':2026,'end_year':2027}})
        other = Institution(id=ident('campus-b'), name='Other College', code='OTHER',config={'student_branches':['CSE'],'academic_year':{'start_year':2026,'end_year':2027}})
        session.add_all([institution, other])
        await session.flush()
        from backend.app.models import Department,Course,Batch
        for college in [institution,other]:
            session.add_all([Department(institution_id=college.id,name='Fixture Department',code='FIXTURE'),Course(institution_id=college.id,name='Fixture Programme',semesters=8),Batch(institution_id=college.id,name='Fixture 2023–2027',admission_year=2023,graduation_year=2027)])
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
    await seed(factory,ident)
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


async def complete_college_setup(client):
    """Configure prerequisites through the same APIs used by the officer UI."""
    status=(await client.get('/api/v1/system/setup-checklist')).json()
    missing={item['id'] for item in status['items'] if not item['complete']}
    for key,kind,values in [('departments','departments',{'name':'Setup Department','code':'SETUP'}),('courses','courses',{'name':'Setup Programme','semesters':8}),('batches','batches',{'name':'2023-2027','admission_year':2023,'graduation_year':2027})]:
        if key in missing:
            response=await client.post('/api/catalog/'+kind,json=values)
            assert response.status_code==200,response.text
    if 'branches' in missing:
        config=(await client.get('/api/catalog')).json()['institution']['config']
        response=await client.put('/api/v1/data-entry/branches',json={'branches':['CSE'],'expected_version':config.get('branches_version',0)})
        assert response.status_code==200,response.text
    if 'academic_year' in missing:
        response=await client.put('/api/v1/system/academic-year',json={'start_year':2026,'end_year':2027,'expected_version':status['academic_year_version']})
        assert response.status_code==200,response.text
    assert (await client.get('/api/v1/system/setup-checklist')).json()['complete']
