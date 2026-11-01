import csv
import io
import pytest
from .conftest import sign_in,ident
from .test_student360 import post,grading,degree,semester,subject,attempt,BASE

pytestmark=pytest.mark.asyncio
ROOT='/api/v1/student-directory'

async def test_recruitment_board_is_drive_and_cohort_scoped(client):
    from .test_operations_1b import eligible_student,recruiting_setup
    await eligible_student(client)
    *_,drive,role=await recruiting_setup(client)
    response=await client.post(ROOT+'/board',json={'drive_id':drive['id']})
    assert response.status_code==200,response.text
    board=response.json()
    assert len(board['columns'])==7
    assert board['columns'][0]['total']==2
    assert all(not row['allowed_transitions'] for row in board['columns'][0]['items'])
    assert all(column['total']==0 for column in board['columns'][1:])
    filtered=await client.post(ROOT+'/board',json={'drive_id':drive['id'],'q':'Foreign'})
    assert all(column['total']==0 for column in filtered.json()['columns'])
    missing=await client.post(ROOT+'/board',json={'drive_id':ident('foreign-drive')})
    assert missing.status_code==404
    await sign_in(client,'student')
    assert (await client.post(ROOT+'/board',json={'drive_id':drive['id']})).status_code==403
    application=await post(client,'/api/v1/operations/job-roles/'+role['id']+'/apply',{})
    await sign_in(client)
    populated=await post(client,ROOT+'/board',{'drive_id':drive['id']})
    assert populated['columns'][0]['total']==1
    assert populated['columns'][1]['items'][0]['application_id']==application['id']
    assert 'shortlisted' in populated['columns'][1]['items'][0]['allowed_transitions']
    rejected=await client.post('/api/v1/lifecycle/applications/'+application['id']+'/status',json={'status':'selected','expected_version':application['record_version']})
    assert rejected.status_code in {409,422}
    assert (await post(client,ROOT+'/board',{'drive_id':drive['id']}))['columns'][4]['total']==0

async def test_directory_nested_filters_sort_and_reviewed_xlsx(client):
    from openpyxl import load_workbook
    await sign_in(client)
    result=await query(client,filters={'op':'or','children':[{'field':'name','operator':'contains','value':'Own'},{'field':'cgpa','operator':'gte','value':9}]},sorts=[{'field':'name','direction':'desc'},{'field':'roll_number','direction':'asc'}])
    assert result['total']==1
    invalid=await client.post(ROOT+'/query',json={'filters':{'field':'government_identifier','operator':'not_empty'}})
    assert invalid.status_code==422
    snapshot=await post(client,ROOT+'/snapshots',{})
    response=await client.post(ROOT+'/export',json={'snapshot_id':snapshot['id'],'format':'xlsx','columns':['roll_number','name']})
    assert response.status_code==200,response.text
    workbook=load_workbook(io.BytesIO(response.content),read_only=True)
    rows=list(workbook.active.values)
    assert rows[0]==('roll_number','name') and len(rows)==3
    workbook.close()
    assert (await client.post(ROOT+'/export',json={'snapshot_id':snapshot['id'],'columns':['government_identifier']})).status_code==422

