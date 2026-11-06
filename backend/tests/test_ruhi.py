import io
import pytest
import httpx
import json
from fastapi import HTTPException
from reportlab.pdfgen import canvas
from backend.app import ruhi
from backend.app.main import app
from backend.app.core import db, settings
from backend.app.models import Document
from .conftest import sign_in, ident

pytestmark = pytest.mark.asyncio
ROOT = '/api/v1/ruhi'


def pdf():
    out = io.BytesIO()
    c = canvas.Canvas(out)
    c.drawString(40, 750, 'Built Python APIs and SQL projects during a software internship.')
    c.save()
    return out.getvalue()


def report():
    return ruhi.Report(summary='Review project outcomes.', areas=[ruhi.Area(
        area=area, status='supported', evidence='Python APIs', feedback='Describe the API and measurable result.')
        for area in ruhi.AREAS], strengths=['Relevant project'], improvements=['Add metrics'],
        interview_questions=['Explain the API design.'], extracted_skills=['Python'])


async def upload(client):
    response = await client.post('/api/v1/students/' + ident('own') + '/documents',
        data={'document_type_code': 'resume'}, files={'file': ('resume.pdf', pdf(), 'application/pdf')})
    assert response.status_code == 201, response.text
    return response.json()['id']


async def test_student_upload_officer_queue_analysis_and_staleness(client, monkeypatch, tmp_path):
    monkeypatch.setattr(settings(), 'storage_path', str(tmp_path))
    monkeypatch.setattr(ruhi, 'configured', lambda: True)
    calls = []
    async def fake(session, actor, task, payload, schema, instruction):
        calls.append(payload)
        return report()
    monkeypatch.setattr(ruhi, 'completion', fake)
    await sign_in(client, 'student')
    document = await upload(client)
    assert (await client.get(ROOT + '/resumes')).status_code == 403
    assert (await client.post(ROOT + '/resumes/' + document + '/analyze', json={'allow_external_processing': True})).status_code == 403
    await sign_in(client)
    listing = await client.get(ROOT + '/resumes')
    assert listing.status_code == 200, listing.text
    assert listing.json()['total'] == 1
    assert (await client.post(ROOT + '/resumes/' + document + '/analyze', json={})).status_code == 422
    response = await client.post(ROOT + '/resumes/' + document + '/analyze', json={'allow_external_processing': True})
    assert response.status_code == 200, response.text
    assert len(response.json()['report']['areas']) == 14
    assert response.json()['stale'] is False
    assert 'Python APIs' in calls[0]['resume']
    generator = app.dependency_overrides[db]()
    session = await anext(generator)
    doc = await session.get(Document, document)
    doc.record_version += 1
    await session.commit()
    await generator.aclose()
    listing = (await client.get(ROOT + '/resumes')).json()
    assert listing['items'][0]['analysis']['stale'] is True
    review = await client.post(ROOT + '/chat', json={'message': 'Show saved resume reviews for Own'})
    assert review.status_code == 200, review.text
    assert 'Outdated review' in review.json()['records'][0]['detail']
    assert 'document=' in review.json()['records'][0]['path']
    await sign_in(client, 'otherofficer')
    assert (await client.get(ROOT + '/resumes')).json()['total'] == 0
    assert (await client.post(ROOT + '/resumes/' + document + '/analyze', json={'allow_external_processing': True})).status_code == 404


async def test_invalid_evidence_and_pdf():
    parsed = report()
    ruhi.validate_evidence(parsed, 'Python APIs')
    with pytest.raises(HTTPException):
        ruhi.validate_evidence(parsed, 'No matching text')
    parsed.areas[0].area = parsed.areas[1].area
    with pytest.raises(HTTPException):
        ruhi.validate_evidence(parsed, 'Python APIs')
    assert 'Python APIs' in ruhi.extract_resume(pdf())
    with pytest.raises(HTTPException):
        ruhi.extract_resume(b'not pdf')


