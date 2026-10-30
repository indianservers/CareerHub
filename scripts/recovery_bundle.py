"""Encrypted database + private-storage backup, requiring a quiesced application.

No restore overwrites a working database. verify decrypts/authenticates to a
private temporary directory and checks every checksum before invoking isolated DB
restore verification. BACKUP_ENCRYPTION_KEY is a base64 32-byte AES key.
"""
import argparse,base64,hashlib,json,os,secrets,subprocess,sys,tarfile,tempfile
from pathlib import Path
from datetime import datetime,timezone
from cryptography.hazmat.primitives.ciphers import Cipher,algorithms,modes
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from backend.app.core import settings
from sqlalchemy.engine import make_url
MAGIC=b'CAMPUS-BACKUP-1\n'

def key():
    try:value=base64.urlsafe_b64decode(os.environ['BACKUP_ENCRYPTION_KEY'])
    except Exception:raise RuntimeError('Configure BACKUP_ENCRYPTION_KEY privately') from None
    if len(value)!=32:raise RuntimeError('Backup encryption key must decode to 32 bytes')
    return value

def digest(path):
    with path.open('rb') as source:return hashlib.file_digest(source,'sha256').hexdigest()

def encrypt(source,target):
    nonce=secrets.token_bytes(12);cipher=Cipher(algorithms.AES(key()),modes.GCM(nonce)).encryptor();cipher.authenticate_additional_data(MAGIC)
    with source.open('rb') as incoming,target.open('xb') as output:
        output.write(MAGIC+nonce)
        while chunk:=incoming.read(1024*1024):output.write(cipher.update(chunk))
        output.write(cipher.finalize());output.write(cipher.tag)

def decrypt(source,target):
    with source.open('rb') as incoming:
        if incoming.read(len(MAGIC))!=MAGIC:raise RuntimeError('Invalid backup format')
        nonce=incoming.read(12);incoming.seek(-16,2);tag=incoming.read(16);end=incoming.tell()-16;incoming.seek(len(MAGIC)+12)
        cipher=Cipher(algorithms.AES(key()),modes.GCM(nonce,tag)).decryptor();cipher.authenticate_additional_data(MAGIC)
        with target.open('xb') as output:
            while incoming.tell()<end:output.write(cipher.update(incoming.read(min(1024*1024,end-incoming.tell()))))
            cipher.finalize()

def main():
    parser=argparse.ArgumentParser();parser.add_argument('action',choices=['backup','verify']);parser.add_argument('path',type=Path);parser.add_argument('--application-stopped',action='store_true');args=parser.parse_args()
    key()
    with tempfile.TemporaryDirectory(prefix='campus-recovery-') as temporary:
        work=Path(temporary)
        if args.action=='backup':
            if not args.application_stopped:parser.error('Stop API and workers first, then pass --application-stopped for a consistent database/files backup')
            storage=Path(settings().storage_path).resolve(strict=True)
            vault=Path(settings().google_drive_credentials_path).resolve()
            target=args.path.resolve()
            if target.is_relative_to(storage) or target.is_relative_to(vault):raise RuntimeError('Keep backups outside private storage and the Drive vault')
            if target.exists():raise RuntimeError('Backup target already exists')
            url=make_url(settings().migration_database_url or settings().database_url)
            tools=Path(os.environ['PG_BIN']);dump=work/'database.dump'
            command=[str(tools/('pg_dump.exe' if os.name=='nt' else 'pg_dump')),'-h',url.host,'-p',str(url.port or 5432),'-U',url.username,'-Fc','--no-owner','--no-acl','-f',str(dump),url.database]
            subprocess.run(command,env={**os.environ,'PGPASSWORD':url.password or ''},check=True,stdout=subprocess.DEVNULL)
            manifest={'created_at':datetime.now(timezone.utc).isoformat(),'files':{'database.dump':digest(dump)}}
            archive=work/'bundle.tar'
            with tarfile.open(archive,'w') as tar:
                tar.add(dump,arcname='database.dump')
                for prefix,root in [('storage',storage),('drive-vault',vault)]:
                    for path in sorted(root.rglob('*')):
                        if path.is_symlink():raise RuntimeError('Storage must not contain symbolic links')
                        if not path.is_file():continue
                        name=prefix+'/'+path.relative_to(root).as_posix();manifest['files'][name]=digest(path);tar.add(path,arcname=name,recursive=False)
                metadata=work/'manifest.json';metadata.write_text(json.dumps(manifest),encoding='utf-8');tar.add(metadata,arcname='manifest.json')
            try:encrypt(archive,target)
            except Exception:
                target.unlink(missing_ok=True);raise
            print(json.dumps({'backup':str(target),'files':len(manifest['files']),'sha256':digest(target),'encrypted':True}))
        else:
            archive=work/'bundle.tar';decrypt(args.path.resolve(strict=True),archive)
            extracted=work/'verified';extracted.mkdir()
            with tarfile.open(archive) as tar:
                members=tar.getmembers()
                if any(not m.isfile() or not (extracted/m.name).resolve().is_relative_to(extracted.resolve()) for m in members):raise RuntimeError('Unsafe backup member')
                if len({m.name for m in members})!=len(members):raise RuntimeError('Duplicate archive entries')
                tar.extractall(extracted,filter='data')
            manifest=json.loads((extracted/'manifest.json').read_text(encoding='utf-8'))
            actual={p.relative_to(extracted).as_posix() for p in extracted.rglob('*') if p.is_file() and p.name!='manifest.json'}
            if actual!=set(manifest['files']):raise RuntimeError('Backup manifest file list mismatch')
            for name,expected in manifest['files'].items():
                if digest(extracted/name)!=expected:raise RuntimeError('Backup checksum mismatch')
            subprocess.run([sys.executable,str(Path(__file__).with_name('backup_restore.py')),'verify',str(extracted/'database.dump')],check=True)
            print(json.dumps({'database_restore':'verified in isolated database','storage_files_verified':len(actual)-1,'working_storage_modified':False}))
if __name__=='__main__':main()