async def test_directory_shared_views_and_reviewed_status_permissions(client):
    await sign_in(client)
    shared=await post(client,ROOT+'/saved-searches',{'name':'Shared workspace','shared':True,'state':{'view':'grid','grid_layout':{'density':'compact'}}})
    preview=await post(client,ROOT+'/status/preview',{'selection':{'student_ids':[ident('own')]},'status':'passed'})
    assert len(preview['changes'])==1
    assert (await query(client))['items'][0]['status']=='active'
    confirm=await client.post('/api/v1/grids/students/edits/'+preview['token']+'/confirm',json={})
    assert confirm.status_code==200,confirm.text
    assert next(row for row in (await query(client))['items'] if row['id']==ident('own'))['status']=='passed'
    assert (await client.post(ROOT+'/status/preview',json={'selection':{'student_ids':[ident('own')]},'status':'archived'})).status_code==422
    await sign_in(client,'assistant')
    views=(await client.get(ROOT+'/saved-searches')).json()['items']
    assert any(row['id']==shared['id'] and row['shared'] and not row['owned'] for row in views)
    assert (await client.delete(ROOT+'/saved-searches/'+shared['id'])).status_code==404
    assert (await client.post(ROOT+'/saved-searches',json={'name':'Not allowed','shared':True,'state':{}})).status_code==403
    assert (await client.post(ROOT+'/status/preview',json={'selection':{'student_ids':[ident('own')]},'status':'active'})).status_code==403
    recipients=await post(client,ROOT+'/recipients',{'student_ids':[ident('own')]})
    assert recipients['student_ids']==[ident('own')]

async def test_bulk_verification_requires_review_and_rolls_back_on_conflict(client):
    await sign_in(client)
    first=await post(client,BASE+'/skills',{'name':'Review one','proficiency':'advanced'})
    second=await post(client,BASE+'/skills',{'name':'Review two','proficiency':'advanced'})
    review=await post(client,ROOT+'/verification/preview',{'section':'skills','selection':{'student_ids':[ident('own')]}})
    assert review['count']==2
    assert all('student_name' in item and 'values' in item for item in review['items'])
    changed=await client.patch(BASE+'/skills/'+second['id']+'?expected_version='+str(second['record_version']),json={'name':'Changed after review'})
    assert changed.status_code==200,changed.text
    conflict=await client.post(ROOT+'/verification/'+review['token']+'/confirm',json={'record_ids':[first['id'],second['id']]})
    assert conflict.status_code==409,conflict.text
    records=(await client.get(BASE+'/skills')).json()['items']
    assert all(row['verification']!='verified' for row in records)
    fresh=await post(client,ROOT+'/verification/preview',{'section':'skills','selection':{'student_ids':[ident('own')]}})
    confirmed=await post(client,ROOT+'/verification/'+fresh['token']+'/confirm',{'record_ids':[first['id'],second['id']]})
    assert confirmed['verified']==2 and not confirmed['already_committed']
    replay=await post(client,ROOT+'/verification/'+fresh['token']+'/confirm',{'record_ids':[first['id'],second['id']]})
    assert replay['already_committed']
    await sign_in(client,'assistant')
    assert (await client.post(ROOT+'/verification/preview',json={'section':'skills','selection':{'student_ids':[ident('own')]}})).status_code==403

async def query(client,**values):
    r=await client.post(ROOT+'/query',json=values)
    assert r.status_code==200,r.text
    return r.json()

async def test_current_city_combined_saved_filter_is_scoped_and_private(client):
    await sign_in(client)
    await post(client,BASE+'/addresses',{'address_type':'current','line1':'Synthetic street','city':' Hyderabad ','country':'India'})
    await post(client,BASE+'/addresses',{'address_type':'permanent','line1':'Synthetic street','city':'Pune','country':'India'})
    await post(client,BASE+'/skills',{'name':'Python','proficiency':'advanced'})
    state={'cities':['hyderabad'],'skills':['Python'],'residence':[]}
    result=await query(client,**state)
    assert result['total']==1 and result['items'][0]['id']==ident('own')
    assert (await query(client,cities=['Pune']))['total']==0
    assert (await query(client,**{**state,'cities':['Unknown']}))['total']==0
    saved=await post(client,ROOT+'/saved-searches',{'name':'City and skill','state':state})
    assert saved['state']['cities']==['hyderabad']
    options=(await client.get(ROOT+'/options')).json()
    assert 'Hyderabad' in options['cities'] and 'Pune' not in options['cities']
    response=await client.put('/api/v1/student-field-permissions',json={'role':'assistant','section':'addresses','field':'city','can_edit':False,'privacy':'confidential'})
    assert response.status_code==200,response.text
    await sign_in(client,'assistant')
    assert (await client.get(ROOT+'/options')).json()['cities']==[]
    assert (await client.post(ROOT+'/query',json=state)).status_code==403

