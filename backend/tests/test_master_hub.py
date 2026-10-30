import io
import pytest
from openpyxl import Workbook
from .conftest import sign_in,ident
from .test_student360 import post

pytestmark=pytest.mark.asyncio
ROOT='/api/v1/master-hub'

async def save(client,kind,rows):
    hub=(await client.get(ROOT)).json()
    preview=await post(client,ROOT+'/'+kind+'/preview',{'expected_version':hub['record_version'],'records':rows})
    await post(client,ROOT+'/confirm/'+preview['token'],{})
    return preview

async def test_skill_alias_selection_merge_and_duplicate_protection(client):
    await sign_in(client)
    starter=await post(client,ROOT+'/skills/starters',{'expected_version':0})
    assert len(starter['changes'])==15
    assert (await client.get(ROOT)).json()['records']['skills']==[]
    await post(client,ROOT+'/confirm/'+starter['token'],{})
    assert (await post(client,ROOT+'/confirm/'+starter['token'],{}))['replayed']
    hub=(await client.get(ROOT)).json()
    react=next(r for r in hub['records']['skills'] if r['name']=='React')
    own=await post(client,'/api/v1/students/'+ident('own')+'/skills',{'name':'ReactJS','proficiency':'intermediate'})
    assert own['name']=='React' and own['category']=='Web development' and own['skill_catalog_id']==react['id']
    duplicate=await client.post('/api/v1/students/'+ident('own')+'/skills',json={'name':'React.js','proficiency':'beginner'})
    assert duplicate.status_code==409
    assert (await client.post(ROOT+'/skills/preview',json={'expected_version':1,'records':[{'name':'Something','category':'Tools','aliases':['ReactJS']}]})).status_code==409
    legacy=(await save(client,'skills',[{'name':'Old React','category':'Legacy','aliases':[],'branches':['CSE']}]))['changes'][0]
    student=await post(client,'/api/v1/students/'+ident('peer')+'/skills',{'skill_catalog_id':legacy['id'],'proficiency':'expert'})
    merge=await post(client,ROOT+'/skills/merge',{'expected_version':2,'source_id':legacy['id'],'target_id':react['id']})
    assert merge['merge']['affected_students']==1
    await post(client,ROOT+'/confirm/'+merge['token'],{})
    result=(await client.get('/api/v1/students/'+ident('peer')+'/skills')).json()['items'][0]
    assert result['name']=='React' and result['proficiency']=='expert'
    assert (await client.post('/api/v1/students/'+ident('own')+'/skills',json={'skill_catalog_id':legacy['id'],'proficiency':'beginner'})).status_code==422

async def test_review_scope_stale_version_disable_and_excel(client):
    await sign_in(client)
    data={'expected_version':0,'records':[{'name':'Python','category':'Programming','aliases':['Py'],'branches':[]}]}
    first=await post(client,ROOT+'/skills/preview',data)
    second=await post(client,ROOT+'/skills/preview',data)
    await post(client,ROOT+'/confirm/'+first['token'],{})
    assert (await client.post(ROOT+'/confirm/'+second['token'],json={})).status_code==409
    row=first['changes'][0]
    await save(client,'skills',[{**row,'active':False}])
    assert (await client.get(ROOT)).json()['records']['skills'][0]['active'] is False
    await sign_in(client,'otherofficer')
    assert not (await client.get(ROOT)).json()['records']['skills']
    assert (await client.post(ROOT+'/confirm/'+first['token'],json={})).status_code==404
    await sign_in(client,'assistant')
    assert (await client.post(ROOT+'/skills/preview',json=data)).status_code==403
    await sign_in(client,'student')
    assert (await client.get(ROOT)).status_code==403
    await sign_in(client)
    template=await client.get(ROOT+'/certifications/template')
    assert template.status_code==200 and template.content[:2]==b'PK'
    book=Workbook();sheet=book.active;sheet.append(['name','issuer','aliases','active']);sheet.append(['Cloud certificate','Example issuer','Cloud cert',True]);output=io.BytesIO();book.save(output)
    preview=await client.post(ROOT+'/certifications/import',files={'file':('certs.xlsx',output.getvalue(),'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')})
    assert preview.status_code==200,preview.text
    assert not (await client.get(ROOT)).json()['records']['certifications']
    await post(client,ROOT+'/confirm/'+preview.json()['token'],{})
    assert (await client.get(ROOT)).json()['records']['certifications'][0]['issuer']=='Example issuer'
    duplicate=await client.post(ROOT+'/certifications/import',files={'file':('certs.xlsx',output.getvalue(),'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')})
    assert duplicate.status_code==409

