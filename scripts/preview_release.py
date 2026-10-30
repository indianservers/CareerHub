"""Serve the retained disposable simulation for manual browser acceptance.

python scripts/preview_release.py .runtime/release-validation-...
Keeps the working API/database untouched. Ctrl+C stops owned processes/server.
"""
import argparse,json,os
from pathlib import Path
import secrets,socket,subprocess,sys

ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('artifacts',type=Path);args=p.parse_args()
art=args.artifacts.resolve()
if art.parent!=(ROOT/'.runtime').resolve() or not art.name.startswith('release-validation-') or not(art/'simulation.json').exists():raise RuntimeError('Select a retained disposable simulation')
def free_port():
    with socket.socket() as s:s.bind(('127.0.0.1',0));return s.getsockname()[1]
pgport,apiport,webport=free_port(),free_port(),free_port()
pg=Path(os.environ.get('PG_BIN',r'C:\Indian Servers\TheAuditor\.local-runtime\postgres\bin'))
flags={'creationflags':subprocess.CREATE_NO_WINDOW}if os.name=='nt'else{}
env={**os.environ,'DATABASE_URL':f'postgresql+asyncpg://release_test@127.0.0.1:{pgport}/placement_test','STORAGE_PATH':str(art/'storage'),'JWT_SECRET':secrets.token_urlsafe(48),'CORS_ORIGINS':json.dumps([f'http://localhost:{webport}'])}
processes=[];logs=[];started=False
try:
    subprocess.run([str(pg/'pg_ctl.exe'),'-D',str(art/'data'),'-l',str(art/'preview-postgres.log'),'-o',f'-p {pgport} -h 127.0.0.1','-w','start'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,check=True,**flags)
    started=True
    with (art/'preview-build.log').open('w',encoding='utf-8')as out:
        subprocess.run([os.environ.get('FLUTTER_BIN',r'C:\tools\flutter\bin\flutter.bat'),'build','web','--release','--no-pub','--no-wasm-dry-run',f'--dart-define=API_BASE_URL=http://localhost:{apiport}/api','--output',str(art/'web')],cwd=ROOT/'frontend',env=env,stdout=out,stderr=subprocess.STDOUT,check=True,**flags)
    for name,command in [('api',[sys.executable,'-m','uvicorn','backend.app.main:app','--host','127.0.0.1','--port',str(apiport),'--no-access-log']),('web',[sys.executable,'-m','http.server',str(webport),'--bind','127.0.0.1','--directory',str(art/'web')])]:
        log=(art/('preview-'+name+'.log')).open('w',encoding='utf-8');logs.append(log)
        processes.append(subprocess.Popen(command,cwd=ROOT,env=env,stdout=log,stderr=log,**flags))
    info={'url':f'http://localhost:{webport}/','api':f'http://localhost:{apiport}/api','scope':'retained synthetic disposable database; separate host from working API cookie scope'}
    (art/'preview.json').write_text(json.dumps(info,indent=2),encoding='utf-8');print(json.dumps(info),flush=True)
    import time
    while all(proc.poll()is None for proc in processes):time.sleep(1)
finally:
    for proc in processes:
        if proc.poll()is None:
            proc.terminate()
            try:proc.wait(timeout=10)
            except subprocess.TimeoutExpired:proc.kill();proc.wait()
    for log in logs:log.close()
    if started:subprocess.run([str(pg/'pg_ctl.exe'),'-D',str(art/'data'),'-m','fast','-w','stop'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,**flags)