async def test_chat_authorization_and_local_retrieval(client, monkeypatch):
    plan = ruhi.Plan(intent='students', query='Student', reply='Invented student data')
    async def fake(*args, **kwargs):
        return plan
    monkeypatch.setattr(ruhi, 'completion', fake)
    await sign_in(client, 'student')
    body = {'message': 'Find students', 'allow_external_processing': True}
    assert (await client.post(ROOT + '/chat', json=body)).status_code == 403
    await sign_in(client)
    result = (await client.post(ROOT + '/chat', json=body)).json()
    assert len(result['records']) == 2
    assert 'Invented' not in result['reply']
    assert all('Foreign' not in x['title'] for x in result['records'])
    plan.query = '%'
    assert (await client.post(ROOT + '/chat', json=body)).json()['records'] == []
    await sign_in(client, 'student')
    assert (await client.post(ROOT + '/chat', json=body)).status_code == 403
    await sign_in(client)
    assert (await client.post(ROOT + '/chat', json={'message': 'Hi'})).json()['understanding']['method'] == 'clarification'


async def test_unconfigured_provider(client, monkeypatch):
    monkeypatch.setattr(settings(), 'ruhi_api_url', '')
    await sign_in(client)
    assert (await client.get(ROOT + '/status')).json()['configured'] is False
    response = await client.post(ROOT + '/chat', json={'message': 'Hi', 'allow_external_processing': True})
    assert response.status_code == 503


async def test_provider_json_validation_and_budget(client, monkeypatch):
    from pydantic import SecretStr
    c = settings()
    monkeypatch.setattr(c, 'ruhi_api_url', 'https://llm.example.com/v1/chat/completions')
    monkeypatch.setattr(c, 'ruhi_api_key', SecretStr('test-key'))
    monkeypatch.setattr(c, 'ruhi_model', 'test-model')
    monkeypatch.setattr(c, 'ruhi_daily_user', 2)
    original = httpx.AsyncClient
    captured = []
    def respond(request):
        captured.append(json.loads(request.content))
        if len(captured) == 1:
            return httpx.Response(200, json={'choices': [{'message': {'content': json.dumps({
                'intent': 'help', 'query': '', 'reply': 'Describe your project contributions clearly.'})}}]})
        return httpx.Response(200, json={'choices': [{'message': {'content': '{"intent":"execute_sql"}'}}]})
    monkeypatch.setattr(ruhi.httpx, 'AsyncClient', lambda **kwargs: original(transport=httpx.MockTransport(respond), **kwargs))
    await sign_in(client)
    body = {'message': 'Resume advice', 'allow_external_processing': True}
    first = await client.post(ROOT + '/chat', json=body)
    assert first.status_code == 200, first.text
    assert captured[0]['model'] == 'test-model' and captured[0]['store'] is False
    assert captured[0]['response_format'] == {'type': 'json_object'}
    assert (await client.post(ROOT + '/chat', json=body)).status_code == 502
    assert (await client.post(ROOT + '/chat', json=body)).status_code == 429
    assert len(captured) == 2


async def test_student_cannot_upload_other_files_or_peers(client, monkeypatch, tmp_path):
    monkeypatch.setattr(settings(), 'storage_path', str(tmp_path))
    await sign_in(client, 'student')
    # Own certification evidence is supported by the student document workflow.
    for owner, code in [('own', 'other'), ('peer', 'resume'), ('foreign', 'resume'),
                        ('peer', 'certification_evidence'), ('foreign', 'certification_evidence')]:
        response = await client.post('/api/v1/students/' + ident(owner) + '/documents',
            data={'document_type_code': code}, files={'file': ('resume.pdf', pdf(), 'application/pdf')})
        assert response.status_code in {403, 404}, response.text
    document = await upload(client)
    response = await client.post('/api/v1/students/' + ident('own') + '/documents/' + document + '/versions',
        data={'expected_version': 1}, files={'file': ('updated.pdf', pdf(), 'application/pdf')})
    assert response.status_code == 201, response.text
    assert response.json()['record_version'] == 2


