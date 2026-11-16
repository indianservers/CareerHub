import io
import pytest
from openpyxl import Workbook, load_workbook
from .conftest import sign_in
from .test_student360 import post

pytestmark = pytest.mark.asyncio
ROOT = '/api/v1/students'

def workbook(tables):
    book = Workbook(); book.remove(book.active)
    for name, rows in tables.items():
        sheet = book.create_sheet(name)
        for row in rows: sheet.append(row)
    buffer = io.BytesIO(); book.save(buffer); return buffer.getvalue()

async def preview(client, tables):
    response = await client.post(ROOT+'/import/preview', files={'file': ('students.xlsx', workbook(tables))})
    assert response.status_code == 200, response.text
    return response.json()

async def test_complete_template_and_all_profile_sections_masked_exports(client):
    await sign_in(client)
    response = await client.get(ROOT+'/import/template')
    assert response.status_code == 200, response.text
    template = load_workbook(io.BytesIO(response.content))
    from backend.app.student360.exchange import SHEETS
    assert set(SHEETS) <= set(template.sheetnames) and 'Catalog' in template.sheetnames
    assert len(SHEETS) == 26 and template['Student master'].freeze_panes
    tables = {
        'Student master': [['student_code','first_name','roll_number','university_registration_number'], ['EX-1','Synthetic Example','EX1','REGEX1']],
        'Identity': [['student_code','record_key','aadhaar_number','apaar_id'], ['EX-1','identity','123456789012','001234567890']],
        'Addresses': [['student_code','record_key','address_type','line1','city','country'], ['EX-1','permanent','permanent','Example street','Vijayawada','India']],
        'Guardians': [['student_code','record_key','relationship','name','phone'], ['EX-1','father','father','Example Parent','9000000001']],
        'Projects': [['student_code','record_key','title'], ['EX-1','project','Synthetic Project']],
        'Project members': [['student_code','record_key','project_key','member_name','contribution'], ['EX-1','member','project','Team member','Development']],
        'Languages': [['student_code','record_key','language','proficiency'], ['EX-1','telugu','Telugu','native']],
        'Internships': [['student_code','record_key','employer','position','start_date'], ['EX-1','intern','Example Employer','Developer','2025-01-01']],
    }
    job = await preview(client,tables)
    assert not job['errors'] and not job['summary']['conflicts'], job
    assert '123456789012' not in str(job) and 'XXXX XXXX 9012' in str(job)
    result = await post(client,ROOT+'/import/commit',{'job_id':job['id']})
    assert result['status'] == 'committed' and result['summary']['committed_rows'] == 8
    response = await client.post(ROOT+'/export',json={'student_codes':['EX-1'],'full_profile':True})
    assert response.status_code == 200, response.text
    book=load_workbook(io.BytesIO(response.content))
    assert book['identity-details']['B2'].value == 'XXXX XXXX 9012'
    assert not any('123456789012' in str(cell.value) for sheet in book for row in sheet for cell in row)
    for format in ['xlsx','csv']:
        response=await client.post(ROOT+'/export',json={'student_codes':['EX-1'],'format':format,'fields':{'identity-details':['aadhaar_number','apaar_id']}})
        assert response.status_code == 200
        if format=='csv': assert '123456789012' not in response.text and 'XXXX XXXX 9012' in response.text
    history=(await client.get(ROOT+'/import/history')).json()
    assert '123456789012' not in str(history)
    owner=(await client.get(ROOT+'?q=EX-1')).json()['items'][0]
    response=await client.post('/api/v1/student-directory/export',json={'student_ids':[owner['id']],'full_profile':True,'format':'xlsx'})
    assert response.status_code==200, response.text
    await sign_in(client,'assistant')
    assert (await client.post(ROOT+'/export',json={'full_profile':True})).status_code==403
    assert (await client.post(ROOT+'/import/review',json={'job_id':job['id'],'decisions':{}})).status_code==403
    await sign_in(client,'student')
    assert (await client.get(ROOT+'/import/template')).status_code==403