async def test_selected_contact_export_preserves_order_and_officer_authorization(client):
    from openpyxl import load_workbook
    await sign_in(client)
    await post(client,BASE+'/contacts',{'contact_type':'email','value':'secondary@example.test','is_primary':False})
    await post(client,BASE+'/contacts',{'contact_type':'email','value':'primary@example.test','is_primary':True})
    await post(client,BASE+'/contacts',{'contact_type':'phone','value':'+919876543210','is_primary':True})
    payload={'student_ids':[ident('own')],'columns':['email','roll_number','phone','cgpa']}
    for fmt in ['csv','xlsx']:
        response=await client.post(ROOT+'/export',json={**payload,'format':fmt})
        assert response.status_code==200,response.text
        if fmt=='csv':rows=list(csv.reader(io.StringIO(response.content.decode('utf-8-sig'))))
        else:rows=list(load_workbook(io.BytesIO(response.content)).active.values)
        assert list(rows[0])==payload['columns']
        assert rows[1][0]=='primary@example.test' and rows[1][1]=='A1'
        assert rows[1][2]=="'+919876543210"  # formula-safe spreadsheet text
    default=await client.post(ROOT+'/export',json={'student_ids':[ident('own')]})
    assert 'primary@example.test' not in default.text
    await sign_in(client,'assistant')
    assert (await client.post(ROOT+'/export',json=payload)).status_code==403

async def test_directory_unknowns_scoping_filters_and_aggregate_boundaries(client):
    await sign_in(client)
    scheme=await grading(client); d=await degree(client,scheme);sem=await semester(client,d)
    await attempt(client,await subject(client,sem),points='8')
    await post(client,BASE+'/skills',{'name':'Python','proficiency':'advanced'})
    await post(client,BASE+'/skills',{'name':'SQL','proficiency':'advanced'})
    await post(client,BASE+'/contacts',{'contact_type':'email','value':'special@example.test'})
    await post(client,BASE+'/qualifications',{'qualification_type':'class10','institution_name':'SSC','percentage':'80'})
    data=await query(client,size=1)
    assert data['total']==2 and data['overall']['total']==2
    assert data['overall']['active']==2
    assert data['overall']['departments']==0 and data['overall']['batches']==0
    assert (await query(client,q='Foreign'))['overall']==data['overall']
    assert (await query(client,student_status=['passed']))['total']==0
    assert (await client.post(ROOT+'/query',json={'student_status':['invalid']})).status_code==422
    for breakdown in data['insights']['breakdowns'].values():
        assert sum(item['count'] for item in breakdown)==2
    assert sum(b['count'] for b in data['insights']['cgpa'])==2
    assert {b['key']:b['count'] for b in data['insights']['cgpa']}['8_9']==1
    assert {b['key']:b['count'] for b in data['insights']['cgpa']}['missing']==1
    assert data['insights']['skills'][0]['count']==1
    filtered=await query(client,skills=['python','sql'],skill_mode='all',min_cgpa='8',max_cgpa='8',min_class10=75,backlog_state='none')
    assert filtered['total']==1 and filtered['items'][0]['active_backlogs']==0
    assert (await query(client,skills=['python','missing'],skill_mode='all'))['total']==0
    assert (await query(client,skills=['python','missing'],skill_mode='any'))['total']==1
    assert (await query(client,q='special@example.test'))['total']==1
    assert (await query(client,q='Python'))['total']==1
    assert (await query(client,backlog_state='unknown'))['total']==1
    assert (await query(client,cgpa_band='missing'))['total']==1
    assert (await query(client,q='Foreign'))['total']==0
    for view in ['grid','cards','compact','board','analytics','360']:
        assert (await query(client,view=view,size=1))['total']==2
    assert (await client.post(ROOT+'/query',json={'min_cgpa':8,'max_cgpa':7})).status_code==422

