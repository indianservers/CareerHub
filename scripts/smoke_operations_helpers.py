"""Smoke-test preview, saved views and cross-page comparison with synthetic fixtures."""
import asyncio, json
from pathlib import Path
import httpx

async def run():
    accounts=json.loads(Path('.runtime/phase-test-accounts.json').read_text())
    root='/v1/operations'; ids=accounts['operations']
    async with httpx.AsyncClient(base_url='http://127.0.0.1:8018/api',timeout=90) as client:
        response=await client.post('/auth/login',json={key:accounts['officer'][key] for key in ['email','password']})
        response.raise_for_status(); client.headers['Authorization']='Bearer '+response.json()['access_token']
        response=await client.get(root+'/jobs',params={'company_id':ids['company_id']}); response.raise_for_status()
        job=response.json()['items'][0]
        response=await client.post(root+'/eligibility-preview',json={'company_id':ids['company_id'],'job_opening_ids':[job['id']]})
        response.raise_for_status(); assert response.json()['items'][0]['counts']=={'eligible':1,'ineligible':1,'pending':0}
        response=await client.post(root+'/eligibility-views',json={'name':'Synthetic eligible view','rule_version_id':ids['rule_version_id'],'filters':{'outcome':'eligible'}})
        response.raise_for_status()
        response=await client.get(root+'/eligibility-views',params={'rule_version_id':ids['rule_version_id']}); response.raise_for_status(); assert response.json()['items']
        response=await client.post(root+'/rule-versions/'+ids['rule_version_id']+'/compare',json={'student_ids':[accounts[role]['student_id'] for role in ['eligible','ineligible']]})
        response.raise_for_status(); assert len(response.json()['items'])==2
        response=await client.post(root+'/exports',json={'rule_version_id':ids['rule_version_id'],'format':'csv','fields':['name','roll_number'],'student_ids':[accounts['eligible']['student_id']],'filters':{'q':'Ananya'}})
        response.raise_for_status(); assert response.json()['row_count']==1
        response=await client.post(root+'/exports',json={'rule_version_id':ids['rule_version_id'],'format':'csv','fields':['name'],'filters':{'q':'no matching synthetic student'}})
        assert response.status_code==422
        print('Preview, private saved views and persisted student comparison passed.')

asyncio.run(run())
