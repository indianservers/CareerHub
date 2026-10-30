"""Measure real loopback directory queries against the existing synthetic cohort.

Creates a temporary synthetic officer, then disables it in finally. No placement
decisions or academic data are changed. Never prints credentials or tokens.
"""
import asyncio
import json
import math
import os
import secrets
import sys
import time
from pathlib import Path
from uuid import uuid4, uuid5, NAMESPACE_DNS
import httpx
from sqlalchemy import select, func

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from backend.app.main import app  # Register the existing model mappings.
from backend.app.core import Session
from backend.app.models import User, Student, Role, UserRole
from backend.app.security import hasher

async def main():
    institution=str(uuid5(NAMESPACE_DNS,'placement.synthetic.benchmark.20000'))
    password=secrets.token_urlsafe(36)
    actor_id=str(uuid4())
    async with Session() as session:
        count=await session.scalar(select(func.count()).select_from(Student).where(Student.institution_id==institution))
        sample_name=await session.scalar(select(Student.full_name).where(Student.institution_id==institution).order_by(Student.id).limit(1))
        assert count>=20000,'The existing synthetic benchmark cohort is required'
        role=await session.scalar(select(Role).where(Role.name=='officer'))
        assert role
        actor=User(id=actor_id,institution_id=institution,email=f'workspace-bench-{actor_id}@synthetic.invalid',name='SYNTHETIC student workspace benchmark',password_hash=hasher.hash(password),active=True)
        session.add(actor);await session.flush()
        session.add(UserRole(user_id=actor_id,role_id=role.id));await session.commit()
    base_url=os.environ.get('WORKSPACE_BENCH_URL','http://127.0.0.1:8018/api')
    result={'students':count,'transport':base_url,'samples_per_query':20,'concurrency':4,'measurements':{}}
    previous=Path(__file__).resolve().parents[1]/'.runtime/phase3-benchmark.json'
    if previous.exists():result['hardware']=json.loads(previous.read_text(encoding='utf-8')).get('hardware')
    only=os.environ.get('WORKSPACE_BENCH_ONLY','')
    try:
        if httpx.URL(base_url).host not in {'127.0.0.1','localhost','::1'}:raise ValueError('Use a loopback API URL for synthetic benchmarks')
        async with httpx.AsyncClient(base_url=base_url,timeout=120) as client:
            response=await client.post('/auth/login',json={'email':actor.email,'password':password})
            response.raise_for_status();client.headers['Authorization']='Bearer '+response.json()['access_token']
            queries={
                'grid':{'view':'grid','size':50},
                'search':{'view':'grid','q':sample_name,'size':50},
                'multi_sort':{'view':'grid','sorts':[{'field':'cgpa','direction':'desc'},{'field':'name','direction':'asc'}],'size':50},
                'nested_filters':{'view':'grid','filters':{'op':'and','children':[{'field':'cgpa','operator':'gte','value':7},{'op':'or','children':[{'field':'active_backlogs','operator':'eq','value':0},{'field':'active_backlogs','operator':'empty'}]}]},'size':50},
                'analytics':{'view':'analytics','size':1},
            }
            if only:
                if only not in queries:raise ValueError('Unsupported benchmark query')
                queries={only:queries[only]}
            for name,query in queries.items():
                print('Measuring',name,flush=True)
                start=time.perf_counter()
                warm=await client.post('/v1/student-directory/query',json=query);warm.raise_for_status()
                print('Warm query ms',round((time.perf_counter()-start)*1000,2),flush=True)
                durations=[];semaphore=asyncio.Semaphore(4)
                async def sample():
                    async with semaphore:
                        start=time.perf_counter();response=await client.post('/v1/student-directory/query',json=query);response.raise_for_status()
                        durations.append((time.perf_counter()-start)*1000)
                await asyncio.gather(*[sample() for _ in range(20)])
                durations.sort()
                result['measurements'][name]={'p50_ms':round(durations[9],2),'p95_ms':round(durations[math.ceil(len(durations)*.95)-1],2),'matching':warm.json()['total']}
                print(name,json.dumps(result['measurements'][name]),flush=True)
        result['status']='complete'
    except Exception as error:
        result.update(status='failed',error=type(error).__name__)
        raise
    finally:
        async with Session() as session:
            actor=await session.get(User,actor_id);actor.active=False;await session.commit()
        result['synthetic_actor_disabled']=True
        suffix='-'+only if only in {'grid','search','multi_sort','nested_filters','analytics'} else ''
        target=Path(__file__).resolve().parents[1]/f'.runtime/student-workspace-benchmark{suffix}.json'
        target.write_text(json.dumps(result,indent=2),encoding='utf-8')

if __name__=='__main__':asyncio.run(main())
