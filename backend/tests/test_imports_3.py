import pytest
from .conftest import sign_in,ident
from .test_student360 import post
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/exchange'

async def test_contact_import_preview_atomic_commit_replay_and_role_denial(client):
 await sign_in(client)
 company=await post(client,'/api/v1/operations/companies',{'name':'Import company','industry':'Software'})
 data='company_id,full_name,official_email\n'+company['id']+',Test HR,hr@example.test\n'
 response=await client.post(ROOT+'/contacts/preview',files={'file':('contacts.csv',data,'text/csv')});assert response.status_code==200,response.text
 preview=response.json();assert preview['valid']
 assert(await client.get('/api/v1/operations/companies/'+company['id'])).json()['contacts']==[]
 confirmed=await post(client,ROOT+'/contacts/'+preview['token']+'/confirm',{});assert confirmed['rows']==1
 assert(await post(client,ROOT+'/contacts/'+preview['token']+'/confirm',{}))['rows']==1
 assert len((await client.get('/api/v1/operations/companies/'+company['id'])).json()['contacts'])==1
 duplicate=(await client.post(ROOT+'/contacts/preview',files={'file':('contacts.csv',data,'text/csv')})).json();assert not duplicate['valid']and duplicate['errors'][0]['row']==2
 foreign='company_id,full_name\n'+ident('foreign-company')+',Not allowed\n'
 invalid=(await client.post(ROOT+'/contacts/preview',files={'file':('contacts.csv',foreign,'text/csv')})).json();assert not invalid['valid']
 await sign_in(client,'student')
 assert(await client.post(ROOT+'/contacts/preview',files={'file':('contacts.csv',data,'text/csv')})).status_code==403

async def test_offer_import_validation_rows_and_mass_assignment(client):
 await sign_in(client)
 response=await client.get(ROOT+'/offers/template');assert response.status_code==200 and'application_id'in response.text
 content='application_id,annual_ctc,status\ninvalid,0,released\n'
 response=await client.post(ROOT+'/offers/preview',data={'drive_id':ident('missing-drive')},files={'file':('offers.csv',content,'text/csv')})
 assert response.status_code==200,response.text
 assert response.json()['valid']is False and response.json()['errors'][0]['row']==2
