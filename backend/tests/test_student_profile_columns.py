import pytest
from .conftest import sign_in,ident
from .test_student360 import post,BASE
from .test_student_directory import query
pytestmark=pytest.mark.asyncio

async def test_directory_linkedin_and_bounded_project_details_are_current_and_scoped(client):
    await sign_in(client)
    await post(client,BASE+'/placement-preferences',{'linkedin_url':'https://www.linkedin.com/in/template-student'})
    first=await post(client,BASE+'/projects',{'title':'Archived project','description':'Archived details'})
    assert (await client.delete(BASE+'/projects/'+first['id']+'?expected_version=1')).status_code==200
    for number in range(4):await post(client,BASE+'/projects',{'title':f'Project {number}','description':'Professional project details','technologies':'Python, Flutter','contribution':'Implemented the application','repository_url':'https://github.com/example/project'})
    await sign_in(client,'otherofficer')
    await post(client,'/api/v1/students/'+ident('foreign')+'/projects',{'title':'Foreign secret project'})
    await sign_in(client)
    result=await query(client,columns=['student','academics','skills','placement','linkedin','projects'])
    own=next(row for row in result['items'] if row['id']==ident('own'))
    assert own['linkedin_url']=='https://www.linkedin.com/in/template-student'
    assert own['project_count']==4 and len(own['projects'])==3
    assert own['projects'][0]['title']=='Project 3' and own['projects'][0]['technologies']=='Python, Flutter'
    assert 'Archived project' not in str(result) and 'Foreign secret project' not in str(result)
    peer=next(row for row in result['items'] if row['id']==ident('peer'));assert peer['linkedin_url'] is None and peer['projects']==[] and peer['project_count']==0

async def test_profile_columns_respect_field_confidentiality_and_student_denial(client):
    await sign_in(client)
    await post(client,BASE+'/placement-preferences',{'linkedin_url':'https://www.linkedin.com/in/private-student'})
    await post(client,BASE+'/projects',{'title':'Restricted project','description':'Private description','technologies':'Visible technology','repository_url':'https://github.com/private/project'})
    for section,field in [('placement-preferences','linkedin_url'),('projects','title'),('projects','description'),('projects','repository_url')]:
        result=await client.put('/api/v1/student-field-permissions',json={'role':'assistant','section':section,'field':field,'privacy':'confidential'});assert result.status_code==200,result.text
    await sign_in(client,'assistant')
    result=await query(client)
    own=next(row for row in result['items'] if row['id']==ident('own'))
    assert own['linkedin_url'] is None and own['linkedin_restricted'] is True
    assert own['projects'][0]['technologies']=='Visible technology'
    assert 'private-student' not in str(result) and 'Private description' not in str(result) and 'github.com/private' not in str(result) and 'Restricted project' not in str(result)
    await sign_in(client,'student');assert (await client.post('/api/v1/student-directory/query',json={})).status_code==403
