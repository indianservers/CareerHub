import asyncio
import os
import pytest
from fastapi import HTTPException,Response
from sqlalchemy import select,update
from sqlalchemy.ext.asyncio import AsyncSession,async_sessionmaker
from backend.app.main import app
from backend.app.core import db
from backend.app.models import Student
from backend.app.student360.service import REGISTRY
Qualification=REGISTRY['qualifications']
from backend.app.operations.eligibility import bulk_facts
from .conftest import ident
from .test_student360 import OWN,BASE
from .test_operations_1b import eligible_student

async def second_actor(role):
    from backend.app.models import User,UserRole
    from backend.app.security import issue,hasher
    async for session in app.dependency_overrides[db]():
        user=User(institution_id=ident('campus-a'),name='Synthetic second '+role,email='second-'+role+'@synthetic.invalid',password_hash=hasher.hash('SyntheticRacePassword123!'))
        session.add(user);await session.flush();session.add(UserRole(user_id=user.id,role_id=ident('role.'+role)))
        token=(await issue(session,user,Response()))['access_token'];await session.commit();return token

async def test_two_assistants_cannot_overwrite_attendance(client):
    from .test_phase2 import candidate,round_candidate,LIFE
    from .conftest import sign_in
    company,drive,role,application=await candidate(client)
    rnd,interview=await round_candidate(client,drive,role,application)
    first=(await sign_in(client,'assistant')).json()['access_token'];second=await second_actor('assistant')
    responses=await asyncio.gather(*(client.post(LIFE+'/interviews/'+interview['id']+'/attendance',json={'status':status,'expected_version':1,'reason':'Synthetic concurrent attendance'},headers={'Authorization':'Bearer '+token})for token,status in [(first,'present'),(second,'late')]))
    assert sorted(r.status_code for r in responses)==[200,409]

async def test_two_officers_cannot_approve_the_same_offer_twice(client):
    from .test_phase2 import candidate,offer_data,LIFE
    from .test_student360 import post
    from .conftest import sign_in
    company,drive,role,application=await candidate(client)
    current=(await client.get(LIFE+'/applications/'+application['id'])).json()
    await post(client,LIFE+'/applications/'+application['id']+'/status',{'status':'selected','expected_version':current['record_version']})
    offer=await post(client,LIFE+'/offers',offer_data(application))
    import io
    from pypdf import PdfWriter
    writer=PdfWriter();writer.add_blank_page(width=72,height=72);buffer=io.BytesIO();writer.write(buffer)
    letter=await client.post(LIFE+'/offers/'+offer['id']+'/letter',files={'file':('synthetic.pdf',buffer.getvalue(),'application/pdf')},data={'expected_version':str(offer['record_version'])})
    assert letter.status_code==201
    first=(await sign_in(client)).json()['access_token'];second=await second_actor('officer')
    responses=await asyncio.gather(*(client.post(LIFE+'/offers/'+offer['id']+'/status',json={'status':'approved','expected_version':letter.json()['record_version']},headers={'Authorization':'Bearer '+token})for token in [first,second]))
    assert sorted(r.status_code for r in responses)==[200,409]

pytestmark=[pytest.mark.asyncio,pytest.mark.skipif('postgresql' not in os.environ.get('TEST_DATABASE_URL',''),reason='Requires PostgreSQL row-lock semantics')]

@pytest.mark.parametrize('writer_kind',['atomic_master','qualification_api'])
async def test_eligibility_never_mixes_profile_versions_during_concurrent_edit(client,monkeypatch,writer_kind):
    await eligible_student(client)
    async for session in app.dependency_overrides[db]():
        bind=session.bind
        qualification=await session.scalar(select(Qualification).where(Qualification.student_id==OWN,Qualification.qualification_type=='class10'))
        qid=qualification.id;qversion=qualification.record_version
    factory=async_sessionmaker(bind,expire_on_commit=False)
    reader_ready=asyncio.Event();writer_started=asyncio.Event();writer_done=asyncio.Event()
    original=AsyncSession.execute
    async def gated(self,statement,*args,**kwargs):
        if self.info.get('release_snapshot') and not self.info.get('eligibility_revision_check') and not self.info.get('release_gate_passed') and 'FROM student_qualifications' in str(statement):
            self.info['release_gate_passed']=True;reader_ready.set();await writer_started.wait()
            try:await asyncio.wait_for(writer_done.wait(),timeout=2)
            except asyncio.TimeoutError:pass # A coherent reader legitimately blocks the writer.
        return await original(self,statement,*args,**kwargs)
    monkeypatch.setattr(AsyncSession,'execute',gated)
    async def reader():
        async with factory() as session:
            session.info['release_snapshot']=True
            try:
                facts=await bulk_facts(session,ident('campus-a'),[OWN]);await session.commit();return facts[OWN]
            except HTTPException as error:
                assert error.status_code==409
                return None
    async def writer():
        await reader_ready.wait();writer_started.set()
        if writer_kind=='qualification_api':
            response=await client.patch(BASE+'/qualifications/'+qid+'?expected_version='+str(qversion),json={'percentage':60})
            assert response.status_code==200,response.text
        else:
            async with factory() as session:
                await session.execute(update(Student).where(Student.id==OWN).values(expected_graduation_year=2027))
                await session.execute(update(Qualification).where(Qualification.id==qid).values(percentage=60))
                await session.commit()
        writer_done.set()
    snapshot,_=await asyncio.wait_for(asyncio.gather(reader(),writer()),timeout=15)
    assert snapshot is None # Explicit retry, never a mixed-version eligibility decision.
    async with factory() as session:
        fresh=(await bulk_facts(session,ident('campus-a'),[OWN]))[OWN]
        assert fresh['class10_percentage']==('60.000' if writer_kind=='atomic_master' else None)
