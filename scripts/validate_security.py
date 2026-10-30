"""Run security/API regressions against a fresh disposable PostgreSQL server."""
import argparse,asyncio,json,os,secrets,socket,subprocess,sys,tempfile,time
import asyncpg
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('tests',nargs='*',default=['backend/tests']);a=p.parse_args()
ART=Path(tempfile.mkdtemp(prefix='security-validation-',dir=ROOT/'.runtime'))
PG=Path(os.environ.get('PG_BIN',r'C:\Indian Servers\TheAuditor\.local-runtime\postgres\bin'))
with socket.socket() as sock:sock.bind(('127.0.0.1',0));port=sock.getsockname()[1]
env={**os.environ,'DATABASE_URL':f'postgresql+asyncpg://security_test@127.0.0.1:{port}/placement_test',
     'TEST_DATABASE_URL':f'postgresql+asyncpg://security_test@127.0.0.1:{port}/placement_test',
     'JWT_SECRET':secrets.token_urlsafe(48),'ENVIRONMENT':'test','STORAGE_PATH':str(ART/'storage'),
     'RESET_OUTBOX':str(ART/'outbox'),'SECURITY_ARTIFACT_DIR':str(ART)}
flags={'creationflags':subprocess.CREATE_NO_WINDOW} if os.name=='nt' else {}
result={'artifacts':str(ART),'database':'disposable placement_test','stages':{}}
def run(name,args):
    start=time.monotonic()
    with (ART/(name+'.log')).open('w',encoding='utf-8') as log:
        code=subprocess.run(list(map(str,args)),cwd=ROOT,env=env,stdout=log,stderr=subprocess.STDOUT,**flags).returncode
    result['stages'][name]={'exit_code':code,'seconds':round(time.monotonic()-start,3)}
    if code:raise RuntimeError(name+' failed')
started=False
async def create_database():
    connection=await asyncpg.connect(user='security_test',host='127.0.0.1',port=port,database='postgres')
    try:await connection.execute('CREATE DATABASE placement_test')
    finally:await connection.close()
try:
    run('initdb',[PG/'initdb.exe','-D',ART/'data','-U','security_test','-A','trust','--encoding=UTF8','--locale=C'])
    subprocess.run([str(PG/'pg_ctl.exe'),'-D',str(ART/'data'),'-l',str(ART/'postgres.log'),'-o',f'-p {port} -h 127.0.0.1','-w','start'],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,**flags);started=True
    asyncio.run(create_database())
    run('migrations',[sys.executable,'-m','alembic','-c','backend/alembic.ini','upgrade','head'])
    run('regressions',[sys.executable,'-m','pytest',*a.tests,'-q'])
    result['status']='passed'
except Exception as error:result['status']='failed';result['error']=str(error)
finally:
    if started:subprocess.run([str(PG/'pg_ctl.exe'),'-D',str(ART/'data'),'-m','fast','-w','stop'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,**flags)
    (ART/'validation.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
print(json.dumps(result,indent=2))
raise SystemExit(0 if result['status']=='passed' else 1)
