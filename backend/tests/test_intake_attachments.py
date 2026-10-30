import io
import pytest
from PIL import Image
from .conftest import sign_in
from .test_student_intake import draft,payload
from .test_security_uploads import pdf
pytestmark=pytest.mark.asyncio
ROOT='/api/v1/student-intake/drafts/'

async def upload(client,id,version,kind='document',target=''):
    content=pdf();name='resume.pdf';mime='application/pdf'
    if kind=='photo':
        output=io.BytesIO();Image.new('RGB',(40,40),'blue').save(output,format='PNG');content=output.getvalue();name='photo.png';mime='image/png'
    response=await client.post(ROOT+id+'/attachments',data={'expected_version':str(version),'kind':kind,'document_type_code':'resume','target_key':target},files={'file':(name,content,mime)})
    assert response.status_code==201,response.text
    return response.json()

async def test_files_survive_resume_and_publish_atomically(client):
    await sign_in(client);id=await draft(client,payload())
    document=await upload(client,id,1)
    photo=await upload(client,id,2,'photo')
    restored=(await client.get(ROOT+id)).json()
    assert restored['record_version']==3 and len(restored['attachments'])==2
    assert 'storage_key' not in str(restored)
    file_id=document['attachment']['id']
    assert (await client.get(ROOT+id+'/attachments/'+file_id)).content.startswith(b'%PDF')
    response=await client.post(ROOT+id+'/submit',params={'expected_version':3})
    assert response.status_code==201,response.text
    student=response.json()['student_id']
    docs=(await client.get('/api/v1/students/'+student+'/documents')).json()['items']
    assert len(docs)==1 and docs[0]['document_type_code']=='resume'
    assert (await client.get('/api/v1/students/'+student+'/photo')).headers['content-type']=='image/jpeg'
    assert (await client.get(ROOT+id+'/attachments/'+file_id)).status_code==404
    retry=await client.post(ROOT+id+'/submit',params={'expected_version':3})
    assert retry.status_code==201 and retry.json()['already_submitted']
    assert len((await client.get('/api/v1/students/'+student+'/documents')).json()['items'])==1

async def test_attachment_scope_and_optimistic_mutations(client):
    await sign_in(client);id=await draft(client,payload());result=await upload(client,id,1);file=result['attachment']['id']
    assert (await client.delete(ROOT+id+'/attachments/'+file,params={'expected_version':1})).status_code==409
    await sign_in(client,'assistant')
    assert (await client.get(ROOT+id+'/attachments/'+file)).status_code==403
    await sign_in(client,'otherofficer')
    assert (await client.get(ROOT+id+'/attachments/'+file)).status_code==404
    await sign_in(client)
    assert (await client.delete(ROOT+id+'/attachments/'+file,params={'expected_version':2})).status_code==200
    assert not (await client.get(ROOT+id)).json()['attachments']

async def test_failed_attachment_link_keeps_files_and_rolls_back_student(client):
    await sign_in(client);id=await draft(client,payload())
    response=await client.post(ROOT+id+'/attachments',data={'expected_version':'1','kind':'document','document_type_code':'certification_evidence','target_key':'missing-record'},files={'file':('evidence.pdf',pdf(),'application/pdf')})
    assert response.status_code==201,response.text
    response=await client.post(ROOT+id+'/submit',params={'expected_version':2})
    assert response.status_code==422,response.text
    assert (await client.get('/api/v1/student-intake/search',params={'q':'INT1'})).json()['total']==0
    restored=(await client.get(ROOT+id)).json()
    assert restored['student_id'] is None and len(restored['attachments'])==1
    file=restored['attachments'][0]['id']
    fixed=await client.patch(ROOT+id+'/attachments/'+file,json={'expected_version':2,'target_key':None})
    assert fixed.status_code==200
    assert (await client.post(ROOT+id+'/submit',params={'expected_version':3})).status_code==201