async def test_duplicate_merge_requires_decision_preserves_blanks_and_is_idempotent(client):
    await sign_in(client)
    owner=await post(client,ROOT,{'student_code':'MERGE-1','first_name':'Original','last_name':'Kept','roll_number':'MERGE1','university_registration_number':'REGMERGE1'})
    await post(client,ROOT+'/'+owner['id']+'/guardians',{'relationship':'father','name':'Existing father','phone':'9000000001'})
    tables={
        'Student master':[['student_code','first_name','last_name','roll_number','university_registration_number','nationality'],['MERGE-1','Changed',None,'MERGE1','REGMERGE1','Indian']],
        'Guardians':[['student_code','record_key','relationship','name','phone','occupation'],['MERGE-1','father','father','New father','9000000002','Engineer']],
    }
    job=await preview(client,tables)
    assert len(job['summary']['conflicts'])==2 and job['errors']==[]
    assert (await client.post(ROOT+'/import/commit',json={'job_id':job['id']})).status_code==409
    decisions={'Student master:2':{'action':'fill_empty'},'Guardians:2':{'action':'overwrite'}}
    reviewed=await post(client,ROOT+'/import/review',{'job_id':job['id'],'decisions':decisions})
    assert reviewed['errors']==[] and not reviewed['summary']['conflicts'], reviewed
    result=await post(client,ROOT+'/import/commit',{'job_id':job['id']})
    assert result['summary']['updated']==2 and result['summary']['created']==0
    master=(await client.get(ROOT+'/'+owner['id'])).json()
    assert master['first_name']=='Original' and master['last_name']=='Kept' and master['nationality']=='Indian'
    guardians=(await client.get(ROOT+'/'+owner['id']+'/guardians')).json()['items']
    assert len(guardians)==1 and guardians[0]['name']=='New father'
    again=await post(client,ROOT+'/import/commit',{'job_id':job['id']})
    assert again['summary']==result['summary']

async def test_duplicate_alias_email_matching_and_skip_student(client):
    await sign_in(client)
    owner=await post(client,ROOT,{'student_code':'MATCH-1','first_name':'Existing','roll_number':'MATCH1','university_registration_number':'REGMATCH1'})
    await post(client,ROOT+'/'+owner['id']+'/contacts',{'contact_type':'email','value':'test@example.local','label':'Personal'})
    tables={
        'Student master':[['student_code','first_name','roll_number','university_registration_number'],['NEWCODE','Incoming','MATCH2','REGMATCH2']],
        'Contacts':[['student_code','record_key','contact_type','value'],['NEWCODE','mail','email','TEST@example.local']],
        'Skills':[['student_code','record_key','name','proficiency'],['NEWCODE','python','Python','advanced']],
    }
    job=await preview(client,tables)
    assert job['summary']['conflicts'][0]['student_code']=='NEWCODE'
    reviewed=await post(client,ROOT+'/import/review',{'job_id':job['id'],'decisions':{'Student master:2':{'action':'skip'}}})
    assert not reviewed['summary']['conflicts'] and not reviewed['errors']
    result=await post(client,ROOT+'/import/commit',{'job_id':job['id']})
    assert result['summary']['skipped']==3 and result['summary']['committed_rows']==0
    assert (await client.get(ROOT+'?q=NEWCODE')).json()['total']==0

async def test_stale_merge_and_formula_workbook_rejected(client):
    await sign_in(client)
    owner=await post(client,ROOT,{'student_code':'STALE1','first_name':'Original','roll_number':'STALE1','university_registration_number':'REGSTALE1'})
    tables={'Student master':[['student_code','first_name','roll_number','university_registration_number'],['STALE1','Incoming','STALE1','REGSTALE1']]}
    job=await preview(client,tables)
    response=await client.patch(ROOT+'/'+owner['id']+'?expected_version='+str(owner['record_version']),json={'first_name':'Other edit'})
    assert response.status_code==200, response.text
    result=await client.post(ROOT+'/import/review',json={'job_id':job['id'],'decisions':{'Student master:2':{'action':'overwrite'}}})
    assert result.status_code==409
    response=await client.post(ROOT+'/import/preview',files={'file':('formula.xlsx',workbook({'Skills':[['student_code','record_key','name','proficiency'],['STALE1','formula','=1+1','advanced']]}))})
    assert response.status_code==422 and 'Formula' in response.text

async def test_ambiguous_identifiers_require_target_and_tenant_checks(client):
    await sign_in(client)
    first=await post(client,ROOT,{'student_code':'A1','first_name':'One','roll_number':'AA1','university_registration_number':'REGA1'})
    await post(client,ROOT,{'student_code':'A2','first_name':'Two','roll_number':'AA2','university_registration_number':'REGA2'})
    job=await preview(client,{'Student master':[['student_code','first_name','roll_number','university_registration_number','nationality'],['ALIAS','Incoming','AA1','REGA2','Indian']]})
    conflict=job['summary']['conflicts'][0]
    assert len(conflict['candidates'])==2
    invalid=await post(client,ROOT+'/import/review',{'job_id':job['id'],'decisions':{'Student master:2':{'action':'fill_empty','target_id':'00000000-0000-0000-0000-000000000001'}}})
    assert invalid['errors']
    valid=await post(client,ROOT+'/import/review',{'job_id':job['id'],'decisions':{'Student master:2':{'action':'fill_empty','target_id':first['id']}}})
    assert not valid['errors'] and not valid['summary']['conflicts'],valid
    committed=await post(client,ROOT+'/import/commit',{'job_id':job['id']})
    assert committed['status']=='committed' and committed['summary']['updated']==1
    master=(await client.get(ROOT+'/'+first['id'])).json()
    assert master['roll_number']=='AA1' and master['nationality']=='Indian'

