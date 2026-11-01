import io
import json
import pytest
from openpyxl import Workbook
from .conftest import sign_in

pytestmark = pytest.mark.asyncio


def workbook(headers, row):
    book = Workbook()
    book.active.append(headers)
    book.active.append(row)
    output = io.BytesIO()
    book.save(output)
    return ('custom.xlsx', output.getvalue())


async def test_custom_excel_mapping_preview_and_commit(client):
    await sign_in(client)
    file = workbook(['Employer', 'Home Page', 'Internal note', 'Empty'],
                    ['Mapped Employer', 'https://mapped.example.test', 'Ignore me', None])
    root = '/api/v1/crm/companies/import'
    response = await client.post(root + '/columns', files={'file': file})
    assert response.status_code == 200, response.text
    info = response.json()
    assert info['columns'] == ['Employer', 'Home Page', 'Internal note', 'Empty']
    assert info['required_fields'] == ['name']
    assert info['sample']['Employer'] == 'Mapped Employer'
    mapping = {'Employer': 'name', 'Home Page': 'website', 'Internal note': '', 'Empty': ''}
    response = await client.post(root + '/preview', files={'file': file}, data={'mapping': json.dumps(mapping)})
    assert response.status_code == 200, response.text
    assert response.json()['errors'] == []
    assert response.json()['created'] == 1
    response = await client.post(root + '/confirm', json={'id': response.json()['id']})
    assert response.status_code == 200, response.text
    assert response.json()['status'] == 'completed'


async def test_suggestions_and_duplicate_targets_are_checked_even_for_blank_cells(client):
    await sign_in(client)
    file = workbook(['Company Name', 'Website', 'Other Name'], ['Suggestion Employer', None, None])
    root = '/api/v1/crm/companies/import'
    response = await client.post(root + '/columns', files={'file': file})
    assert response.json()['mapping'] == {'Company Name': 'name', 'Website': 'website', 'Other Name': ''}
    for mapping in [{'Company Name': 'name', 'Other Name': 'name'}, {'Website': 'made_up'}, ['name']]:
        response = await client.post(root + '/preview', files={'file': file}, data={'mapping': json.dumps(mapping)})
        assert response.status_code == 422, response.text


async def test_operational_contacts_accept_custom_headings(client):
    await sign_in(client)
    company = (await client.post('/api/v1/operations/companies', json={'name': 'Mapped Contact Company'})).json()
    file = workbook(['Employer ID', 'Contact Person', 'Work Email'], [company['id'], 'Mapped HR', 'mapped@example.test'])
    root = '/api/v1/exchange/contacts'
    response = await client.post(root + '/columns', files={'file': file})
    assert response.status_code == 200, response.text
    assert 'company_id' in response.json()['required_fields']
    response = await client.post(root + '/preview', files={'file': file}, data={'mapping': json.dumps({
        'Employer ID': 'company_id', 'Contact Person': 'full_name', 'Work Email': 'official_email'})})
    assert response.status_code == 200, response.text
    assert response.json()['valid'], response.text
    assert response.json()['preview'][0]['name'] == 'Mapped HR'


async def test_mapping_inspection_requires_import_permission(client):
    await sign_in(client, 'student')
    for path in ['/api/v1/crm/companies/import/columns', '/api/v1/exchange/contacts/columns']:
        response = await client.post(path, files={'file': workbook(['Name'], ['Blocked'])})
        assert response.status_code == 403


async def test_student_mapping_contract_and_preview(client):
    await sign_in(client)
    file = workbook(['Student ID', 'First Name', 'Roll Number', 'Registration Number', 'Extra'],
                    ['CUSTOM-MAP-1', 'Mapped Student', 'MAP-ROLL-1', 'MAP-REG-1', 'unused'])
    root = '/api/v1/students/import'
    response = await client.post(root + '/columns', files={'file': file})
    assert response.status_code == 200, response.text
    sheet = response.json()['sheets'][0]
    assert sheet['required'] == ['student_code']
    assert sheet['suggestions']['Student ID'] == 'student_code'
    assert sheet['suggestions']['Extra'] == '__skip__'
    response = await client.post(root + '/preview', files={'file': file},
                                data={'mapping': json.dumps({sheet['sheet']: sheet['suggestions']})})
    assert response.status_code == 200, response.text
    assert response.json()['errors'] == [], response.text


async def test_offer_mapping_reports_required_fields(client):
    await sign_in(client)
    response = await client.post('/api/v1/exchange/offers/columns',
                                files={'file': workbook(['Application ID', 'Annual CTC'], ['invalid', 100000])})
    assert response.status_code == 200, response.text
    assert response.json()['mapping']['Application ID'] == 'application_id'
    assert 'application_id' in response.json()['required_fields']
