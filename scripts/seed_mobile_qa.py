"""Small, idempotent UI fixtures restricted to an existing synthetic institution."""
import asyncio
import json
import sys
from pathlib import Path
from datetime import timedelta
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import httpx
from sqlalchemy import select
from backend.app.core import Session, engine
from backend.app.models import Institution, now
from backend.app.pool.models import College, ExternalCandidate


async def run():
    root=Path(__file__).resolve().parents[1]
    accounts=json.loads((root/'.runtime/phase-test-accounts.json').read_text(encoding='utf-8'))
    preview=json.loads((root/'.runtime/mobile-first-qa/preview.json').read_text(encoding='utf-8'))
    if accounts.get('synthetic') is not True:
        raise RuntimeError('Synthetic fixtures only')
    async with Session() as session:
        institution=await session.get(Institution,accounts['institution_id'])
        if not institution or not institution.code.startswith('SYNTH'):
            raise RuntimeError('Refusing to seed a non-synthetic institution')
        college=await session.scalar(select(College).where(College.institution_id==institution.id,College.code=='MOBILE-UX-QA'))
        if not college:
            college=College(institution_id=institution.id,name='QA Visiting College',code='MOBILE-UX-QA')
            session.add(college);await session.flush()
        for number in range(1,4):
            email=f'mobile.qa.{number}@example.invalid'
            candidate=await session.scalar(select(ExternalCandidate).where(ExternalCandidate.institution_id==institution.id,ExternalCandidate.email==email))
            if not candidate:
                session.add(ExternalCandidate(institution_id=institution.id,college_id=college.id,full_name=f'QA External Candidate {number}',email=email,mobile='',verified_at=now(),profile={'degree':'B.Tech','branch':'CSE','graduation_year':2027,'cgpa':8.2,'active_backlogs':0,'skills':['Python','SQL']}))
        await session.commit()
    await engine.dispose()
    async with httpx.AsyncClient(base_url=preview['api'],timeout=60) as client:
        login=await client.post('/auth/login',json=accounts['officer']);login.raise_for_status()
        client.headers['Authorization']='Bearer '+login.json()['access_token']
        me=(await client.get('/me')).json()
        if me['institution_id']!=accounts['institution_id']:
            raise RuntimeError('Officer scope does not match synthetic fixtures')
        forms=(await client.get('/v1/pool/forms',params={'size':100})).json()['items']
        form=next((f for f in forms if f['title']=='Mobile UX QA registration'),None)
        if not form:
            response=await client.post('/v1/pool/forms',json={'title':'Mobile UX QA registration','fields':[{'id':'name','type':'short_text','label':'Full name','required':True},{'id':'email','type':'email','label':'Email address','required':True},{'id':'degree','type':'dropdown','label':'Degree','options':['B.Tech','B.Sc'],'required':True,'page':1},{'id':'consent','type':'consent','label':'I confirm these details','required':True,'page':1}]})
            response.raise_for_status();form=response.json()
        detail=(await client.get('/v1/pool/forms/'+form['id'])).json()
        if not detail['published_version']:
            response=await client.post('/v1/pool/forms/'+form['id']+'/publish');response.raise_for_status()
            version=response.json()['id']
        else:
            version=detail['versions'][0]['id']
        catalog=(await client.get('/v1/pool/catalog')).json()
        drives=(await client.get('/v1/pool/drives',params={'size':100})).json()['items']
        drive=next((d for d in drives if d['code']=='MOBILE-UX-QA'),None)
        if not drive:
            response=await client.post('/v1/pool/drives',json={'title':'QA Pool Recruitment','code':'MOBILE-UX-QA','company_id':catalog['companies'][0]['id'],'job_title':'Graduate engineer','scheduled_at':(now()+timedelta(days=45)).isoformat(),'application_start':(now()-timedelta(days=1)).isoformat(),'application_end':(now()+timedelta(days=30)).isoformat(),'open_colleges':True,'form_version_id':version})
            response.raise_for_status();drive=response.json()
            published=await client.post('/v1/pool/drives/'+drive['id']+'/publish');published.raise_for_status()
        output={'institution_scope':'existing synthetic QA only','form_id':form['id'],'form_path':'/public/forms/'+form['public_token'],'drive_id':drive['id'],'drive_path':'/public/pool/'+drive['registration_token']}
        (root/'.runtime/mobile-first-qa/fixtures.json').write_text(json.dumps(output,indent=2),encoding='utf-8')
        print('Prepared three external candidate fixtures, a versioned form and a pool drive in the existing synthetic institution.')


asyncio.run(run())
