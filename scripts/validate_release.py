"""One-command local acceptance; all backend writes use a disposable PG server.

python scripts/validate_release.py
Retains logs/dump under .runtime/release-validation-*/; never resets working DB.
"""
import argparse
import asyncio
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import tempfile
import time
import asyncpg

ROOT=Path(__file__).resolve().parents[1]
(ROOT/'.runtime').mkdir(exist_ok=True)
parser=argparse.ArgumentParser()
parser.add_argument('--backend-only',action='store_true',help='Explicitly omit Flutter checks; recorded as not run')
parser.add_argument('--resume',type=Path,help='Resume the simulation on a previous disposable run after checks passed')
args=parser.parse_args()
PG=Path(os.environ.get('PG_BIN',r'C:\Indian Servers\TheAuditor\.local-runtime\postgres\bin'))
FLUTTER=os.environ.get('FLUTTER_BIN',r'C:\tools\flutter\bin\flutter.bat')
ART=args.resume.resolve() if args.resume else Path(tempfile.mkdtemp(prefix='release-validation-',dir=ROOT/'.runtime')).resolve()
if args.resume and (ART.parent!= (ROOT/'.runtime').resolve() or not ART.name.startswith('release-validation-') or not (ART/'validation.json').exists()):raise RuntimeError('Resume requires this runner’s existing disposable artifact directory')
with socket.socket() as s:s.bind(('127.0.0.1',0));port=s.getsockname()[1]
url=f'postgresql+asyncpg://release_test@127.0.0.1:{port}/placement_test'
env={**os.environ,'DATABASE_URL':url,'TEST_DATABASE_URL':url,'RELEASE_SIMULATION':'1',
     'RELEASE_ARTIFACT_DIR':str(ART),'STORAGE_PATH':str(ART/'storage'),
     'RESET_OUTBOX':str(ART/'reset-outbox'),'JWT_SECRET':secrets.token_urlsafe(48),
     'PG_BIN':str(PG),'BACKUP_ENCRYPTION_KEY':__import__('base64').urlsafe_b64encode(secrets.token_bytes(32)).decode()}
report={'artifact_directory':str(ART),'database':'disposable loopback server / placement_test','stages':{},
        'browser_e2e':{'status':'not_run','reason':'Requires a live browser session; not simulated by API tests'},
        'physical_hardware':{'status':'not_run'},'external_sandbox_providers':{'status':'not_configured'}}
if args.resume:
    report=json.loads((ART/'validation.json').read_text(encoding='utf-8'))
    if report.get('error'):report.setdefault('previous_failures',[]).append(report.pop('error'))
    assert report['stages']['postgresql_regression']['status']=='passed'
    report['resumed_simulation']=True
flags={'creationflags':subprocess.CREATE_NO_WINDOW} if os.name=='nt' else {}

def record():
    (ART/'validation.json').write_text(json.dumps(report,indent=2),encoding='utf-8')

def run(stage,command,cwd=ROOT,check=True):
    print(stage,flush=True);started=time.perf_counter()
    if (ART/(stage+'.log')).exists():
        import shutil
        shutil.copy2(ART/(stage+'.log'),ART/(stage+'.previous-'+str(time.time_ns())+'.log'))
    with (ART/(stage+'.log')).open('w',encoding='utf-8') as log:
        result=subprocess.run(list(map(str,command)),cwd=cwd,env=env,stdout=log,stderr=subprocess.STDOUT,**flags)
    report['stages'][stage]={'status':'passed' if result.returncode==0 else 'failed',
        'exit_code':result.returncode,'seconds':round(time.perf_counter()-started,3),'log':stage+'.log'}
    record()
    if check and result.returncode:raise RuntimeError(f'{stage} failed; inspect {ART/(stage+".log")}')
    return result.returncode

async def create():
    c=await asyncpg.connect(user='release_test',host='127.0.0.1',port=port,database='postgres')
    await c.execute('CREATE DATABASE placement_test');await c.close()

started=False
try:
    if not args.resume:run('initdb',[PG/'initdb.exe','-D',ART/'data','-U','release_test','-A','trust','--encoding=UTF8','--locale=C'])
    # pg_ctl must not inherit the runner output pipe through the server process.
    subprocess.run([str(PG/'pg_ctl.exe'),'-D',str(ART/'data'),'-l',str(ART/'postgres.log'),'-o',f'-p {port} -h 127.0.0.1','-w','start'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,check=True,**flags)
    started=True
    if not args.resume:
        asyncio.run(create())
        run('migration_upgrade',[sys.executable,'-m','alembic','-c','backend/alembic.ini','upgrade','head'])
        run('migration_rollback',[sys.executable,'-m','alembic','-c','backend/alembic.ini','downgrade','-1'])
        run('migration_reupgrade',[sys.executable,'-m','alembic','-c','backend/alembic.ini','upgrade','head'])
    if not args.backend_only and not args.resume:
        run('flutter_analyze',[FLUTTER,'analyze','--no-pub'],ROOT/'frontend')
        run('flutter_tests',[FLUTTER,'test','--no-pub'],ROOT/'frontend')
    elif args.backend_only:report['stages']['flutter']={'status':'not_run','reason':'--backend-only'}
    if not args.resume:run('postgresql_regression',[sys.executable,'-m','pytest','backend/tests','-q'])
    if not args.resume or report['stages'].get('real_world_simulation',{}).get('status')!='passed':
        run('real_world_simulation',[sys.executable,'-m','pytest','backend/simulations/test_real_world.py','-q','-s'])
    run('stress_and_reconciliation',[sys.executable,'scripts/release_stress_checks.py'])
    run('backup',[PG/'pg_dump.exe','-h','127.0.0.1','-p',str(port),'-U','release_test','-Fc','--no-owner','--no-acl','-f',ART/'simulation.dump','placement_test'])
    run('restore_verification',[sys.executable,'scripts/backup_restore.py','verify',ART/'simulation.dump'])
    run('encrypted_bundle',[sys.executable,'scripts/recovery_bundle.py','backup',ART/'simulation.bundle','--application-stopped'])
    run('encrypted_bundle_restore',[sys.executable,'scripts/recovery_bundle.py','verify',ART/'simulation.bundle'])
    report['status']='available_checks_passed'
except Exception as error:
    report['status']='failed';report['error']=str(error)
finally:
    if started:
        subprocess.run([str(PG/'pg_ctl.exe'),'-D',str(ART/'data'),'-m','fast','-w','stop'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,**flags)
    record()
print(json.dumps(report,indent=2))
raise SystemExit(0 if report['status']=='available_checks_passed' else 1)
