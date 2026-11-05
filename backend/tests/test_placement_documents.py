"""Placement document privacy, hierarchy, version and retry regressions."""
import io
from zipfile import ZipFile, ZipInfo
import pytest
from pypdf import PdfWriter
from sqlalchemy import select
from backend.app.storage import service
from backend.app.storage.models import StoredFile, Connection, Policy
from backend.app.models import Document
from backend.app.student360.models import DocumentVersion
from .conftest import sign_in, ident
from .test_cloud_storage import cloud

pytestmark = pytest.mark.asyncio
DOCX = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'

def pdf(width=72):
    out = io.BytesIO(); writer = PdfWriter(); writer.add_blank_page(width=width, height=72); writer.write(out)
    return out.getvalue()

def docx(external=False):
    out = io.BytesIO()
    with ZipFile(out, 'w') as archive:
        archive.writestr(ZipInfo('[Content_Types].xml'), '<Types/>')
        archive.writestr(ZipInfo('word/document.xml'), '<document><p>Private resume text</p></document>')
        if external:
            archive.writestr(ZipInfo('word/_rels/document.xml.rels'), '<Relationships><Relationship TargetMode="External" Type="template" Target="https://example.com"/></Relationships>')
    return out.getvalue()

async def submit(client, student='own', category='resume', content=None, name='resume.pdf', mime='application/pdf'):
    return await client.post('/api/v1/students/'+ident(student)+'/documents', data={'document_type_code':category}, files={'file':(name, content or pdf(), mime)})

async def test_resume_google_only_hierarchy_duplicates_and_tenant_access(cloud):
    client, factory, objects, _, _ = cloud
    # A different default provider must never receive a student resume.
    async with factory() as session:
        session.add(Policy(institution_id=ident('campus-a'),module='*',provider='box',connection_id=ident('storage-box'),folder_id='college-root',updated_by=ident('officer')))
        await session.commit()
    await sign_in(client, 'student')
    first = await submit(client); assert first.status_code == 201, first.text
    duplicate = await submit(client); assert duplicate.json()['id'] == first.json()['id']
    assert len(objects) == 1
    async with factory() as session:
        row = await session.scalar(select(StoredFile))
        assert row.provider == 'google_drive' and row.student_id == ident('own') and row.document_category == 'resume'
        assert row.cloud_folder_id == 'college-root/Students/Unassigned Batch/'+ident('own')+'/Resumes'
        assert await session.scalar(select(__import__('sqlalchemy').func.count()).select_from(DocumentVersion)) == 1
    assert (await submit(client, student='peer')).status_code == 404
    assert (await submit(client, student='foreign')).status_code == 404
    identifier = first.json()['id']
    await sign_in(client, 'otherofficer')
    for suffix in ['download', 'download?preview=true', 'versions']:
        assert (await client.get('/api/v1/documents/'+identifier+'/'+suffix)).status_code == 404

async def test_docx_resume_replacement_keeps_old_bytes_and_current_label(cloud):
    client, factory, objects, _, _ = cloud
    await sign_in(client, 'student')
    first = (await submit(client)).json()
    path = '/api/v1/students/'+ident('own')+'/documents/'+first['id']
    replaced = await client.post(path+'/versions', data={'expected_version':first['record_version']}, files={'file':('new.docx',docx(),DOCX)})
    assert replaced.status_code == 201, replaced.text
    assert len(objects) == 2
    old = await client.get('/api/v1/documents/'+first['id']+'/download?version=1')
    assert old.content == pdf() and old.headers['content-type'].startswith('application/pdf')
    new = await client.get('/api/v1/documents/'+first['id']+'/download')
    assert new.content == docx() and new.headers['content-type'].startswith(DOCX)
    preview = await client.get('/api/v1/documents/'+first['id']+'/download?preview=true')
    assert 'Private resume text' in preview.json()['text']
    metadata = (await client.get('/api/v1/students/'+ident('own')+'/documents')).json()['items']
    assert metadata[0]['is_current_resume'] is True
    stale = await client.post(path+'/versions',data={'expected_version':first['record_version']},files={'file':('new.docx',docx(),DOCX)})
    assert stale.status_code == 409 and len(objects) == 2
    unsafe = await submit(client, content=docx(True), name='unsafe.docx', mime=DOCX)
    assert unsafe.status_code == 422 and len(objects) == 2

async def test_own_certificate_upload_preview_and_confirmed_delete(cloud):
    client, factory, objects, _, _ = cloud
    await sign_in(client, 'student')
    created = await submit(client, category='certification_evidence', name='certificate.pdf')
    assert created.status_code == 201, created.text
    row = created.json(); url='/api/v1/students/'+ident('own')+'/documents/'+row['id']+'/delete'
    assert (await client.get('/api/v1/documents/'+row['id']+'/download?preview=true')).status_code == 200
    assert (await client.post(url,json={'expected_version':1})).status_code == 422
    assert (await client.post(url,json={'expected_version':1,'confirmed':True})).status_code == 200
    assert (await client.get('/api/v1/students/'+ident('own')+'/documents')).json()['items'] == []
    assert len(objects) == 1 and not next(iter(objects.values()))['deleted']
    # Archival retains history; foreign identities cannot access it by ID.
    await sign_in(client,'otherofficer')
    assert (await client.get('/api/v1/documents/'+row['id']+'/download?version=1')).status_code == 404