async def test_frozen_selection_export_compare_and_saved_search_ownership(client):
    await sign_in(client)
    state={'q':'Student','view':'cards','columns':['student','academics'],'size':1}
    snap=await post(client,ROOT+'/snapshots',state)
    assert snap['count']==2 and 'ids' not in snap
    selected={'snapshot_id':snap['id']}
    comparison=await post(client,ROOT+'/compare',selected)
    assert len(comparison['items'])==2 and 'identity-details' not in str(comparison)
    r=await client.post(ROOT+'/export',json=selected)
    assert r.status_code==200,r.text
    rows=list(csv.reader(io.StringIO(r.content.decode('utf-8-sig'))))
    assert len(rows)==3 and not {'aadhaar_number','phone','email','guardians'} & set(rows[0])
    saved=await post(client,ROOT+'/saved-searches',{'name':'Python prospects','state':state})
    assert (await client.patch(ROOT+'/saved-searches/'+saved['id'],json={'name':'Renamed'})).status_code==200
    await sign_in(client,'assistant')
    assert (await client.get(ROOT+'/saved-searches')).json()['items']==[]
    assert (await client.delete(ROOT+'/saved-searches/'+saved['id'])).status_code==404
    assert (await client.post(ROOT+'/export',json=selected)).status_code==404
    r=await client.post(ROOT+'/export',json={'student_ids':[ident('own')]})
    assert r.status_code==200,r.text
    await sign_in(client,'student')
    for path,payload in [('/query',{}),('/compare',{'student_ids':[ident('own'),ident('peer')]}),('/export',{'student_ids':[ident('own')]}),('/snapshots',{})]:
        assert (await client.post(ROOT+path,json=payload)).status_code==403
    await sign_in(client)
    assert (await client.post(ROOT+'/compare',json={'student_ids':[ident('own'),ident('foreign')]})).status_code==404
    assert (await client.delete(ROOT+'/saved-searches/'+saved['id'])).status_code==200

async def test_all_filter_groups_use_real_related_records(client,tmp_path,monkeypatch):
    from backend.app.core import settings
    from pypdf import PdfWriter
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    await sign_in(client)
    await client.patch(BASE+'?expected_version=1',json={'current_year':3,'current_semester':6,'accommodation_type':'hosteller','branch':'CSE'})
    d=await degree(client,await grading(client));s=await semester(client,d)
    await attempt(client,await subject(client,s),points='8')
    for kind in ['class10','class12','diploma']:
        await post(client,BASE+'/qualifications',{'qualification_type':kind,'institution_name':'School','percentage':'80','education_gap_months':0})
    await post(client,BASE+'/skills',{'name':'Python','proficiency':'expert'})
    await post(client,BASE+'/certifications',{'title':'Cloud Certified','issuer':'Test'})
    await post(client,BASE+'/placement-preferences',{'preferred_roles':'Developer, QA Engineer','preferred_locations':'Hyderabad','relocation_willing':True})
    await post(client,BASE+'/internships',{'employer':'Example','position':'Developer','start_date':'2025-01-01'})
    pdf=PdfWriter();pdf.add_blank_page(100,100);buffer=io.BytesIO();pdf.write(buffer)
    r=await client.post(BASE+'/documents',files={'file':('resume.pdf',buffer.getvalue(),'application/pdf')},data={'document_type_code':'resume'})
    assert r.status_code in {200,201},r.text
    filters={'q':'Own','branches':['CSE'],'study_years':[3],'semesters':[6],'min_cgpa':8,'max_cgpa':8,
        'min_class10':75,'min_class12':75,'min_diploma':75,'backlogs_min':0,'backlogs_max':0,'backlog_state':'none',
        'backlog_history':'none','education_gap':'none','skills':['Python'],'skill_mode':'all','certifications':['Cloud Certified'],
        'placement_status':['not_assessed'],'preferred_roles':['QA Engineer'],'preferred_locations':['Hyderabad'],'relocation':'yes',
        'internship':'yes','min_completion':20,'max_completion':100,'residence':['hosteller'],'documents':'pending'}
    result=await query(client,**filters)
    assert result['total']==1 and result['items'][0]['id']==ident('own')
    for changed in [{'residence':['day_scholar']},{'internship':'none'},{'documents':'verified'},{'relocation':'no'},{'education_gap':'has'}]:
        assert (await query(client,**{**filters,**changed}))['total']==0

