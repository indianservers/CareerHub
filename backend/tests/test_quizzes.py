from uuid import uuid4
from io import BytesIO
from openpyxl import load_workbook
from datetime import timedelta
import pytest
from .conftest import sign_in, complete_college_setup

root = '/api/auth/quizzes'
question = dict(prompt='2 + 2?', options=['3','4','5','6'], correct=1, explanation='Two pairs')


@pytest.mark.asyncio
async def test_officer_mock_history(client, monkeypatch):
    await sign_in(client)
    bank = (await client.post(root+'/banks', json={'title':'Numbers'})).json()['id']
    path = root+'/banks/'+bank
    assert (await client.post(path+'/items', json=question)).status_code == 200
    assert (await client.get(root+'/banks')).json()[0]['size'] == 1
    assert (await client.get(path+'/items')).json() == [question]
    mock = (await client.post(path+'/publish', json=dict(size=1, title='Test', minutes=5))).json()['id']
    start = root+'/mocks/'+mock+'/start'
    await sign_in(client,'otherofficer')
    await complete_college_setup(client)
    assert (await client.get(root+'/mocks')).json() == []
    assert (await client.post(path+'/items', json=question)).status_code == 404
    await sign_in(client,'student')
    assert (await client.get(root+'/banks')).status_code == 403
    assert (await client.post(path+'/items', json=question)).status_code == 403
    assert (await client.get(root+'/mocks')).json()[0]['id'] == mock
    run = (await client.post(start)).json()
    assert set(run['questions'][0]) == {'prompt','options'}
    submit = root+'/attempts/'+run['id']+'/submit'
    assert (await client.post(submit, json={'choices':[1]})).json()['score'] == 1
    assert (await client.post(submit, json={'choices':[0]})).json()['score'] == 1
    assert len((await client.get(root+'/history')).json()) == 1
    detail = root+'/history/'+run['id']
    assert (await client.get(detail)).json()['questions'] == [question]
    second = (await client.post(start)).json()
    assert second['id'] != run['id']
    from backend.app.models import now
    with monkeypatch.context() as clock:
        clock.setattr('backend.app.quizzes.now', lambda: now() + timedelta(minutes=6))
        late = await client.post(root+'/attempts/'+second['id']+'/submit', json={'choices':[1]})
        assert late.json()['score'] == 0
    assert len((await client.get(root+'/history')).json()) == 2
    await sign_in(client)
    assert (await client.get(detail)).status_code == 404
    assert (await client.post(root+'/mocks/'+mock+'/withdraw')).status_code == 200
    assert (await client.post(start)).status_code == 404
    assert (await client.get(root+'/reports/mocks')).json()[0]['published'] is False
    row = (await client.get(root+'/reports?mock='+mock)).json()[0]
    assert (row['roll'], row['rank'], row['average'], row['best']) == ('A1', 1, 50, 100)
    assert len((await client.get(root+'/reports?student='+row['student'])).json()) == 2
    book = load_workbook(BytesIO((await client.get(root+'/reports.xlsx')).content))
    assert book.active['C2'].value == 'A1'
    assert book['Attempts'].max_row == 3
    await sign_in(client,'otherofficer')
    assert (await client.get(root+'/reports')).json() == []
    await sign_in(client,'student')
    for endpoint in ['/reports', '/reports.xlsx', '/reports/mocks', '/template.xlsx']:
        assert (await client.get(root+endpoint)).status_code == 403
    assert (await client.get(detail)).json()['score'] == 1


@pytest.mark.asyncio
async def test_practice_retries(client):
    await sign_in(client,'student')
    data = dict(receipt=str(uuid4()), topic='Mixed', timed=True, questions=[question], choices=[None])
    for _ in range(2):
        assert (await client.post(root+'/practice', json=data)).json()['score'] == 0
    assert len((await client.get(root+'/history')).json()) == 1
    await sign_in(client)
    assert (await client.get(root+'/reports')).json() == []
    assert (await client.get(root+'/reports?practice=true')).json()[0]['rank'] is None


@pytest.mark.asyncio
async def test_import_preview_validation_and_commit(client):
    await sign_in(client)
    bank = (await client.post(root+'/banks', json={'title':'Excel'})).json()['id']
    path = root+'/banks/'+bank
    book = load_workbook(BytesIO((await client.get(root+'/template.xlsx')).content))
    sheet = book['Questions']
    sheet.append(['2 + 2?', 1, 2, 3, 4, 'D'])
    sheet.append(['3 + 2?', 1, 2, 3, '=3+2', 'D'])

    async def upload(confirm):
        output = BytesIO()
        book.save(output)
        response = await client.post(path+'/import',params={'confirm':confirm},
            files={'file':('questions.xlsx', output.getvalue())})
        assert response.status_code == 200, response.text
        return response.json()

    assert 'Row 3' in (await upload(True))['errors'][0]
    sheet['E3'] = 5
    assert (await upload(False))['count'] == 2
    assert (await client.get(path+'/items')).json() == []
    assert (await upload(True))['imported']
    assert len((await upload(True))['errors']) == 2
    assert len((await client.get(path+'/items')).json()) == 2


def test_ranking_ties_and_retries():
    from backend.app.quiz_reports import standings
    rows = [dict(student=s, name=s, roll=s, percent=p, mock_id=m, completed_at=None)
            for s, p, m in [('A',40,1),('A',100,1),('A',60,2),('B',80,1),('C',50,2)]]
    scores = standings(rows,False)
    assert [s['rank'] for s in scores] == [1,1,3]
    assert scores[0]['ranked_score'] == 80