async def test_certificate_images_and_configured_upload_limit(cloud,monkeypatch):
    from PIL import Image
    from backend.app.core import settings
    client, factory, objects, _, _ = cloud
    await sign_in(client,'student')
    image=io.BytesIO();Image.new('RGB',(16,16),'blue').save(image,format='PNG')
    created=await submit(client,category='certification_evidence',content=image.getvalue(),name='certificate.png',mime='image/png')
    assert created.status_code==201,created.text
    preview=await client.get('/api/v1/documents/'+created.json()['id']+'/download?preview=true')
    assert preview.status_code==200 and preview.json()['image_base64']
    assert (await submit(client,content=image.getvalue(),name='resume.png',mime='image/png')).status_code==422
    monkeypatch.setattr(settings(),'storage_max_file_bytes',100)
    limits=(await client.get('/api/v1/document-types')).json()
    assert limits['max_file_bytes']==100
    assert (await submit(client)).status_code==413
    assert len(objects)==1

async def test_disconnected_google_never_falls_back_and_interrupted_retry_reuses_operation(cloud):
    client, factory, objects, failures, _ = cloud
    await sign_in(client,'student')
    from backend.app.storage.providers import StorageError
    failures.append(StorageError('upload_interrupted','Retry'))
    failed=await submit(client); assert failed.status_code == 503
    async with factory() as session:
        operation = (await session.scalar(select(StoredFile))).id
    retried=await submit(client); assert retried.status_code == 201
    async with factory() as session:
        rows=(await session.scalars(select(StoredFile))).all()
        assert len(rows)==1 and rows[0].id==operation and rows[0].attempts==2
        google=await session.get(Connection,ident('storage-google_drive'));google.state='disconnected';await session.commit()
    assert (await submit(client,content=pdf(90))).status_code==503
    assert len(objects)==1


async def test_concurrent_duplicate_submissions_create_one_document_and_remote_file(cloud):
    import asyncio
    client, factory, objects, _, _ = cloud
    await sign_in(client,'student')
    responses=await asyncio.gather(submit(client),submit(client))
    assert [response.status_code for response in responses] == [201,201]
    assert responses[0].json()['id']==responses[1].json()['id']
    assert len(objects)==1
    async with factory() as session:
        assert len((await session.scalars(select(Document))).all())==1


async def test_uncertain_remote_response_reconciles_the_same_operation(cloud,monkeypatch):
    client, factory, objects, _, _ = cloud
    from backend.app.storage.providers import StorageError
    original=service.Adapter
    interrupted=True
    class Uncertain(original):
        async def upload(self,*args):
            nonlocal interrupted
            remote=await super().upload(*args)
            if interrupted:
                interrupted=False
                raise StorageError('upload_interrupted','Response was lost')
            return remote
    monkeypatch.setattr(service,'Adapter',Uncertain)
    await sign_in(client,'student')
    assert (await submit(client)).status_code==503
    assert len(objects)==1
    assert (await submit(client)).status_code==201
    assert len(objects)==1

async def test_offer_letters_associate_company_drive_offer_and_versions(cloud):
    client, factory, objects, _, _ = cloud
    from .test_phase2 import candidate, offer_data, LIFE
    from .test_student360 import post
    company, drive, role, application = await candidate(client)
    current=(await client.get(LIFE+'/applications/'+application['id'])).json()
    await post(client,LIFE+'/applications/'+application['id']+'/status',{'status':'selected','expected_version':current['record_version']})
    offer=await post(client,LIFE+'/offers',offer_data(application))
    url=LIFE+'/offers/'+offer['id']+'/letter'
    first=await client.post(url,data={'expected_version':offer['record_version']},files={'file':('offer.pdf',pdf(),'application/pdf')})
    assert first.status_code==201, first.text
    second=await client.post(url,data={'expected_version':first.json()['record_version']},files={'file':('offer.pdf',pdf(90),'application/pdf')})
    assert second.status_code==201 and second.json()['version']==2
    assert (await client.get(url+'?version=1')).content==pdf()
    another=await post(client,LIFE+'/offers',offer_data(application))
    separate=await client.post(LIFE+'/offers/'+another['id']+'/letter',data={'expected_version':1},files={'file':('offer.pdf',pdf(),'application/pdf')})
    assert separate.status_code==201
    async with factory() as session:
        rows=(await session.scalars(select(StoredFile).where(StoredFile.offer_id==offer['id']))).all()
        assert len(rows)==2
        for row in rows:
            assert row.student_id==ident('own') and row.company_id==company['id'] and row.placement_drive_id==drive['id'] and row.provider=='google_drive'
            assert row.cloud_folder_id.endswith('/Companies/'+company['id']+'/'+drive['id']+'/Offer Letters/'+ident('own'))
        other=(await session.scalars(select(StoredFile).where(StoredFile.offer_id==another['id']))).one()
        assert other.cloud_file_id not in {row.cloud_file_id for row in rows}
    await sign_in(client,'student')
    assert (await client.get(url)).status_code==404  # unreleased draft
    await sign_in(client,'otherofficer')
    assert (await client.get(url)).status_code==404