async def test_readiness_is_published_evaluation_based_and_changes_make_it_stale(client):
    from .test_operations_1b import eligible_student,recruiting_setup,ROOT as OPS
    await eligible_student(client)
    *_,role=await recruiting_setup(client)
    await post(client,OPS+'/rule-versions/'+role['rule']['id']+'/evaluate',{})
    result=await query(client)
    assert result['overall']['ready']==1 and result['insights']['readiness']['ready']==1
    assert (await query(client,readiness='ready'))['total']==1
    await post(client,BASE+'/skills',{'name':'Changed after evaluation','proficiency':'advanced'})
    assert (await query(client,readiness='ready'))['total']==0
    assert (await query(client))['overall']['ready']==0

async def test_cgpa_buckets_are_disjoint_and_snapshot_membership_is_frozen(client):
    await sign_in(client);scheme=await grading(client)
    for n,cgpa in enumerate(['7.499','7.5','8','9','10']):
        student=await post(client,'/api/v1/students',{'first_name':'Boundary '+str(n),'roll_number':'B'+str(n),'university_registration_number':'BR'+str(n)})
        d=await post(client,f"/api/v1/students/{student['id']}/degrees",{'university':'University','grading_scheme_id':scheme['id'],'start_year':2022,'expected_end_year':2026})
        await post(client,f"/api/v1/students/{student['id']}/semesters",{'degree_enrollment_id':d['id'],'number':1,'academic_year':'2022','cgpa':cgpa})
    result=await query(client,size=1)
    buckets={b['key']:b['count'] for b in result['insights']['cgpa']}
    assert buckets=={'9_10':2,'8_9':1,'7_5_8':1,'below_7_5':1,'other_scale':0,'missing':2}
    snapshot=await post(client,ROOT+'/snapshots',{'q':'Boundary'})
    await post(client,'/api/v1/students',{'first_name':'Boundary later','roll_number':'BNEW','university_registration_number':'BRNEW'})
    response=await client.post(ROOT+'/export',json={'snapshot_id':snapshot['id']})
    assert response.status_code==200 and response.headers['X-Export-Count']=='5'
    assert (await query(client,q='Boundary'))['total']==6

async def test_directory_shortlisting_reuses_eligibility_and_officer_override_rules(client):
    from .test_operations_1b import eligible_student,recruiting_setup,ROOT as OPS
    await eligible_student(client);*_,role=await recruiting_setup(client)
    shortlist=await post(client,OPS+'/shortlists',{'name':'Directory draft','job_role_id':role['id'],'rule_version_id':role['rule']['id'],'student_ids':[ident('own')]})
    await sign_in(client,'assistant')
    response=await client.post(ROOT+'/shortlist',json={'shortlist_id':shortlist['id'],'expected_version':shortlist['record_version'],'selection':{'student_ids':[ident('peer')]}})
    assert response.status_code==403
    await sign_in(client)
    response=await client.post(ROOT+'/shortlist',json={'shortlist_id':shortlist['id'],'expected_version':shortlist['record_version'],'selection':{'student_ids':[ident('peer')]},'override_reason':'Officer review of incomplete imported records'})
    assert response.status_code==200,response.text
    assert response.json()['added']==1


