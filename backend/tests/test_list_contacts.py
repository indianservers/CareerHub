import pytest
from .conftest import sign_in, ident

pytestmark = pytest.mark.asyncio


async def test_student_lists_share_primary_contacts_without_duplicate_rows(client):
    await sign_in(client)
    student = ident('own')
    for data in [
        {'contact_type': 'email', 'value': 'secondary@example.com'},
        {'contact_type': 'email', 'value': 'primary@example.com', 'is_primary': True},
        {'contact_type': 'phone', 'value': '+919876543210', 'is_primary': True},
    ]:
        response = await client.post(f'/api/v1/students/{student}/contacts', json=data)
        assert response.status_code == 201, response.text
    for url in ['/api/students', '/api/v1/students']:
        response = await client.get(url)
        assert response.status_code == 200, response.text
        row = next(r for r in response.json()['items'] if r['id'] == student)
        assert row['email'] == 'primary@example.com'
        assert row['phone'] == '+919876543210'
        assert response.json()['total'] == 2
    for url in ['/api/v1/grids/students/query', '/api/v1/student-directory/query']:
        response = await client.post(url, json={})
        assert response.status_code == 200, response.text
        row = next(r for r in response.json()['items'] if r['id'] == student)
        assert row['email'] == 'primary@example.com'
        assert row['phone'] == '+919876543210'
        assert response.json()['total'] == 2


async def test_missing_contacts_do_not_hide_students(client):
    await sign_in(client)
    for url in ['/api/v1/grids/students/query', '/api/v1/student-directory/query']:
        response = await client.post(url, json={})
        assert response.status_code == 200, response.text
        assert response.json()['total'] == 2
        assert all(row['email'] is None and row['phone'] is None for row in response.json()['items'])


async def test_grid_contact_columns_cover_student_and_hr_modules(client):
    await sign_in(client)
    for module in ['contacts', 'companies', 'applications', 'interviews', 'attendance', 'eligible', 'offers']:
        response = await client.post(f'/api/v1/grids/{module}/query', json={})
        assert response.status_code == 200, response.text
        columns = {c['field'] for c in response.json()['columns']}
        assert {'email', 'phone'} <= columns


async def test_contact_policies_apply_to_all_student_list_endpoints(client):
    await sign_in(client)
    student = ident('own')
    response = await client.post(f'/api/v1/students/{student}/contacts', json={
        'contact_type': 'email', 'value': 'hidden@example.com', 'is_primary': True})
    assert response.status_code == 201, response.text
    response = await client.put('/api/v1/student-field-permissions', json={
        'role': 'assistant', 'section': 'contacts', 'field': 'value',
        'can_edit': False, 'privacy': 'confidential'})
    assert response.status_code == 200, response.text
    await sign_in(client, 'assistant')
    for url in ['/api/students', '/api/v1/students']:
        response = await client.get(url)
        assert response.status_code == 200, response.text
        assert 'hidden@example.com' not in response.text
    for url in ['/api/v1/grids/students/query', '/api/v1/student-directory/query']:
        response = await client.post(url, json={})
        assert response.status_code == 200, response.text
        assert 'hidden@example.com' not in response.text


async def test_confidential_contact_is_not_exposed_in_student_grid(client):
    await sign_in(client)
    student = ident('own')
    response = await client.post(f'/api/v1/students/{student}/contacts', json={
        'contact_type': 'email', 'value': 'private@example.com', 'privacy': 'confidential'})
    assert response.status_code == 201, response.text
    await sign_in(client, 'student')
    response = await client.post('/api/v1/grids/students/query', json={})
    assert response.status_code == 200, response.text
    assert 'private@example.com' not in response.text
    assert response.json()['total'] == 1


async def test_company_lists_use_primary_hr_contacts(client):
    from .test_crm_workspaces import setup
    company, hr = await setup(client)
    response = await client.post('/api/v1/crm/companies/query', json={})
    assert response.status_code == 200, response.text
    row = next(r for r in response.json()['items'] if r['id'] == company['id'])
    assert row['primary_hr'] == hr['full_name']
    assert row['primary_hr_email'] == hr['official_email']
    assert row['primary_hr_phone'] == hr['business_phone']
    response = await client.post('/api/v1/grids/companies/query', json={})
    assert response.status_code == 200, response.text
    row = next(r for r in response.json()['items'] if r['id'] == company['id'])
    assert row['email'] == hr['official_email']
    assert row['phone'] == hr['business_phone']
