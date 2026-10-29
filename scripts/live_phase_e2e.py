"""Exercise the requested Phase 1.B scenario through the live local API with synthetic accounts."""
import asyncio,io,json,sys
from datetime import datetime,timedelta,timezone
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import httpx
from openpyxl import load_workbook


async def run():
    path=Path('.runtime/phase-test-accounts.json');accounts=json.loads(path.read_text());results=[]
    async with httpx.AsyncClient(base_url='http://127.0.0.1:8018/api',timeout=90)as client:
        async def login(role):
            response=await client.post('/auth/login',json={key:accounts[role][key]for key in ['email','password']});response.raise_for_status();client.headers['Authorization']='Bearer '+response.json()['access_token']
        async def request(method,path,data=None,expected=(200,201,202)):
            response=await client.request(method,path,json=data)
            if response.status_code not in expected:raise RuntimeError(f'{method} {path}: {response.status_code} {response.text[:500]}')
            return response
        async def post(path,data):return(await request('POST',path,data)).json()
        async def get(path):return(await request('GET',path)).json()
        root='/v1/operations';now=datetime.now(timezone.utc)
        await login('officer')
        existing=(await get(root+'/companies?q=SYNTHETIC%20Meridian'))['items']
        company=existing[0]if existing else await post(root+'/companies',{'name':'SYNTHETIC Meridian Labs','legal_name':'SYNTHETIC Meridian Labs QA Only','website':'https://example.com/synthetic-meridian','industry':'Software','sector':'Technology','headquarters':'Synthetic City','company_size':'Synthetic 100–500','status':'active','hiring_preferences':'Synthetic campus recruitment fixture'})
        profile=await get(root+'/companies/'+company['id']);contacts=profile['contacts']
        while len(contacts)<2:
            number=len(contacts)+1;contacts.append(await post(root+'/companies/'+company['id']+'/contacts',{'full_name':f'Synthetic Recruiter {number}','designation':'Synthetic HR Manager','official_email':f'synthetic-recruiter{number}@example.com','preferred_channel':'email','is_primary':number==1}))
        jobs=(await get(root+'/jobs?company_id='+company['id']))['items']
        job=jobs[0]if jobs else await post(root+'/jobs',{'company_id':company['id'],'job_title':'SYNTHETIC Software Engineer','job_code':'SYN-SE-2026','description':'Synthetic software engineering role for local end-to-end verification. Not a real job posting.','fixed_compensation':'700000.00','variable_compensation':'50000.00','vacancies':10,'application_deadline':(now+timedelta(days=10)).isoformat(),'minimum_class10_percentage':'70','minimum_class12_percentage':'70','minimum_degree_cgpa':'7','maximum_active_backlogs':0,'eligible_branches':['CSE'],'graduation_batch':[2026],'locations':['Synthetic City'],'required_skills':['Python'],'status':'open'})
        drives=(await get(root+'/drives?company_id='+company['id']))['items']
        drive=drives[0]if drives else await post(root+'/drives/wizard',{'drive':{'company_id':company['id'],'title':'SYNTHETIC 2026 Meridian Campus Drive','hr_contact_id':contacts[0]['id'],'application_start':(now-timedelta(days=1)).isoformat(),'application_end':(now+timedelta(days=10)).isoformat(),'scheduled_at':(now+timedelta(days=12)).isoformat(),'mode':'on_campus','venue':'SYNTHETIC Seminar Hall'},'job_opening_ids':[job['id']],'publish':True})
        detail=await get(root+'/drives/'+drive['id']);role=detail['roles'][0];rule=role['rule']
        evaluated=await post(root+'/rule-versions/'+rule['id']+'/evaluate',{})
        assert evaluated['counts']=={'eligible':1,'ineligible':1,'pending':0},evaluated
        results.append({'step':'eligibility','counts':evaluated['counts']});print('Live eligibility: 1 eligible, 1 ineligible, 0 pending.',flush=True)
        templates=(await get(root+'/rule-sets'))['items']
        if not any(row['is_template']for row in templates):await post(root+'/rule-sets',{'name':'SYNTHETIC Meridian minimum criteria','company_id':company['id'],'is_template':True,'expression':rule['expression']})
        lists=(await get(root+'/shortlists'))['items']
        shortlist=next((row for row in lists if row['job_role_id']==role['id']),None)
        if not shortlist:shortlist=await post(root+'/shortlists',{'name':'SYNTHETIC Meridian approved shortlist','job_role_id':role['id'],'rule_version_id':rule['id'],'student_ids':[accounts['eligible']['student_id']],'finalized':True})
        export=await post(root+'/exports',{'shortlist_id':shortlist['id'],'format':'xlsx','fields':['name','roll_number','department','class10_percentage','class12_percentage','degree_cgpa','active_backlogs']})
        for attempt in range(50):
            response=await client.get(root+'/exports/'+export['id']+'/download')
            if response.status_code==200:break
            await asyncio.sleep(.2)
        assert response.status_code==200,response.text
        book=load_workbook(io.BytesIO(response.content));assert book['Eligible students'].max_row==2
        Path('.runtime/SYNTHETIC-eligible-students.xlsx').write_bytes(response.content)
        resources=(await get(root+'/catalog'))['resources'];resource=next((row for row in resources if row['name']=='SYNTHETIC Seminar Hall'),None)
        if not resource:resource=await post(root+'/calendar/resources',{'name':'SYNTHETIC Seminar Hall','kind':'venue','capacity':100})
        events=(await get(root+'/calendar'))['items'];event=next((row for row in events if row['drive_id']==drive['id']),None)
        if not event:event=await post(root+'/calendar',{'drive_id':drive['id'],'title':'SYNTHETIC Meridian Aptitude Test','event_type':'aptitude_test','starts_at':(now+timedelta(days=12)).isoformat(),'ends_at':(now+timedelta(days=12,hours=1)).isoformat(),'resource_ids':[resource['id']],'hr_contact_id':contacts[0]['id']})
        assert any(row['id']==event['id']for row in(await get(root+'/calendar'))['items'])
        results.append({'step':'export_and_calendar','export_rows':1,'event_id':event['id'],'notifications_sent':False})
        await login('assistant')
        assert(await client.get(root+'/companies')).status_code==200
        assert(await client.post('/catalog/departments',json={'name':'Escalation test','code':'NO'})).status_code==403
        certificate=(await get('/v1/students/'+accounts['eligible']['student_id']+'/documents'))['items'][0]
        assert(await client.get('/v1/documents/'+certificate['id']+'/download')).status_code==403
        results.append({'step':'assistant_permissions','company_access':200,'restricted_settings':403,'restricted_certificate':403})
        await login('eligible')
        opportunities=(await get(root+'/opportunities'))['items'];assert next(row for row in opportunities if row['job_role']['id']==role['id'])['eligibility']['outcome']=='eligible'
        applications=(await get(root+'/applications'))['items']
        application=next((row for row in applications if row['job_role_id']==role['id']),None)
        if not application:application=await post(root+'/job-roles/'+role['id']+'/apply',{})
        assert application['status']=='submitted'
        assert(await client.post(root+'/job-roles/'+role['id']+'/apply',json={})).status_code==409
        assert(await client.get('/v1/documents/'+certificate['id']+'/download')).status_code==403
        await login('ineligible')
        rejected=await client.post(root+'/job-roles/'+role['id']+'/apply',json={});assert rejected.status_code==422,rejected.text
        assert rejected.json()['detail']['status']=='ineligible'
        results.append({'step':'student_applications','eligible_application_id':application['id'],'duplicate_status':409,'ineligible_status':422,'restricted_certificate_status':403})
        accounts['operations']={'company_id':company['id'],'drive_id':drive['id'],'job_role_id':role['id'],'rule_version_id':rule['id'],'rule_set_id':rule['rule_set_id'],'shortlist_id':shortlist['id'],'calendar_event_id':event['id'],'application_id':application['id']}
        path.write_text(json.dumps(accounts,indent=2));Path('.runtime/phase-live-e2e.json').write_text(json.dumps({'synthetic':True,'results':results,'external_notifications_sent':False},indent=2))
        print('Live Phase 1.B scenario passed: CRM, eligibility, shortlist, XLSX, calendar, assistant restrictions, eligible application, duplicate rejection and ineligible rejection.',flush=True)


asyncio.run(run())
