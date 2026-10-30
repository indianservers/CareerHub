import base64,json,os
from datetime import datetime,timezone
import pytest
from scripts.backup_policy import load_index,save_index,retain,replicate,digest,member,MAGIC

def fixture(tmp_path,monkeypatch):
    monkeypatch.setenv('BACKUP_ENCRYPTION_KEY',base64.urlsafe_b64encode(os.urandom(32)).decode())
    local=tmp_path/'local';replica=tmp_path/'replica';local.mkdir();replica.mkdir()
    return local.resolve(),replica.resolve()

def add(local,replica,index,day):
    name=f'placement-2020010{day}T000000Z-0000000{day}.bundle'
    source=local/name;source.write_bytes(MAGIC+os.urandom(64));replicate(source,replica)
    index['records'].append({'name':name,'sha256':digest(source),'created_at':f'2020-01-0{day}T00:00:00+00:00','verified_at':f'2020-01-0{day}T00:00:00+00:00'})
    save_index(local,index);return source

def test_retention_only_removes_authenticated_verified_owned_snapshots(tmp_path,monkeypatch):
    local,replica=fixture(tmp_path,monkeypatch);index=load_index(local,replica)
    for day in [1,2,3,4]:add(local,replica,index,day)
    unrelated=local/'placement-unmanaged.bundle';unrelated.write_bytes(b'keep me')
    removed=retain(local,replica,index,30,2,datetime(2026,1,1,tzinfo=timezone.utc))
    assert len(removed)==2 and len(index['records'])==2 and unrelated.exists()
    assert len(list(replica.glob('*.bundle')))==2
    assert len(load_index(local,replica)['records'])==2

def test_tampering_or_damaged_latest_copy_prevents_retention(tmp_path,monkeypatch):
    local,replica=fixture(tmp_path,monkeypatch);index=load_index(local,replica)
    files=[add(local,replica,index,day) for day in [1,2,3]]
    (replica/files[-1].name).write_bytes(b'corrupt')
    with pytest.raises(ValueError):retain(local,replica,index,1,2)
    assert all(path.exists() for path in files)
    manifest=local/'.placement-backup-index.json';value=json.loads(manifest.read_text());value['records']=[];manifest.write_text(json.dumps(value))
    with pytest.raises(ValueError):load_index(local,replica)
    with pytest.raises(ValueError):member(local,'../../outside.bundle')