@pytest.mark.parametrize('policy,expected',[('latest',6),('best',9)])
async def test_attempt_fold_preserves_best_latest_and_backlog_history(client,policy,expected):
    await sign_in(client)
    scheme=await grading(client,policy);d=await degree(client,scheme);sem=await semester(client,d)
    course=await subject(client,sem)
    await attempt(client,course,number=1,passed=False)
    await attempt(client,course,number=2,points='9')
    await attempt(client,course,number=3,points='6')
    data=await query(client,q='Own')
    row=data['items'][0]
    assert float(row['cgpa'])==expected
    assert row['active_backlogs']==0 and row['historical_backlogs']==1


async def test_intake_creation_updates_totals_and_name_and_id_search(client):
    import uuid
    await sign_in(client)
    initial=(await client.post(ROOT+'/query',json={})).json()['overall']['total']
    created=[]
    for number,(first,last) in enumerate([('Sai','Satish'),('Meera','Sharma'),('Rahul','Kumar')]):
        draft=str(uuid.uuid4())
        payload={'master':{'first_name':first,'last_name':last,'expected_graduation_year':2026+number,'roll_number':f'AUDIT-{number}','university_registration_number':f'REG-AUDIT-{number}'},'sections':{}}
        saved=await client.put('/api/v1/student-intake/drafts/'+draft,json={'expected_version':0,'payload':payload})
        assert saved.status_code==200,saved.text
        published=await client.post('/api/v1/student-intake/drafts/'+draft+'/submit',params={'expected_version':saved.json()['record_version']})
        assert published.status_code==201,published.text
        created.append(published.json()['student_id'])
        master=(await client.get('/api/v1/students/'+created[-1])).json()
        assert master['admission_mode']=='regular'
        assert master['lateral_entry_flag'] is False
        assert master['transfer_status']=='none'
        totals=(await client.post(ROOT+'/query',json={})).json()
        assert totals['overall']['total']==initial+number+1
    for term,expected in [('saisatish',{created[0]}),(' Sai   Satish ',{created[0]}),('Satish Sai',{created[0]}),('MEERA SHARMA',{created[1]}),('rahulkumar',{created[2]}),('AUDIT-0',{created[0]}),('REG-AUDIT-1',{created[1]}),(created[2],{created[2]}),('Sai Satish, Meera Sharma',{created[0],created[1]})]:
        response=await client.post(ROOT+'/query',json={'q':term})
        assert response.status_code==200,response.text
        assert {row['id'] for row in response.json()['items']}==expected,term
        assert response.json()['overall']['total']==initial+3
    assert (await client.post(ROOT+'/query',json={'q':'%'})).json()['total']==0

    years=await client.post(ROOT+'/query',json={'graduation_years':[2026,2028],'q':'AUDIT-'})
    assert years.status_code==200,years.text
    assert {row['id'] for row in years.json()['items']}=={created[0],created[2]}
    assert 2028 in (await client.get(ROOT+'/options')).json()['graduation_years']
    assert (await client.post(ROOT+'/query',json={'graduation_years':[1800]})).status_code==422

async def test_bulk_verification_includes_subject_attempt_results(client):
    await sign_in(client)
    scheme=await grading(client,'latest'); enrollment=await degree(client,scheme)
    term=await semester(client,enrollment); course=await subject(client,term)
    result=await attempt(client,course,number=1,points='8')
    for section,record in [('attempts',result)]:
        preview=await client.post(ROOT+'/verification/preview',json={'section':section,'selection':{'student_ids':[ident('own')]}})
        assert preview.status_code==200,preview.text
        payload=preview.json()
        assert any(row['id']==record['id'] for row in payload['items'])
        confirm=await client.post(ROOT+'/verification/'+payload['token']+'/confirm',json={'record_ids':[record['id']]})
        assert confirm.status_code==200,confirm.text
