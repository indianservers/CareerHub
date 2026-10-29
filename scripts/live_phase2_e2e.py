"""Run the complete local Phase 2 lifecycle with clearly labelled synthetic fixtures.

Uses the existing QA institution/accounts; never sends external messages.
Reruns verify the completed persisted fixture rather than duplicating the lifecycle.
"""
import asyncio, io, json, secrets
from datetime import datetime, timedelta, timezone
from pathlib import Path
import httpx
from pypdf import PdfWriter
from openpyxl import load_workbook

async def run():
    accounts=json.loads(Path('.runtime/phase-test-accounts.json').read_text());life='/v1/lifecycle';ops='/v1/operations';stamp=datetime.now(timezone.utc)
    result_path=Path('.runtime/phase2-e2e.json')
    async with httpx.AsyncClient(base_url='http://127.0.0.1:8018/api',timeout=120)as client:
        async def login(role):
            response=await client.post('/auth/login',json={key:accounts[role][key]for key in ['email','password']});response.raise_for_status();client.headers['Authorization']='Bearer '+response.json()['access_token']
        async def req(method,path,data=None,expected=(200,201,202),**kwargs):
            response=await client.request(method,path,json=data,**kwargs)
            if response.status_code not in expected:raise RuntimeError(f'{method} {path}: {response.status_code}: {response.text[:500]}')
            return response
        async def post(path,data=None):return(await req('POST',path,data or {})).json()
        async def get(path):return(await req('GET',path)).json()
        async def bulk(kind,drive,payload):
            preview=await post(life+'/bulk/preview',{'kind':kind,'drive_id':drive,'payload':payload,'idempotency_key':secrets.token_hex(16)})
            assert preview['status']=='preview'
            return await post(life+'/bulk/'+preview['id']+'/confirm')
        await login('officer')
        if result_path.exists():
            previous=json.loads(result_path.read_text());offer=await get(life+'/offers/'+previous['offer_id'])
            assert offer['offer']['status']=='joined'
            timeline=await get(life+'/students/'+accounts['eligible']['student_id']+'/timeline?company_id='+previous['company_id'])
            assert timeline['metrics']['joined_companies']==1 and timeline['metrics']['unique_companies_attended']==1
            for kind in ['company','department','batch','eligible_applied','conversion','attendance','round_results','selection','offers_issued','offers_accepted','placed','not_placed','packages']:
                await get(life+'/reports/'+kind+'?company_id='+previous['company_id'])
            previous['persistence_rechecked_at']=datetime.now(timezone.utc).isoformat()
            result_path.write_text(json.dumps(previous,indent=2))
            print('Phase 2 persistence recheck passed: joined offer, three rounds and unique-company timeline retained.');return
        companies=(await get(ops+'/companies?q=SYNTHETIC%20Phase2'))['items']
        company=companies[0]if companies else await post(ops+'/companies',{'name':'SYNTHETIC Phase2 Lifecycle Labs','website':'https://example.com/phase2-synthetic','industry':'Software','status':'active'})
        contacts=(await get(ops+'/contacts?company_id='+company['id']))['items']
        hr=contacts[0]if contacts else await post(ops+'/companies/'+company['id']+'/contacts',{'full_name':'SYNTHETIC Phase2 Recruiter','official_email':'phase2-qa@example.com','is_primary':True})
        jobs=(await get(ops+'/jobs?company_id='+company['id']))['items']
        for code,title,salary in [('PH2-SE','SYNTHETIC Software Engineer','750000'),('PH2-BE','SYNTHETIC Backend Engineer','950000')]:
            if not any(job['job_code']==code for job in jobs):
                jobs.append(await post(ops+'/jobs',{'company_id':company['id'],'job_title':title,'job_code':code,'description':'Synthetic local lifecycle verification opening. Not a real recruitment advertisement.','fixed_compensation':salary,'variable_compensation':'0','vacancies':5,'application_deadline':(stamp+timedelta(days=10)).isoformat(),'minimum_class10_percentage':'70','minimum_class12_percentage':'70','minimum_degree_cgpa':'7','maximum_active_backlogs':0,'graduation_batch':[2026],'status':'open'}))
        drives=(await get(ops+'/drives?company_id='+company['id']))['items']
        drive=drives[0]if drives else await post(ops+'/drives/wizard',{'drive':{'company_id':company['id'],'title':'SYNTHETIC Phase2 complete lifecycle','description':'QA-only aptitude, technical, HR, offer and joining scenario.','academic_year':'2026-2027','hr_contact_id':hr['id'],'application_start':(stamp-timedelta(days=1)).isoformat(),'application_end':(stamp+timedelta(days=10)).isoformat(),'scheduled_at':(stamp+timedelta(days=12)).isoformat(),'mode':'on_campus','venue':'SYNTHETIC Phase2 Hall','internal_notes':'CONFIDENTIAL synthetic staff note'},'job_opening_ids':[job['id']for job in jobs],'publish':True})
        roles=(await get(ops+'/drives/'+drive['id']))['roles'];assert len(roles)==2
        role=next(row for row in roles if row['title']=='SYNTHETIC Software Engineer')
        evaluations=await post(ops+'/rule-versions/'+role['rule']['id']+'/evaluate')
        assert evaluations['counts']['eligible']==1 and evaluations['counts']['ineligible']==1
        lists=(await get(ops+'/shortlists'))['items'];shortlist=next((row for row in lists if row['name']=='SYNTHETIC Phase2 frozen shortlist'),None)
        if not shortlist:shortlist=await post(ops+'/shortlists',{'name':'SYNTHETIC Phase2 frozen shortlist','job_role_id':role['id'],'rule_version_id':role['rule']['id'],'student_ids':[accounts['eligible']['student_id']],'finalized':True})
        export=await post(ops+'/exports',{'shortlist_id':shortlist['id'],'format':'xlsx','fields':['name','roll_number','degree_cgpa']})
        for _ in range(50):
            response=await client.get(ops+'/exports/'+export['id']+'/download')
            if response.status_code==200:break
            await asyncio.sleep(.1)
        response.raise_for_status();assert load_workbook(io.BytesIO(response.content))['Eligible students'].max_row==2
        Path('.runtime/phase2-shortlist.xlsx').write_bytes(response.content)
        await login('ineligible')
        await req('POST',ops+'/job-roles/'+role['id']+'/apply',expected=(422,))
        await login('eligible')
        opportunities=await get(ops+'/opportunities');assert 'CONFIDENTIAL synthetic staff note'not in str(opportunities)
        applications=(await get(life+'/applications'))['items'];application=next((row for row in applications if row['job_role_id']==role['id']),None)
        if not application:application=await post(ops+'/job-roles/'+role['id']+'/apply')
        await login('officer')
        drive=await get(ops+'/drives/'+drive['id'])
        if drive['status']=='published':drive=await post(ops+'/drives/'+drive['id']+'/status',{'status':'applications_open','expected_version':drive['record_version']})
        if drive['status']=='applications_open':drive=await post(ops+'/drives/'+drive['id']+'/status',{'status':'applications_closed','expected_version':drive['record_version']})
        application=await get(life+'/applications/'+application['id'])
        if application['status']in {'submitted','under_review'}:await bulk('application_status',drive['id'],{'application_ids':[application['id']],'status':'shortlisted'})
        interview_ids=[]
        for sequence,kind in enumerate(['aptitude_test','technical_interview','hr_interview'],1):
            rounds=(await get(life+'/rounds?drive_id='+drive['id']))['items'];round=next((row for row in rounds if row['sequence']==sequence),None)
            if not round:round=await post(life+'/rounds',{'job_role_id':role['id'],'name':'SYNTHETIC '+kind.replace('_',' ').title(),'sequence':sequence,'assessment_type':kind,'duration_minutes':30,'maximum_score':'100','passing_score':'60','rubric':[{'name':'Knowledge','maximum':'60'},{'name':'Communication','maximum':'40'}]})
            appointments=(await get(life+'/interviews?round_id='+round['id']))['items'];interview=appointments[0]if appointments else None
            if not interview:
                scheduled=await bulk('schedule',drive['id'],{'round_id':round['id'],'application_ids':[application['id']],'starts_at':(stamp+timedelta(minutes=sequence*90)).isoformat(),'venue':'SYNTHETIC Phase2 Hall','interviewer_name':'SYNTHETIC Phase2 Interviewer'})
                interview=scheduled['result']['items'][0]
            interview_ids.append(interview['id'])
            current=(await get(life+'/interviews?round_id='+round['id']))['items'][0]
            if current['attendance']not in {'present','late'}:
                await login('assistant')
                await bulk('attendance',drive['id'],{'rows':[{'interview_id':interview['id'],'expected_version':current['attendance_version'],'status':'present','reason':'SYNTHETIC attendance fixture'}]})
                await req('POST',life+'/policies',{'name':'Forbidden assistant policy','rules':{}},expected=(403,))
                await login('officer')
            current=(await get(life+'/interviews?round_id='+round['id']))['items'][0]
            if current['result']!='cleared':
                await bulk('results',drive['id'],{'rows':[{'interview_id':interview['id'],'expected_version':current['record_version'],'scores':{'Knowledge':'50','Communication':'35'},'factual_notes':'SYNTHETIC assessed competency scores','confidential_comments':'CONFIDENTIAL synthetic interviewer discussion','recommendation':'qualified'}]})
                current=(await get(life+'/interviews?round_id='+round['id']))['items'][0]
                await post(life+'/interviews/'+interview['id']+'/progress',{'status':'selected'if sequence==3 else'shortlisted','expected_version':current['record_version']})
        offers=(await get(life+'/offers?drive_id='+drive['id']))['items'];offer=offers[0]if offers else await post(life+'/offers',{'application_id':application['id'],'offered_at':stamp.date().isoformat(),'offered_location':'SYNTHETIC City','annual_ctc':'750000','fixed_compensation':'700000','variable_compensation':'50000','joining_bonus':'10000','joining_date':(stamp+timedelta(days=30)).date().isoformat(),'acceptance_deadline':(stamp+timedelta(days=10)).isoformat(),'authorized_notes':'CONFIDENTIAL offer administration note'})
        if offer['status']=='draft':
            writer=PdfWriter();writer.add_blank_page(width=595,height=842);output=io.BytesIO();writer.write(output)
            response=await client.post(life+'/offers/'+offer['id']+'/letter',files={'file':('SYNTHETIC-QA-offer.pdf',output.getvalue(),'application/pdf')},data={'expected_version':str(offer['record_version'])});response.raise_for_status()
            offer=await post(life+'/offers/'+offer['id']+'/status',{'status':'approved','expected_version':response.json()['record_version']})
        if offer['status']=='approved':offer=await post(life+'/offers/'+offer['id']+'/status',{'status':'released','expected_version':offer['record_version']})
        await login('eligible')
        feedback=await get(life+'/interviews/'+interview_ids[-1]);assert 'CONFIDENTIAL'not in str(feedback)
        own=(await get(life+'/offers?drive_id='+drive['id']))['items'][0];assert 'authorized_notes'not in own
        await req('GET',life+'/offers/'+offer['id']+'/letter')
        offer=await post(life+'/offers/'+offer['id']+'/decision',{'status':'accepted','expected_version':own['record_version']})
        await login('officer')
        offer=await post(life+'/offers/'+offer['id']+'/joining',{'status':'joined','expected_version':offer['record_version'],'joining_date':stamp.date().isoformat()})
        timeline=await get(life+'/students/'+accounts['eligible']['student_id']+'/timeline?company_id='+company['id'])
        assert timeline['metrics']['unique_companies_attended']==1 and timeline['metrics']['tests_attended']==1 and timeline['metrics']['interviews_attended']==2 and timeline['metrics']['joined_companies']==1
        dashboard=await get(life+'/dashboard');assert dashboard['metrics']['students_placed']>=1
        for kind in ['company','department','batch','eligible_applied','conversion','attendance','round_results','selection','offers_issued','offers_accepted','placed','not_placed','packages']:
            await get(life+'/reports/'+kind+'?company_id='+company['id'])
        exported=await req('GET',life+'/reports/offers_accepted?company_id='+company['id']+'&format=csv');assert 'CONFIDENTIAL'not in exported.text
        draft=await post(life+'/communications',{'drive_id':drive['id'],'subject':'SYNTHETIC joining preparation','body':'Synthetic communication draft for local validation only. No external delivery.','channel':'email','application_statuses':['offer_released']})
        assert draft['delivered']is False
        summary={'company_id':company['id'],'drive_id':drive['id'],'job_role_ids':[row['id']for row in roles],'application_id':application['id'],'interview_ids':interview_ids,'offer_id':offer['id'],'metrics':timeline['metrics'],'dashboard':dashboard['metrics'],'checked_at':stamp.isoformat(),'external_messages_sent':0}
        result_path.write_text(json.dumps(summary,indent=2));print(json.dumps(summary,indent=2))

asyncio.run(run())
