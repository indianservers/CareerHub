"""Verify, replicate and retain encrypted recovery bundles in provisioned folders.

The index is authenticated; retention never touches unindexed files. Invoke
from the institution's maintenance scheduler after stopping API and workers.
"""
import argparse,hashlib,hmac,json,os,re,secrets,shutil,subprocess,sys
from datetime import datetime,timedelta,timezone
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from scripts.recovery_bundle import MAGIC,key,digest
from backend.app.core import settings
from sqlalchemy.engine import make_url
NAME=re.compile(r'placement-[0-9]{8}T[0-9]{6}Z-[a-f0-9]{8}\.bundle')
INDEX='.placement-backup-index.json'

def member(root,name,exists=True):
    if not NAME.fullmatch(name):raise ValueError('Invalid managed backup name')
    path=root/name
    if path.is_symlink() or path.resolve().parent!=root:raise ValueError('Backup path leaves its provisioned directory')
    if exists and not path.is_file():raise ValueError('Managed backup file is unavailable')
    return path

def signature(payload):
    signing=hmac.new(key(),b'placement-backup-policy-index-v1',hashlib.sha256).digest()
    return hmac.new(signing,json.dumps(payload,sort_keys=True,separators=(',',':')).encode(),hashlib.sha256).hexdigest()

def load_index(local,replica):
    path=local/INDEX
    if path.is_symlink():raise ValueError('Backup index cannot be a symbolic link')
    if not path.exists():return {'local':str(local),'replica':str(replica),'records':[]}
    value=json.loads(path.read_text(encoding='utf-8'));signed=value.pop('signature',None)
    if not signed or not hmac.compare_digest(signed,signature(value)):raise ValueError('Backup index authentication failed; no files were removed')
    if value['local']!=str(local) or value['replica']!=str(replica):raise ValueError('Backup index belongs to a different destination pair')
    return value

def save_index(local,index):
    target=local/INDEX
    if target.is_symlink():raise ValueError('Backup index cannot be a symbolic link')
    temporary=local/('.backup-index-'+secrets.token_hex(8)+'.tmp')
    try:
        with temporary.open('x',encoding='utf-8') as output:
            json.dump({**index,'signature':signature(index)},output,indent=2);output.flush();os.fsync(output.fileno())
        os.replace(temporary,target)
    finally:temporary.unlink(missing_ok=True)

def replicate(source,replica):
    destination=member(replica,source.name,False)
    if destination.exists():
        if digest(source)!=digest(destination):raise ValueError('A different replica already uses this name')
        return destination
    temporary=replica/(source.name+'.'+secrets.token_hex(6)+'.part')
    try:
        with source.open('rb') as incoming,temporary.open('xb') as output:
            if incoming.read(len(MAGIC))!=MAGIC:raise ValueError('Only encrypted CampusHub bundles may be replicated')
            incoming.seek(0);shutil.copyfileobj(incoming,output,1024*1024);output.flush();os.fsync(output.fileno())
        if not hmac.compare_digest(digest(source),digest(temporary)):raise ValueError('Replica checksum mismatch')
        os.replace(temporary,destination)
    finally:temporary.unlink(missing_ok=True)
    return destination

def retain(local,replica,index,days,minimum,current=None):
    cutoff=(current or datetime.now(timezone.utc))-timedelta(days=days)
    ordered=sorted(index['records'],key=lambda row:row['created_at'],reverse=True)
    removed=[];kept=[]
    for row in ordered[:minimum]:
        source=member(local,row['name']);copy=member(replica,row['name'])
        if not row.get('verified_at') or digest(source)!=row['sha256'] or digest(copy)!=row['sha256']:raise ValueError('Newest recovery copies are not intact; retention stopped')
    for position,row in enumerate(ordered):
        created=datetime.fromisoformat(row['created_at'])
        if position<minimum or created>=cutoff:
            kept.append(row);continue
        source=member(local,row['name']);copy=member(replica,row['name'])
        # Only authenticated, previously restore-verified snapshots with intact
        # copies are candidates. A damaged/missing copy stops destructive work.
        if not row.get('verified_at') or digest(source)!=row['sha256'] or digest(copy)!=row['sha256']:raise ValueError('Retention verification failed; repair backups before retention')
        source.unlink();copy.unlink();removed.append(row['name'])
        index['records']=[item for item in ordered if item['name'] not in removed]
        save_index(local,index)
    index['records']=kept
    save_index(local,index)
    return removed

def policy(path):
    value=json.loads(path.read_text(encoding='utf-8'))
    if set(value)!={'local_directory','replica_directory','retention_days','minimum_snapshots'}:raise ValueError('Unknown or missing backup policy field')
    local=(path.parent/value['local_directory']).resolve(strict=True);replica=(path.parent/value['replica_directory']).resolve(strict=True)
    storage=Path(settings().storage_path).resolve()
    if not local.is_dir() or not replica.is_dir() or local==replica or local.is_relative_to(replica) or replica.is_relative_to(local):raise ValueError('Provision distinct, non-nested backup directories')
    if local.is_relative_to(storage) or replica.is_relative_to(storage):raise ValueError('Backup destinations must be outside private document storage')
    if type(value['retention_days']) is not int or not 1<=value['retention_days']<=3650 or type(value['minimum_snapshots']) is not int or not 2<=value['minimum_snapshots']<=1000:raise ValueError('Choose 1–3650 retention days and at least two retained snapshots')
    return value,local,replica

def main():
    parser=argparse.ArgumentParser();parser.add_argument('policy',type=Path);parser.add_argument('--application-stopped',action='store_true');args=parser.parse_args()
    if not args.application_stopped:parser.error('Stop API and workers before invoking this maintenance job')
    value,local,replica=policy(args.policy.resolve(strict=True));index=load_index(local,replica)
    name='placement-'+datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')+'-'+secrets.token_hex(4)+'.bundle';target=member(local,name,False)
    command=[sys.executable,str(Path(__file__).with_name('recovery_bundle.py'))]
    verification=dict(os.environ)
    verify_url=os.environ.get('BACKUP_VERIFICATION_DATABASE_URL')
    if verify_url:
        if make_url(verify_url).host not in {'127.0.0.1','localhost'}:raise ValueError('Restore verification requires a dedicated loopback database')
        verification.update(DATABASE_URL=verify_url,ENVIRONMENT='test')
    elif settings().environment=='production':raise ValueError('Configure a dedicated BACKUP_VERIFICATION_DATABASE_URL')
    subprocess.run([*command,'backup',str(target),'--application-stopped'],check=True)
    subprocess.run([*command,'verify',str(target)],check=True,env=verification)
    copy=replicate(target,replica)
    stamp=datetime.now(timezone.utc).isoformat()
    index['records'].append({'name':name,'sha256':digest(target),'created_at':stamp,'verified_at':stamp})
    save_index(local,index)
    removed=retain(local,replica,index,value['retention_days'],value['minimum_snapshots'])
    print(json.dumps({'verified_backup':name,'replica_verified':digest(copy)==digest(target),'retained_snapshots':len(index['records']),'expired_snapshots_removed':len(removed),'production_destination_acceptance':'operator must verify replica storage is off-machine and access-controlled'}))
if __name__=='__main__':main()