async def test_change_after_merge_review_blocks_entire_commit(client):
    await sign_in(client)
    owner=await post(client,ROOT,{'student_code':'V1','first_name':'Before','roll_number':'VV1','university_registration_number':'REGVV1'})
    job=await preview(client,{'Student master':[['student_code','first_name','roll_number','university_registration_number'],['V1','From Excel','VV1','REGVV1'],['V2','New student','VV2','REGVV2']]})
    reviewed=await post(client,ROOT+'/import/review',{'job_id':job['id'],'decisions':{'Student master:2':{'action':'overwrite'}}})
    assert reviewed['errors']==[]
    response=await client.patch(ROOT+'/'+owner['id']+'?expected_version='+str(owner['record_version']),json={'first_name':'Concurrent edit'})
    assert response.status_code==200
    result=await client.post(ROOT+'/import/commit',json={'job_id':job['id']})
    assert result.status_code==409
    assert (await client.get(ROOT+'?q=V2')).json()['total']==0
    assert (await client.get(ROOT+'/'+owner['id'])).json()['first_name']=='Concurrent edit'


async def test_bulk_school_results_from_downloaded_excel(client):
    await sign_in(client)
    response = await client.get(ROOT+'/import/template')
    book = load_workbook(io.BytesIO(response.content))
    for i in range(20):
        code = f'SCHOOL-{i:03}'
        await post(client, ROOT, {'student_code':code,'first_name':f'Mock Student {i}','roll_number':code,'university_registration_number':'REG-'+code})
        for title, marks in [('Class 10',450),('Class 12',475)]:
            values = {'student_code':code,'record_key':'school','institution_name':'Mock School','marks_obtained':marks,'maximum_marks':500,'passing_year':2022 if title=='Class 10' else 2024}
            book[title].append([values.get(c.value) for c in book[title][1]])
    output = io.BytesIO(); book.save(output)
    response = await client.post(ROOT+'/import/preview', files={'file':('school-results.xlsx',output.getvalue())})
    assert response.status_code == 200, response.text
    job = response.json()
    assert job['errors'] == [] and job['summary']['conflicts'] == [], job
    assert job['summary']['created'] == 40
    result = await post(client,ROOT+'/import/commit',{'job_id':job['id']})
    assert result['summary']['committed_rows'] == 40
    for i in range(20):
        owner = (await client.get(ROOT+f'?q=SCHOOL-{i:03}')).json()['items'][0]
        records = (await client.get(ROOT+'/'+owner['id']+'/qualifications')).json()['items']
        assert len(records) == 2
        assert {r['qualification_type']:float(r['percentage']) for r in records} == {'class10':90,'class12':95}
    repeat = (await client.post(ROOT+'/import/preview', files={'file':('school-results.xlsx',output.getvalue())})).json()
    assert repeat['id'] == job['id'] and repeat['status'] == 'committed'
    book['Instructions'].append(['Mock repeat upload with identical student results'])
    output = io.BytesIO(); book.save(output)
    repeat = (await client.post(ROOT+'/import/preview', files={'file':('school-results.xlsx',output.getvalue())})).json()
    assert not repeat['errors'] and not repeat['summary']['conflicts'], repeat
    assert repeat['summary']['skipped'] == 40


async def test_invalid_school_marks_block_atomic_import(client):
    await sign_in(client)
    owner = await post(client,ROOT,{'student_code':'INVALID-SCHOOL','first_name':'Mock','roll_number':'INVALID-SCHOOL','university_registration_number':'REG-INVALID-SCHOOL'})
    job = await preview(client,{'Class 10':[['student_code','record_key','institution_name','marks_obtained','maximum_marks'],['INVALID-SCHOOL','10th','Mock School',450,500]],'Class 12':[['student_code','record_key','institution_name','marks_obtained','maximum_marks'],['INVALID-SCHOOL','12th','Mock College',600,500]]})
    assert job['errors'] and job['errors'][0]['sheet'] == 'Class 12'
    result = await post(client,ROOT+'/import/commit',{'job_id':job['id']})
    assert result['status'] == 'validation_failed' and result['summary']['committed_rows'] == 0
    assert (await client.get(ROOT+'/'+owner['id']+'/qualifications')).json()['items'] == []
