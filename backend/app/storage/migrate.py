"""Explicit, resumable legacy attachment copy. Dry-run unless --apply is supplied.

Run from repository root: python -m backend.app.storage.migrate --institution UUID
Use --apply --officer UUID only after configuring that college's destination.
Never deletes source files or rewrites business attachment references.
"""
import argparse
import asyncio
import hashlib
from sqlalchemy import select
from sqlalchemy.ext.asyncio import create_async_engine,async_sessionmaker
from ..core import Base,settings
from ..models import User,now
from ..student360.service import role_names
from . import service as svc
from .models import StoredFile

FIELDS={'storage_key','file_key','logo_reference'}
MODULES={'documents':'documents','student_document_versions':'documents','student_intake_attachments':'student_intake','companies':'companies','drive_attachments':'drives','offer_letters':'offers','export_jobs':'exports','report_runs':'reports'}

async def migrate(institution,officer=None,apply=False,limit=100):
    # Inventory needs the explicitly configured migration account, never a
    # student's or a web request's database connection.
    c=settings();engine=create_async_engine(c.migration_database_url or c.database_url,hide_parameters=True)
    factory=async_sessionmaker(engine,expire_on_commit=False)
    result={'mode':'copy' if apply else 'dry_run','discovered':0,'copied':0,'already_migrated':0,'failed':0}
    try:
        async with factory() as inventory:
            if apply:
                actor=await inventory.get(User,officer)
                if not actor or actor.institution_id!=institution or not actor.active or 'officer' not in await role_names(inventory,actor) or 'student' in await role_names(inventory,actor):
                    raise ValueError('Supply an active placement officer belonging to this college')
            for table in Base.metadata.sorted_tables:
                if 'institution_id' not in table.c or table.name=='stored_files':continue
                for field in FIELDS.intersection(table.c.keys()):
                    rows=(await inventory.execute(select(table).where(table.c.institution_id==institution,table.c[field].is_not(None)))).mappings()
                    for row in rows:
                        key=row[field]
                        if not key or key.startswith('cf:') or table.name=='student_intake_attachments' and row.get('kind')=='photo':continue
                        module=MODULES.get(table.name,'documents')
                        subdirectory='company-logos' if field=='logo_reference' else 'exports' if table.name=='export_jobs' else ''
                        async with svc.sessions()() as registry:
                            existing=await svc.registered(registry,key,institution,subdirectory)
                            if existing and existing.migrated_at:
                                result['already_migrated']+=1;continue
                        result['discovered']+=1
                        if not apply:continue
                        if result['copied']+result['failed']>=limit:return result
                        try:
                            content=await svc.read(key,institution,subdirectory)
                            filename=row.get('filename') or ('company-logo.jpg' if field=='logo_reference' else 'placement-report.'+row['format'] if row.get('format') else __import__('pathlib').Path(key).name if not key.startswith('gd:') else 'attachment.pdf')
                            mime=row.get('mime_type') or ('image/jpeg' if field=='logo_reference' else 'text/csv' if filename.endswith('.csv') else 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' if filename.endswith('.xlsx') else 'application/pdf')
                            new_key=await svc.put(content,institution,filename,mime,module=module,record_type=table.name,record_id=str(row['id']),uploaded_by=row.get('uploaded_by') or row.get('actor_id') or row.get('user_id') or officer)
                            if await svc.read(new_key,institution)!=content:raise ValueError('Copy integrity check failed')
                            async with svc.sessions()() as registry:
                                copied=await registry.get(StoredFile,new_key[3:]);copied.legacy_key=key;copied.legacy_subdirectory=subdirectory;copied.migrated_at=now();await registry.commit()
                            result['copied']+=1
                        except Exception:
                            result['failed']+=1
                            # Provider failure details are in the encrypted-account
                            # scoped register; do not log account data or contents.
            return result
    finally:await engine.dispose()

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--institution',required=True,type=__import__('uuid').UUID)
    parser.add_argument('--officer',type=__import__('uuid').UUID)
    parser.add_argument('--apply',action='store_true')
    parser.add_argument('--limit',type=int,default=100)
    args=parser.parse_args()
    if args.apply and not args.officer:parser.error('--apply requires --officer')
    print(__import__('json').dumps(asyncio.run(migrate(str(args.institution),str(args.officer) if args.officer else None,args.apply,max(1,args.limit))),indent=2))
