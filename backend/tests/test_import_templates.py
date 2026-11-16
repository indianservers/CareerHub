import csv,io
import pytest
from openpyxl import load_workbook
from .conftest import sign_in
from backend.app.import_templates import STUDENT_COLUMNS
from backend.app.student360.exchange import SHEETS,headers
from backend.app.student360.master_hub import SPECS
pytestmark=pytest.mark.asyncio

async def filled(client,path,values,fmt='xlsx'):
    response=await client.get(path,params={'format':fmt});assert response.status_code==200,response.text
    if fmt=='xlsx':
        book=load_workbook(io.BytesIO(response.content));page=book.active;names=[c.value for c in page[1]]
        page.append([values.get(name,'') for name in names]);out=io.BytesIO();book.save(out);return ('template.xlsx',out.getvalue())
    names=next(csv.reader(io.StringIO(response.content.decode('utf-8-sig'))));out=io.StringIO();writer=csv.DictWriter(out,fieldnames=names);writer.writeheader();writer.writerow(values);return ('template.csv',out.getvalue().encode('utf-8-sig'))

async def test_every_noncontextual_template_has_both_formats_and_exact_data_sheet(client):
    await sign_in(client)
    paths=['/api/import/students/template','/api/v1/operations/companies/import/template','/api/v1/crm/companies/import/template','/api/v1/crm/contacts/import/template','/api/v1/exchange/contacts/template','/api/v1/exchange/offers/template','/api/v1/company-discovery/import/template','/api/v1/recruiter-discovery/import/template',*['/api/v1/master-hub/'+kind+'/template' for kind in SPECS]]
    for path in paths:
        csv_response=await client.get(path,params={'format':'csv'});assert csv_response.status_code==200,(path,csv_response.text)
        columns=next(csv.reader(io.StringIO(csv_response.content.decode('utf-8-sig'))));assert columns and len(columns)==len(set(columns))
        xlsx=await client.get(path,params={'format':'xlsx'});assert xlsx.status_code==200,(path,xlsx.text)
        book=load_workbook(io.BytesIO(xlsx.content));assert [c.value for c in book.active[1]]==columns,path
        assert book.active.max_row==1 and 'Instructions' in book.sheetnames and 'Field guide' in book.sheetnames
        assert book.active.freeze_panes=='A2'
        assert (await client.get(path,params={'format':'exe'})).status_code==422

@pytest.mark.parametrize('fmt',['csv','xlsx'])
async def test_legacy_templates_are_accepted_by_their_matching_importers(client,fmt):
    await sign_in(client)
    student=await filled(client,'/api/import/students/template',{'full_name':'Template Student','roll_number':'TPL-1','registration_number':'TPL-REG-1'},fmt)
    result=await client.post('/api/import/students?commit=true',files={'file':student});assert result.status_code==200,result.text
    assert result.json()['committed'] and result.json()['valid']==1
    company=await filled(client,'/api/v1/operations/companies/import/template',{'name':'Template Company','website':'https://template.example.test'},fmt)
    result=await client.post('/api/v1/operations/companies/import',data={'commit':'true'},files={'file':company});assert result.status_code==200,result.text
    assert result.json()['committed'] and result.json()['valid_rows']==1

@pytest.mark.parametrize('fmt',['csv','xlsx'])
async def test_crm_contact_and_offer_templates_reuse_preview_validation(client,fmt):
    await sign_in(client)
    company=(await client.post('/api/v1/operations/companies',json={'name':'Template CRM Employer'})).json()
    contact=await filled(client,'/api/v1/crm/contacts/import/template',{'company_id':company['name'],'full_name':'Template HR','official_email':'template@example.test','is_primary':'false'},fmt)
    preview=await client.post('/api/v1/crm/contacts/import/preview',files={'file':contact});assert preview.status_code==200,preview.text
    assert preview.json()['errors']==[] and preview.json()['created']==1
    confirmed=await client.post('/api/v1/crm/contacts/import/confirm',json={'id':preview.json()['id']});assert confirmed.status_code==200 and confirmed.json()['status']=='completed'
    # Invalid offer data must remain a row error, never a draft or release.
    offer=await filled(client,'/api/v1/exchange/offers/template',{'application_id':'invalid','annual_ctc':'0'},fmt)
    result=await client.post('/api/v1/exchange/offers/preview',data={'drive_id':company['id']},files={'file':offer});assert result.status_code==200 and not result.json()['valid'] and result.json()['errors'][0]['row']==2

async def test_current_student_workbook_and_section_csv_round_trip(client):
    await sign_in(client)
    response=await client.get('/api/v1/students/import/template');assert response.status_code==200,response.text
    book=load_workbook(io.BytesIO(response.content));assert book.active.title=='Student master'
    for title,section in SHEETS.items():
        assert [c.value for c in book[title][1]]==headers(title,section)
        csv_template=await client.get('/api/v1/students/import/template',params={'format':'csv','sheet':title});assert csv_template.status_code==200
        assert next(csv.reader(io.StringIO(csv_template.content.decode('utf-8-sig'))))==headers(title,section)
    values={'student_code':'TEMPLATE-LINK','first_name':'Template Linked Student','roll_number':'TPL-LINK','university_registration_number':'TPL-LINK-REG'}
    book['Student master'].append([values.get(c.value,'') for c in book['Student master'][1]])
    out=io.BytesIO();book.save(out)
    preview=await client.post('/api/v1/students/import/preview',files={'file':('template.xlsx',out.getvalue())});assert preview.status_code==200,preview.text
    assert preview.json()['errors']==[]

