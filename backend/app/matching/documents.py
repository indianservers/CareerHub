"""Bounded text extraction only; no OCR, macros, external references or execution."""
import io,re,asyncio
from zipfile import ZipFile
from xml.etree import ElementTree
from fastapi import HTTPException
from pypdf import PdfReader
from ..private_files import check_workbook_archive
from ..core import settings

async def extract(file):
    content=await file.read(5_000_001);name=file.filename or ''
    if len(content)>5_000_000:raise HTTPException(413,'Maximum requirement document size is 5 MB')
    if name.lower().endswith('.pdf'):
        # Reuse existing safe PDF inspection, malware scanner and private storage.
        from starlette.datastructures import UploadFile,Headers
        from ..student360.documents import store
        from ..private_files import private_path
        upload=UploadFile(io.BytesIO(content),filename=name,headers=Headers({'content-type':'application/pdf'}))
        key,*_=await store(upload)
        try:
            def read():
                reader=PdfReader(io.BytesIO(content),strict=True)
                if len(reader.pages)>60:raise HTTPException(422,'Maximum 60 pages for text extraction')
                return [{'location':'page '+str(i+1),'text':(page.extract_text() or '')[:50001]} for i,page in enumerate(reader.pages)]
            locations=await asyncio.to_thread(read)
        finally:private_path(key).unlink(missing_ok=True)
    elif name.lower().endswith('.docx'):
        check_workbook_archive(content)
        if settings().environment=='production' and not settings().malware_scanner:raise HTTPException(503,'Configure document malware scanning before uploads')
        if settings().malware_scanner:
            from pathlib import Path
            import tempfile,subprocess
            with tempfile.TemporaryDirectory() as folder:
                path=Path(folder)/'requirement.docx';path.write_bytes(content)
                try:result=await asyncio.to_thread(subprocess.run,[settings().malware_scanner,'--no-summary',str(path)],capture_output=True,timeout=30)
                except (OSError,subprocess.TimeoutExpired):raise HTTPException(503,'Document scanner unavailable or timed out; try a pasted description')
                if result.returncode!=0:raise HTTPException(422,'Document scanner rejected the file')
        try:
            with ZipFile(io.BytesIO(content)) as archive:
                if sum(x.file_size for x in archive.infolist())>10_000_000 or any('/embeddings/' in x.filename for x in archive.infolist()):raise ValueError()
                xml=archive.read('word/document.xml')
            if b'<!DOCTYPE' in xml or b'<!ENTITY' in xml:raise ValueError()
            root=ElementTree.fromstring(xml)
            paragraphs=root.findall('.//{http://schemas.openxmlformats.org/wordprocessingml/2006/main}p')
            locations=[{'location':'paragraph '+str(i+1),'text':''.join(p.itertext())} for i,p in enumerate(paragraphs) if ''.join(p.itertext()).strip()]
        except (ValueError,KeyError,ElementTree.ParseError):raise HTTPException(422,'Invalid/unsafe DOCX. Use a text-based PDF/DOCX without embedded content.')
    else:raise HTTPException(422,'Use a text-based PDF or DOCX; macros, images and other formats are unsupported')
    text='\n\n'.join(x['text'] for x in locations)
    if len(text)>50000:raise HTTPException(422,'Maximum extracted text is 50,000 characters')
    if len(re.sub(r'\s','',text))<10:raise HTTPException(422,'No usable text found. Scanned documents require OCR, which is not configured; paste the job description instead.')
    return name[:200],text,locations