async def test_structured_subjects_locations_and_accommodation_validation(client):
    await sign_in(client)
    course=(await client.post('/api/catalog/courses',json={'name':'B.Tech','semesters':8})).json()
    subject={'name':'Data Structures','code':'CS201','course_id':course['id'],'branch':'CSE','regulation':'R23','semester':3,'credits':'3','maximum_internal_marks':'30','maximum_external_marks':'70'}
    await save(client,'subjects',[subject])
    assert (await client.post(ROOT+'/subjects/preview',json={'expected_version':1,'records':[{**subject,'code':'CS202','credits':0}]})).status_code==422
    assert (await client.post(ROOT+'/subjects/preview',json={'expected_version':1,'records':[{**subject,'code':'CS202','semester':9}]})).status_code==422
    assert (await client.post(ROOT+'/subjects/preview',json={'expected_version':1,'records':[{**subject,'code':'CS202','course_id':ident('foreign-course')}]})).status_code==404
    for kind,row in [
        ('locations',{'name':'Vijayawada','country':'India','state':'Andhra Pradesh','district':'NTR'}),
        ('hostels',{'name':'Main hostel','block':'A','room':'101'}),
        ('transport',{'name':'Route 1','boarding_point':'Main stop'}),
        ('roles',{'name':'Software engineer','industry':'IT & Software'}),
        ('institutions',{'name':'Test college','university':'Test university','programme':'B.Tech','branches':['CSE','ECE']}),
        ('training',{'name':'Placement preparation','provider':'College T&P'}),
    ]:await save(client,kind,[row])
    hub=(await client.get('/api/catalog')).json()['master_hub']
    assert hub['records']['subjects'][0]['code']=='CS201'
    assert hub['records']['locations'][0]['district']=='NTR'

async def test_merge_rechecks_reviewed_student_versions_and_preserves_disabled_history(client):
    await sign_in(client)
    proposal=await save(client,'skills',[{'name':'Canonical','category':'Tools'},{'name':'Legacy','category':'Tools'}])
    target,source=proposal['changes']
    row=await post(client,'/api/v1/students/'+ident('own')+'/skills',{'skill_catalog_id':source['id'],'proficiency':'beginner'})
    preview=await post(client,ROOT+'/skills/merge',{'expected_version':1,'source_id':source['id'],'target_id':target['id']})
    changed=await client.patch('/api/v1/students/'+ident('own')+'/skills/'+row['id'],params={'expected_version':row['record_version']},json={'proficiency':'advanced'})
    assert changed.status_code==200,changed.text
    assert (await client.post(ROOT+'/confirm/'+preview['token'],json={})).status_code==409
    assert next(r for r in (await client.get(ROOT)).json()['records']['skills'] if r['id']==source['id'])['active']
    await save(client,'skills',[{**source,'active':False}])
    changed_row=changed.json()
    response=await client.patch('/api/v1/students/'+ident('own')+'/skills/'+row['id'],params={'expected_version':changed_row['record_version']},json={'skill_catalog_id':source['id'],'proficiency':'expert'})
    assert response.status_code==200,response.text

async def test_certification_alias_and_training_provider_are_canonical(client):
    await sign_in(client)
    await save(client,'certifications',[{'name':'Cloud certificate','issuer':'Example issuer','aliases':['Cloud cert']}])
    cert=await post(client,'/api/v1/students/'+ident('own')+'/certifications',{'title':'Cloud cert'})
    assert cert['title']=='Cloud certificate' and cert['issuer']=='Example issuer'
    await save(client,'training',[{'name':'Interview preparation','provider':'Placement cell'}])
    training=await post(client,'/api/v1/students/'+ident('own')+'/training',{'title':'Interview preparation'})
    assert training['provider']=='Placement cell'

async def test_merge_includes_legacy_skill_names_without_a_catalog_link(client):
    await sign_in(client)
    legacy=await post(client,'/api/v1/students/'+ident('own')+'/skills',{'name':'Old JS','category':'Legacy','proficiency':'advanced'})
    assert legacy['skill_catalog_id'] is None
    proposal=await save(client,'skills',[{'name':'JavaScript','category':'Programming'},{'name':'Old JS','category':'Legacy'}])
    target,source=proposal['changes']
    merge=await post(client,ROOT+'/skills/merge',{'expected_version':1,'source_id':source['id'],'target_id':target['id']})
    assert merge['merge']['affected_students']==1
    await post(client,ROOT+'/confirm/'+merge['token'],{})
    row=(await client.get('/api/v1/students/'+ident('own')+'/skills')).json()['items'][0]
    assert row['skill_catalog_id']==target['id'] and row['name']=='JavaScript' and row['proficiency']=='advanced'
