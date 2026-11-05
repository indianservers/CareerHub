"""Private, recoverable grid exports; file I/O runs off the API event loop."""
import asyncio,csv,io,uuid
from pathlib import Path
from sqlalchemy.ext.asyncio import async_sessionmaker
from openpyxl import Workbook
from ..models import User
from ..core import settings
from ..security import permissions
from ..operations.models import ExportJob
async def run(id,bind):
    factory=async_sessionmaker(bind,expire_on_commit=False)
    async with factory()as session:
        job=await session.get(ExportJob,id)
        if not job or job.status!='queued':return
        actor=await session.get(User,job.actor_id)
        try:
            if not actor or not actor.active or actor.institution_id!=job.institution_id or 'reports.read'not in await permissions(session,actor):raise ValueError('Export authorization unavailable')
            from ..operations.export_authorization import authorize
            await authorize(session,actor,job.request_data['fields'],job.request_data['grid_module'],job.institution_id,job.request_data)
            job.status='processing';await session.commit()
            folder=Path(settings().storage_path)/'exports';folder.mkdir(parents=True,exist_ok=True)
            fields=job.request_data['fields'];rows=job.request_data['rows'];fmt=job.request_data['format'];key=str(uuid.uuid4())+'.'+fmt;path=folder/key
            def safe(value):
                value=''if value is None else str(value)
                return "'"+value if value.lstrip().startswith(('=','+','-','@')) or value.startswith(('\t','\r'))else value
            if fmt=='xlsx':
                book=Workbook(write_only=True);sheet=book.create_sheet('Records');sheet.freeze_panes='A2';sheet.append(fields)
            else:await asyncio.to_thread(path.write_text,'\ufeff'+','.join(fields)+'\n',encoding='utf-8')
            for offset in range(0,len(rows),1000):
                chunk=[[safe(row.get(field))for field in fields]for row in rows[offset:offset+1000]]
                if fmt=='xlsx':
                    for row in chunk:sheet.append(row)
                else:
                    output=io.StringIO();csv.writer(output).writerows(chunk)
                    def append():
                        with path.open('a',encoding='utf-8',newline='')as file:file.write(output.getvalue())
                    await asyncio.to_thread(append)
                job.progress_count=min(offset+1000,len(rows));await session.commit()
            if fmt=='xlsx':await asyncio.to_thread(book.save,path)
            from ..storage.service import put
            try:
                key=await put(path.read_bytes(),job.institution_id,path.name,
                    'text/csv' if path.suffix=='.csv' else 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','exports',module='exports',record_type='export_job',record_id=job.id,uploaded_by=actor.id)
            finally:
                path.unlink(missing_ok=True)
            job.storage_key=key;job.status='ready';job.row_count=len(rows);await session.commit()
        except Exception as error:
            await session.rollback();job=await session.get(ExportJob,id);job.status='failed';job.error=str(error.detail) if isinstance(error,__import__('fastapi').HTTPException) else 'Grid export failed; verify authorization and source data';await session.commit()