async def test_discovery_templates_round_trip_without_column_mapping(client):
    await sign_in(client)
    for root,values in [('/api/v1/company-discovery',{'Company Name':'Template Research Company','Website':'https://research.example.test','Source URL':'https://research.example.test/about'}),('/api/v1/recruiter-discovery',{'Name':'Template Recruiter','Company Name':'Template Research Company','Source URL':'https://research.example.test/team'})]:
        for fmt in ['csv','xlsx']:
            file=await filled(client,root+'/import/template',values,fmt)
            response=await client.post(root+'/import/preview',files={'file':file});assert response.status_code==200,response.text
            assert not response.json().get('errors'),response.text
            assert all(not row.get('error') for row in response.json()['rows']),response.text

async def test_templates_protect_permissions_and_shared_reader_rejects_bad_structure(client):
    await sign_in(client,'student')
    for path in ['/api/import/students/template','/api/v1/operations/companies/import/template','/api/v1/crm/contacts/import/template','/api/v1/exchange/offers/template','/api/v1/master-hub/skills/template','/api/v1/students/import/template','/api/v1/company-discovery/import/template','/api/v1/recruiter-discovery/import/template']:
        assert (await client.get(path)).status_code==403,path
    await sign_in(client)
    for content in ['name,name\nA,B\n','name\nA,Extra\n','name\n=HYPERLINK("https://example.test")\n']:
        response=await client.post('/api/v1/operations/companies/import',files={'file':('bad.csv',content)});assert response.status_code==422,response.text

@pytest.mark.parametrize('fmt',['csv','xlsx'])
async def test_master_offer_and_round_templates_round_trip(client,fmt):
    from .test_phase2 import candidate,round_candidate,offer_data,LIFE
    from .test_student360 import post
    await sign_in(client)
    file=await filled(client,'/api/v1/master-hub/skills/template',{'name':'Template Skill','category':'Programming','aliases':'Template Alias; Second Alias','active':'true'},fmt)
    preview=await client.post('/api/v1/master-hub/skills/import',files={'file':file});assert preview.status_code==200,preview.text
    assert preview.json()['changes']
    company,drive,role,application=await candidate(client)
    round,interview=await round_candidate(client,drive,role,application)
    await post(client,LIFE+'/interviews/'+interview['id']+'/attendance',{'status':'present','expected_version':1})
    template=await client.get(LIFE+'/results/template',params={'round_id':round['id'],'format':fmt});assert template.status_code==200,template.text
    if fmt=='xlsx':
        book=load_workbook(io.BytesIO(template.content));page=book.active
        for cell in page[1]:
            if cell.value=='recommendation':page.cell(2,cell.column,'qualified')
            if cell.value.startswith('score:'):page.cell(2,cell.column,50 if cell.value=='score:Knowledge' else 35)
        out=io.BytesIO();book.save(out);file=('results.xlsx',out.getvalue())
    else:
        reader=csv.DictReader(io.StringIO(template.content.decode('utf-8-sig')));rows=list(reader);rows[0].update(recommendation='qualified');rows[0]['score:Knowledge']='50';rows[0]['score:Communication']='35'
        out=io.StringIO();writer=csv.DictWriter(out,fieldnames=reader.fieldnames);writer.writeheader();writer.writerows(rows);file=('results.csv',out.getvalue())
    result=await client.post(LIFE+'/results/import-preview',data={'drive_id':drive['id']},files={'file':file});assert result.status_code==200,result.text
    assert result.json()['status']=='preview'
    await post(client,LIFE+'/bulk/'+result.json()['id']+'/confirm',{})
    await post(client,LIFE+'/interviews/'+interview['id']+'/progress',{'status':'selected','expected_version':2})
    offer=await filled(client,'/api/v1/exchange/offers/template',offer_data(application),fmt)
    preview=await client.post('/api/v1/exchange/offers/preview',data={'drive_id':drive['id']},files={'file':offer});assert preview.status_code==200,preview.text
    assert preview.json()['valid'] is True,preview.text


@pytest.mark.parametrize('sheet',['Class 10','Class 12'])
async def test_school_section_excel_opens_on_data_and_explains_marks(client,sheet):
    await sign_in(client)
    response = await client.get('/api/v1/students/import/template',params={'sheet':sheet,'purpose':'Update academics'})
    assert response.status_code == 200
    book = load_workbook(io.BytesIO(response.content))
    assert book.active.title == sheet
    guide = {row[1]:row for row in book['Field guide'].iter_rows(min_row=2,values_only=True)}
    assert guide['institution_name'][2] == 'Required'
    assert guide['qualification_type'][2] == 'Optional'
    assert '0–100' in guide['percentage'][4]
    assert any('existing student_code' in str(row[0]) for row in book['Instructions'].values)
