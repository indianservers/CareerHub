import io
from zipfile import ZipFile
import pytest
from fastapi import HTTPException,UploadFile
from starlette.datastructures import Headers
from pypdf import PdfWriter
from pypdf.generic import DictionaryObject,NameObject,TextStringObject,ArrayObject,NumberObject
from backend.app.core import settings
from backend.app.student360.documents import store
from backend.app.private_files import private_path,check_workbook_archive

pytestmark=pytest.mark.asyncio

def pdf(active=False):
    writer=PdfWriter();page=writer.add_blank_page(width=72,height=72)
    if active:
        action=DictionaryObject({NameObject('/S'):NameObject('/JavaScript'),NameObject('/JS'):TextStringObject('app.alert("synthetic");')})
        annotation=DictionaryObject({NameObject('/Type'):NameObject('/Annot'),NameObject('/Subtype'):NameObject('/Link'),
            NameObject('/Rect'):ArrayObject([NumberObject(0),NumberObject(0),NumberObject(20),NumberObject(20)]),NameObject('/A'):action})
        page[NameObject('/Annots')]=ArrayObject([writer._add_object(annotation)])
    result=io.BytesIO();writer.write(result);return result.getvalue()

async def test_nested_pdf_actions_and_disguised_extensions_are_rejected(tmp_path,monkeypatch):
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    for filename,content in [('resume.pdf',pdf(True)),('resume.exe',pdf())]:
        with pytest.raises(HTTPException)as error:
            await store(UploadFile(io.BytesIO(content),filename=filename,headers=Headers({'content-type':'application/pdf'})))
        assert error.value.status_code==422
    assert not list(tmp_path.iterdir())

async def test_production_document_upload_records_unscanned_without_scanner(tmp_path,monkeypatch):
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path));monkeypatch.setattr(settings(),'environment','production');monkeypatch.setattr(settings(),'malware_scanner',None)
    content=pdf()
    key,size,digest,status=await store(UploadFile(io.BytesIO(content),filename='resume.pdf',headers=Headers({'content-type':'application/pdf'})))
    assert status=='not_configured' and size==len(content)
    assert (tmp_path/key).read_bytes()==content
    assert len(digest)==64

@pytest.mark.parametrize('result',[1,2,'timeout'])
async def test_configured_scanner_still_rejects_detection_error_or_timeout(tmp_path,monkeypatch,result):
    import subprocess
    from types import SimpleNamespace
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path));monkeypatch.setattr(settings(),'environment','production');monkeypatch.setattr(settings(),'malware_scanner','synthetic-scanner')
    def scan(*args,**kwargs):
        if result=='timeout':raise subprocess.TimeoutExpired('synthetic-scanner',30)
        return SimpleNamespace(returncode=result)
    monkeypatch.setattr('backend.app.student360.documents.subprocess.run',scan)
    with pytest.raises(HTTPException)as error:
        await store(UploadFile(io.BytesIO(pdf()),filename='resume.pdf',headers=Headers({'content-type':'application/pdf'})))
    assert error.value.status_code==422
    assert not list(tmp_path.iterdir())

async def test_private_paths_and_workbook_container_boundaries(tmp_path,monkeypatch):
    monkeypatch.setattr(settings(),'storage_path',str(tmp_path))
    for key in ['../secret.env',str(tmp_path.parent/'secret.env')]:
        with pytest.raises(HTTPException):private_path(key)
    for entry in ['../escape.xml','/absolute.xml','xl/vbaProject.bin','xl/payload.exe']:
        content=io.BytesIO()
        with ZipFile(content,'w')as archive:archive.writestr(entry,'synthetic')
        with pytest.raises(HTTPException):check_workbook_archive(content.getvalue())

@pytest.mark.parametrize('path',[
    '/api/import/students',
    '/api/v1/students/import/preview',
    '/api/v1/operations/companies/import',
    '/api/v1/crm/companies/import/preview',
    '/api/v1/crm/contacts/import/preview',
    '/api/v1/lifecycle/results/import-preview',
    '/api/v1/master-hub/skills/import',
])
async def test_all_workbook_entrypoints_reject_unsafe_containers(client,path):
    from .conftest import sign_in,ident
    await sign_in(client)
    content=io.BytesIO()
    with ZipFile(content,'w')as archive:archive.writestr('../payload.xml','synthetic')
    response=await client.post(path,data={'drive_id':ident('synthetic-drive')},files={'file':('unsafe.xlsx',content.getvalue(),'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')})
    assert response.status_code==422,(path,response.text)
