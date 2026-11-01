import pytest
from .conftest import sign_in
from .test_operations_1b import eligible_student,recruiting_setup,ROOT
pytestmark=pytest.mark.asyncio

async def test_opportunity_summary_filters_and_student_scope(client):
    await eligible_student(client)
    company,_,_,job,drive,role=await recruiting_setup(client)
    from backend.app.main import app
    from backend.app.core import db
    from backend.app.operations.models import JobLocation
    async for session in app.dependency_overrides[db]():
        session.add(JobLocation(institution_id=company['institution_id'],job_opening_id=job['id'],city='Hyderabad'))
        await session.commit()
        break
    await sign_in(client,'student')
    response=await client.get(ROOT+'/opportunities')
    assert response.status_code==200,response.text
    result=response.json()
    assert result['summary']=={'total':1,'active':1,'applications':0,'shortlisted':0,'offers':0}
    assert result['counts']['active']==1 and result['counts']['drafts']==0
    assert result['items'][0]['opportunity_status']=='active'
    assert result['filter_options']['companies']==[{'id':company['id'],'name':company['name']}]
    for filters in [{'view':'active'},{'company_id':company['id']},{'q':'Software'},{'status':'active'},{'location':'Hyderabad'}]:
        filtered=await client.get(ROOT+'/opportunities',params=filters)
        assert filtered.status_code==200,filtered.text
        assert filtered.json()['total']==1 and filtered.json()['summary']==result['summary']
    for filters in [{'view':'upcoming'},{'view':'closed'},{'view':'drafts'},{'location':'unmatched location'},{'q':'no matching role'}]:
        filtered=(await client.get(ROOT+'/opportunities',params=filters)).json()
        assert filtered['items']==[] and filtered['summary']==result['summary']
    assert (await client.get(ROOT+'/opportunities?mode=invalid')).status_code==422
    assert (await client.get(ROOT+'/opportunities?status=invalid')).status_code==422
    assert 'application_count' not in result['items'][0]
    applied=await client.post(ROOT+'/job-roles/'+role['id']+'/apply',json={})
    assert applied.status_code==201,applied.text
    assert (await client.get(ROOT+'/opportunities')).json()['summary']['applications']==1
    assert (await client.get(ROOT+'/opportunities?company_id=00000000-0000-0000-0000-000000000000')).json()['total']==0
    await sign_in(client,'otherofficer')
    assert (await client.get(ROOT+'/opportunities')).status_code==403

async def test_empty_opportunity_summary_is_complete(client):
    await sign_in(client,'student')
    result=(await client.get(ROOT+'/opportunities')).json()
    assert result['summary']==dict.fromkeys(['total','active','applications','shortlisted','offers'],0)
    assert result['filter_options']=={'companies':[],'locations':[],'modes':[]}
