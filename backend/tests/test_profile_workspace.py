import io
import pytest
from openpyxl import load_workbook
from .conftest import sign_in,ident
from .test_student360 import BASE,grading,degree,semester,subject,attempt
pytestmark=pytest.mark.asyncio

async def test_profile_summary_completed_semesters_and_attempt_policy(client):
    await sign_in(client)
    d=await degree(client,await grading(client,policy='best'))
    first=await semester(client,d,1);sub=await subject(client,first)
    original=await attempt(client,sub,1,True,'8.5')
    await attempt(client,sub,2,False)
    pending=await semester(client,d,2);await subject(client,pending,'CS201')
    response=await client.get(BASE+'/academics');assert response.status_code==200,response.text
    summary=response.json()['summaries'][0]
    assert summary['attempt_policy']=='best' and summary['selected_attempt_ids'][sub['id']]==original['id']
    assert summary['completed_semesters']==1 and summary['subjects_completed']==1
    assert summary['earned_credits']=='4.00' and summary['recorded_curriculum_credits']=='8.00'
    assert summary['semester_summaries'][0]['completed'] is True
    assert summary['semester_summaries'][1]['completed'] is False
    assert summary['semester_summaries'][0]['sgpa']=='8.500'
    assert summary['semester_summaries'][0]['cgpa']=='8.500'
    await sign_in(client,'student')
    overview=(await client.get(BASE+'/360')).json()
    assert overview['academic_summaries'][0]['completed_semesters']==1
    assert overview['placement_readiness']['status']=='unknown'
    assert 'percentage' not in overview['placement_readiness']
    assert len(overview['recent_activity'])<=5
    assert all('before_values' not in event and 'after_values' not in event for event in overview['recent_activity'])
    assert (await client.patch(BASE+'/semesters/'+first['id'],json={'sgpa':'10'})).status_code==403

async def test_profile_export_student_ownership_and_staff_permission(client,monkeypatch):
    await sign_in(client)
    d=await degree(client,await grading(client));s=await semester(client,d);await attempt(client,await subject(client,s))
    await sign_in(client,'student')
    response=await client.get(BASE+'/profile-export')
    assert response.status_code==200,response.text
    assert response.headers['cache-control']=='no-store'
    book=load_workbook(io.BytesIO(response.content),read_only=True)
    assert set(book.sheetnames)=={'Student profile','Academic summary','Qualifications','Semesters','Subjects','Attempts'}
    values=str([list(sheet.values)for sheet in book])
    assert 'CS101' in values and 'aadhaar' not in values.lower() and 'guardian' not in values.lower()
    assert (await client.get('/api/v1/students/'+ident('peer')+'/profile-export')).status_code==404
    assert (await client.get('/api/v1/students/'+ident('foreign-student')+'/profile-export')).status_code==404
    from backend.app.student360 import service as svc
    original_permissions=svc.permissions
    async def restricted_permissions(session,actor):
        allowed=await original_permissions(session,actor)
        return allowed-{'reports.read'} if actor.id==ident('assistant') else allowed
    monkeypatch.setattr(svc,'permissions',restricted_permissions)
    await sign_in(client,'assistant')
    assert (await client.get(BASE+'/profile-export')).status_code==403
    await sign_in(client)
    assert (await client.get(BASE+'/profile-export')).status_code==200

async def test_empty_profile_summary_and_export(client):
    await sign_in(client,'student')
    response=await client.get(BASE+'/360');assert response.status_code==200,response.text
    data=response.json();assert data['academic_summaries']==[] and data['placement_readiness']['status']=='unknown'
    assert (await client.get(BASE+'/profile-export')).status_code==200