async def test_all_200_commands_execute_against_scoped_apis(client):
    from backend.app.ruhi_commands import CATALOG, recognize
    from .test_phase2 import candidate
    await candidate(client)
    listing = (await client.get(ROOT + '/commands')).json()
    assert listing['total'] == 200
    assert len({c['id'] for c in listing['items']}) == 200
    for command in CATALOG:
        query = 'Synthetic' if command['requires_query'] else ''
        result = await client.post(ROOT + '/commands/' + command['id'] + '/execute', json={'query': query})
        assert result.status_code == 200, (command['id'], result.text)
        data = result.json()
        assert data['source_api'] == command['api'] and isinstance(data['total'], int)
        assert len(data['records']) <= (50 if command['action'] == 'group' else 10)
        assert 'Foreign' not in str(data['records'])
        assert recognize(command['command'].replace('{query}', 'Synthetic'))[0] == command['id']
    # Canonical commands bypass the LLM and external processing entirely.
    response = await client.post(ROOT + '/chat', json={'message': 'Count all students'})
    assert response.status_code == 200, response.text
    assert response.json()['total'] == 2 and response.json()['records'] == []
    assert (await client.post(ROOT + '/commands/execute_sql/execute', json={})).status_code == 422
    assert (await client.post(ROOT + '/commands/students.count/execute', json={'query': 'drop filters'})).status_code == 422


async def test_ruhi_requires_officer_role_on_every_endpoint(client, monkeypatch):
    calls = []
    async def no_provider(*args, **kwargs):
        calls.append(True)
        raise AssertionError('Unauthorized request reached provider')
    monkeypatch.setattr(ruhi, 'completion', no_provider)
    endpoints = [('GET', '/status', None), ('GET', '/commands', None), ('GET', '/resumes', None),
                 ('POST', '/chat', {'message': 'Count all students'}),
                 ('POST', '/commands/students.count/execute', {}),
                 ('POST', '/resumes/' + ident('own') + '/analyze', {'allow_external_processing': True})]
    for role in ['student', 'assistant']:
        await sign_in(client, role)
        assert (await client.get('/api/me')).json()['ruhi_access'] is False
        for method, path, body in endpoints:
            response = await client.request(method, ROOT + path, json=body) if body is not None else await client.request(method, ROOT + path)
            assert response.status_code == 403, (role, path, response.text)
    await sign_in(client)
    assert (await client.get('/api/me')).json()['ruhi_access'] is True
    assert calls == []


async def test_followups_preserve_search_paging_and_counts(client):
    from backend.app.models import Student
    generator = app.dependency_overrides[db]()
    session = await anext(generator)
    for i in range(25):
        session.add(Student(institution_id=ident('campus-a'), full_name=f'Paged {i:02}',
            roll_number=f'P{i:02}', registration_number=f'PREG{i:02}'))
    await session.commit()
    await generator.aclose()
    await sign_in(client)
    first = (await client.post(ROOT + '/chat', json={'message': 'Search students for Paged'})).json()
    assert first['total'] == 25 and len(first['records']) == 10
    second = (await client.post(ROOT + '/chat', json={'message': 'Next page', 'context': first['context']})).json()
    assert second['page'] == 2 and second['query_details']['search'] == 'Paged'
    assert {r['title'] for r in first['records']}.isdisjoint({r['title'] for r in second['records']})
    counted = (await client.post(ROOT + '/chat', json={'message': 'Count these', 'context': second['context']})).json()
    assert counted['total'] == 25 and counted['records'] == []
    restored = (await client.post(ROOT + '/chat', json={'message': 'Show these records', 'context': counted['context']})).json()
    assert restored['page'] == 2 and len(restored['records']) == 10
    ordered = (await client.post(ROOT + '/chat', json={'message': 'Sort descending', 'context': restored['context']})).json()
    assert ordered['page'] == 1 and ordered['query_details']['search'] == 'Paged'
    assert ordered['query_details']['sorts'] == [{'field': 'cgpa', 'direction': 'desc'}]
    missing = (await client.post(ROOT + '/chat', json={'message': 'Next page'})).json()
    assert 'Run a data command first' in missing['reply']


async def test_followup_context_cannot_cross_actors_or_be_forged(client):
    await sign_in(client)
    initial = (await client.post(ROOT + '/chat', json={'message': 'Show active students'})).json()
    counted = (await client.post(ROOT + '/chat', json={'message': 'Count these', 'context': initial['context']})).json()
    assert counted['query_details']['filters']['value'] == 'active'
    token = initial['context']
    assert (await client.post(ROOT + '/chat', json={'message': 'Next page', 'context': token + 'tampered'})).status_code == 409
    await sign_in(client, 'otherofficer')
    assert (await client.post(ROOT + '/chat', json={'message': 'Next page', 'context': token})).status_code == 409
    await sign_in(client, 'student')
    assert (await client.post(ROOT + '/chat', json={'message': 'Next page', 'context': token})).status_code == 403
