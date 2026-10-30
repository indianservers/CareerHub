"""Run directory PostgreSQL tests in an isolated temporary local server.

The test fixture deliberately only accepts a database named placement_test. A
separate loopback server avoids interference from another chat's test runs.
"""
import asyncio
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import asyncpg

root=Path(__file__).resolve().parents[1]
pg=Path(os.environ.get('PG_BIN',r'C:\Indian Servers\TheAuditor\.local-runtime\postgres\bin'))
runtime=root/'.runtime';runtime.mkdir(exist_ok=True)
folder=Path(tempfile.mkdtemp(prefix='directory-pg-test-',dir=runtime))
with socket.socket() as listener:
    listener.bind(('127.0.0.1',0));port=listener.getsockname()[1]
flags={'creationflags':subprocess.CREATE_NO_WINDOW} if os.name=='nt' else {}
def run(*args,**kw):
    kw.pop('stdout',None)
    if str(args[0]).endswith('pg_ctl.exe'):
        return subprocess.run(list(map(str,args)),cwd=root,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,check=True,**flags,**kw)
    result=subprocess.run(list(map(str,args)),cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,**flags,**kw)
    with (folder/'validation.log').open('a',encoding='utf-8') as log:log.write(result.stdout or '')
    if result.returncode:
        print((result.stdout or '')[-30000:],flush=True)
        result.check_returncode()
    return result
run(pg/'initdb.exe','-D',folder/'data','-U','directory_test','-A','trust','--encoding=UTF8','--locale=C',stdout=subprocess.DEVNULL)
run(pg/'pg_ctl.exe','-D',folder/'data','-l',folder/'server.log','-o',f'-p {port} -h 127.0.0.1','-w','start',stdout=subprocess.DEVNULL)
async def create():
    connection=await asyncpg.connect(user='directory_test',host='127.0.0.1',port=port,database='postgres')
    await connection.execute('CREATE DATABASE placement_test');await connection.close()
try:
    asyncio.run(create())
    url=f'postgresql+asyncpg://directory_test@127.0.0.1:{port}/placement_test'
    env={**os.environ,'DATABASE_URL':url,'TEST_DATABASE_URL':url}
    run(sys.executable,'-m','alembic','-c','backend/alembic.ini','upgrade','head',env=env)
    tests=sys.argv[1:] or ['backend/tests/test_student_directory.py','backend/tests/test_student_intake.py','backend/tests/test_student_exchange_review.py','backend/tests/test_student360.py']
    run(sys.executable,'-m','pytest',*tests,'-q',env=env)
finally:
    run(pg/'pg_ctl.exe','-D',folder/'data','-m','fast','-w','stop',stdout=subprocess.DEVNULL)
print('Isolated PostgreSQL directory validation passed.')
