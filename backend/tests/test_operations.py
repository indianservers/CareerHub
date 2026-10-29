import pytest
from .conftest import sign_in
pytestmark = pytest.mark.asyncio


async def test_duplicates_do_not_overwrite(client):
    await sign_in(client)
    response = await client.post('/api/students', json={'full_name': 'Duplicate', 'roll_number': 'A1', 'registration_number': 'OTHER'})
    assert response.status_code == 409
    assert (await client.get('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d')).json()['full_name'] == 'Own Student'


async def test_bulk_import_all_or_nothing(client):
    await sign_in(client)
    data = 'full_name,roll_number,registration_number\nNew Student,A3,REG4\nDuplicate,A1,REG5\n'
    response = await client.post('/api/import/students?commit=true', files={'file': ('import.csv', data, 'text/csv')})
    assert response.status_code == 200
    assert response.json()['committed'] is False
    assert len(response.json()['errors']) == 1
    assert (await client.get('/api/students')).json()['total'] == 2


async def test_import_preview_and_commit(client):
    await sign_in(client)
    data = 'full_name,roll_number,registration_number\nNew Student,A3,REG4\n'
    preview = await client.post('/api/import/students', files={'file': ('import.csv', data, 'text/csv')})
    assert preview.json()['valid'] == 1
    assert (await client.get('/api/students')).json()['total'] == 2
    result = await client.post('/api/import/students?commit=true', files={'file': ('import.csv', data, 'text/csv')})
    assert result.json()['committed'] is True
    assert (await client.get('/api/students')).json()['total'] == 3


async def test_academics_decimal_validation_and_history(client):
    await sign_in(client)
    response = await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/semesters', json={'number': 1, 'sgpa': '8.75', 'cgpa': '8.75', 'total_credits': 20, 'earned_credits': 20})
    assert response.status_code == 200
    assert str(response.json()['sgpa']) == '8.75'
    assert (await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/semesters', json={'number': 1, 'sgpa': 12})).status_code == 422
    response = await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/backlogs', json={'subject': 'Mathematics', 'semester': 1})
    assert response.status_code == 200
    assert (await client.post('/api/backlogs/'+response.json()['id']+'/clear')).status_code == 200
    assert (await client.get('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d')).json()['backlogs'][0]['cleared_at'] is not None


async def test_company_normalization_and_crm(client):
    await sign_in(client)
    response = await client.post('/api/companies', json={'name': 'Acme Tech', 'website': 'https://www.acme.example/'})
    assert response.status_code == 201
    id = response.json()['id']
    assert (await client.post('/api/companies', json={'name': 'ACME-TECH'})).status_code == 409
    assert (await client.post('/api/companies/'+id+'/hr_contacts', json={'data': {'full_name': 'HR Contact'}})).status_code == 200
    assert len((await client.get('/api/companies/'+id)).json()['hr_contacts']) == 1


async def test_cross_institution_foreign_key_rejected(client):
    await sign_in(client)
    response = await client.post('/api/students', json={'full_name': 'New Student', 'roll_number': 'A3', 'registration_number': 'REG4', 'department_id': 'nonexistent'})
    assert response.status_code == 404


async def test_dashboard_actual_counts_and_export_audit(client):
    await sign_in(client)
    dashboard = (await client.get('/api/dashboard')).json()
    assert dashboard['students'] == 2
    assert dashboard['companies'] == 0
    assert (await client.get('/api/export/students')).status_code == 200
    assert any(x['action'] == 'export' for x in (await client.get('/api/audit')).json())


async def test_advanced_filters_preserve_unknown_academics(client):
    await sign_in(client)
    assert (await client.get('/api/students?min_cgpa=0')).json()['total'] == 0
    await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/semesters', json={'number': 1, 'cgpa': '8.75'})
    assert (await client.get('/api/students?min_cgpa=8.5')).json()['total'] == 1
    await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/backlogs', json={'subject': 'Math', 'semester': 1})
    assert (await client.get('/api/students?min_cgpa=8.5&max_backlogs=0')).json()['total'] == 0


async def test_xlsx_import_export(client):
    import io
    from openpyxl import Workbook, load_workbook
    await sign_in(client)
    workbook = Workbook()
    workbook.active.append(['full_name', 'roll_number', 'registration_number'])
    workbook.active.append(['Excel Student', 'A3', 'REG4'])
    output = io.BytesIO()
    workbook.save(output)
    response = await client.post('/api/import/students?commit=true', files={'file': ('import.xlsx', output.getvalue())})
    assert response.json()['committed'] is True
    exported = await client.get('/api/export/students?format=xlsx')
    assert exported.status_code == 200
    book = load_workbook(io.BytesIO(exported.content))
    assert book.active.max_row == 4


async def test_section_edit_resets_verification(client):
    await sign_in(client)
    response = await client.post('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/sections/skills', json={'data': {'name': 'Python'}})
    id = response.json()['id']
    await client.post('/api/verify/skills/'+id)
    response = await client.put('/api/students/4c16bdb6-6dca-538d-9bff-33e32523130d/sections/skills/'+id, headers={'If-Match': '1'}, json={'data': {'name': 'Java'}})
    assert response.json()['verification'] == 'pending'
    assert (await client.put('/api/students/2150576f-1d52-5110-98a1-dad3b17f4b78/sections/skills/'+id, json={'data': {'name': 'Tampered'}})).status_code == 404


async def test_filter_presets_private_to_owner(client):
    await sign_in(client)
    assert (await client.post('/api/filter-presets', json={'name': 'CGPA 8+', 'filters': {'min_cgpa': 8}})).status_code == 200
    await sign_in(client, 'assistant')
    assert (await client.get('/api/filter-presets')).json() == []
