"""Read/review/export checks against the local API and existing synthetic QA users.

Creates selection/review metadata and export audit rows, without changing student
records, making placement decisions, verifying records or dispatching messages.
"""
import asyncio,csv,io,json,os
from pathlib import Path
import httpx
from openpyxl import load_workbook

async def main():
    root=Path(__file__).resolve().parents[1]
    accounts=json.loads((root/'.runtime/phase-test-accounts.json').read_text(encoding='utf-8'))
    base=os.environ.get('WORKSPACE_API_URL','http://127.0.0.1:8058/api')
    if httpx.URL(base).host not in {'127.0.0.1','localhost','::1'}:raise ValueError('QA credentials may only be used with a loopback API')
    report={}
    for role in ['officer','assistant','eligible']:
        async with httpx.AsyncClient(base_url=base,timeout=60) as client:
            credentials=accounts[role]
            login=await client.post('/auth/login',json={'email':credentials['email'],'password':credentials['password']});login.raise_for_status()
            client.headers['Authorization']='Bearer '+login.json()['access_token']
            if role=='eligible':
                assert (await client.post('/v1/student-directory/query',json={})).status_code==403
                report[role]={'staff_directory_denied':True};continue
            count=None
            for view in ['grid','cards','compact','board','analytics','360']:
                response=await client.post('/v1/student-directory/query',json={'view':view,'size':1});response.raise_for_status()
                data=response.json()
                count=data['total'] if count is None else count
                assert data['total']==count
                if view=='analytics':assert all(sum(row['count'] for row in rows)==count for rows in data['insights']['breakdowns'].values())
            students=(await client.post('/v1/student-directory/query',json={'size':5})).json()['items']
            assert students
            chosen=students[0]['id']
            preview=await client.get('/v1/grids/students/'+chosen+'/preview');preview.raise_for_status()
            assert 'storage_key' not in preview.text and 'password_hash' not in preview.text
            if role=='assistant':
                assert (await client.post('/v1/student-directory/verification/preview',json={'section':'master','selection':{'student_ids':[chosen]}})).status_code==403
            else:
                review=await client.post('/v1/student-directory/verification/preview',json={'section':'master','selection':{'student_ids':[chosen]}});review.raise_for_status()
                for fmt in ['csv','xlsx']:
                    response=await client.post('/v1/student-directory/export',json={'student_ids':[chosen],'format':fmt,'columns':['name','roll_number','cgpa']});response.raise_for_status()
                    if fmt=='csv':assert list(csv.reader(io.StringIO(response.content.decode('utf-8-sig'))))[0]==['name','roll_number','cgpa']
                    else:
                        workbook=load_workbook(io.BytesIO(response.content),read_only=True);assert next(workbook.active.values)==('name','roll_number','cgpa');workbook.close()
                catalog=(await client.get('/v1/lifecycle/catalog')).json()
                if catalog.get('drives'):
                    board=await client.post('/v1/student-directory/board',json={'drive_id':catalog['drives'][0]['id']});board.raise_for_status();assert len(board.json()['columns'])==7
            report[role]={'six_views':True,'matching_students':count,'preview_authorized':True}
    (root/'.runtime/student-workspace-live-check.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    print(json.dumps(report))

if __name__=='__main__':asyncio.run(main())
