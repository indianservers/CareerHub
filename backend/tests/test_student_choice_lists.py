import pytest
from .conftest import sign_in

pytestmark=pytest.mark.asyncio
ROOT='/api/v1/data-entry/choices'

async def test_defaults_are_shared_and_settings_updates_are_versioned(client):
    await sign_in(client)
    catalog=(await client.get('/api/catalog')).json()['entry_choices']
    schema=(await client.get('/api/v1/student-schema')).json()['entry_choices']
    assert schema==catalog
    assert 'Telangana' in catalog['states_by_country']['India']
    assert 'Indian' in catalog['lists']['nationality']
    response=await client.put(ROOT,json={'key':'mother_tongue','expected_version':0,'values':[' Telugu ','Kannada','French']})
    assert response.status_code==200,response.text
    assert response.json()['lists']['mother_tongue']==['Telugu','Kannada','French']
    assert 'Indian' in response.json()['lists']['nationality']
    assert (await client.put(ROOT,json={'key':'nationality','expected_version':0,'values':['Indian']})).status_code==409
    assert (await client.get('/api/v1/student-schema')).json()['entry_choices']['lists']['mother_tongue']==['Telugu','Kannada','French']

async def test_country_states_validation_and_permissions(client):
    await sign_in(client)
    response=await client.put(ROOT,json={'key':'state','country':'United States','expected_version':0,'values':['Texas','California']})
    assert response.status_code==200,response.text
    assert response.json()['states_by_country']['United States']==['Texas','California']
    assert 'Andhra Pradesh' in response.json()['states_by_country']['India']
    for data in [
        {'key':'state','country':'Unconfigured','values':['Test']},
        {'key':'blood_group','values':['XX']},
        {'key':'nationality','values':['Indian','indian']},
        {'key':'nationality','values':[]},
        {'key':'arbitrary','values':['Test']},
        {'key':'state','values':['Test']},
        {'key':'medium','values':['a'*81]},
    ]:
        assert (await client.put(ROOT,json={'expected_version':1,**data})).status_code==422,data
    await sign_in(client,'assistant')
    assert (await client.put(ROOT,json={'expected_version':1,'key':'nationality','values':['Indian']})).status_code==403
    await sign_in(client,'student')
    assert (await client.put(ROOT,json={'expected_version':1,'key':'nationality','values':['Indian']})).status_code==403
    await sign_in(client,'otherofficer')
    other=(await client.get('/api/catalog')).json()['entry_choices']
    assert 'United States' not in other['states_by_country']
