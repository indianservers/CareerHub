"""Local PostgreSQL backup and restore verification; never restores over working DB.

python scripts/backup_restore.py backup
python scripts/backup_restore.py verify .runtime/backups/<file>.dump
"""
import argparse,asyncio,json,os,secrets,subprocess,sys
from datetime import datetime,timezone
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import asyncpg
from sqlalchemy.engine import make_url
from backend.app.core import settings

async def main():
 parser=argparse.ArgumentParser();parser.add_argument('action',choices=['backup','verify']);parser.add_argument('file',nargs='?');args=parser.parse_args()
 url=make_url(settings().database_url)
 if url.host not in {'localhost','127.0.0.1'}:raise RuntimeError('This utility is restricted to local PostgreSQL')
 tools=Path(os.environ.get('PG_BIN',r'C:\Indian Servers\TheAuditor\.local-runtime\postgres\bin'))
 env={**os.environ,'PGPASSWORD':url.password or ''}
 common=['-h',url.host,'-p',str(url.port or 5432),'-U',url.username]
 def run(program,arguments):
  result=subprocess.run([str(tools/(program+'.exe'if os.name=='nt'else program)),*common,*arguments],env=env,capture_output=True,text=True)
  if result.returncode:raise RuntimeError(program+' failed: '+result.stderr[:1000])
 if args.action=='backup':
  folder=Path('.runtime/backups');folder.mkdir(parents=True,exist_ok=True)
  path=folder/('placement-'+datetime.now(timezone.utc).strftime('%Y%m%d-%H%M%S')+'.dump')
  await asyncio.to_thread(run,'pg_dump',['-Fc','--no-owner','--no-acl','-f',str(path),url.database])
  print(json.dumps({'backup':str(path.resolve()),'bytes':path.stat().st_size,'includes':'Database only; back up private document storage separately.'}));return
 if not args.file:parser.error('verify requires a custom-format backup path')
 path=Path(args.file).resolve(strict=True)
 name='placement_restore_'+secrets.token_hex(6)
 connection=await asyncpg.connect(user=url.username,password=url.password,database='postgres',host=url.host,port=url.port)
 await connection.execute('CREATE DATABASE "'+name+'"')
 try:
  assert name!=url.database and name.startswith('placement_restore_')
  await asyncio.to_thread(run,'pg_restore',['--exit-on-error','--no-owner','--no-acl','-d',name,str(path)])
  check=await asyncpg.connect(user=url.username,password=url.password,database=name,host=url.host,port=url.port)
  try:
   assert await check.fetchval('SELECT current_database()')==name
   counts={table:await check.fetchval('SELECT count(*) FROM '+table)for table in ['students','companies','student_applications','student_offers']}
   result={'isolated_database':name,'migration':await check.fetchval('SELECT version_num FROM alembic_version'),'counts':counts,'size_bytes':await check.fetchval('SELECT pg_database_size(current_database())'),'restore':'passed'}
   Path('.runtime/restore-verification.json').write_text(json.dumps(result,indent=2));print(json.dumps(result))
  finally:await check.close()
 finally:
  await connection.execute('DROP DATABASE "'+name+'"');await connection.close()
asyncio.run(main())
