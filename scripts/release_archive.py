"""Extract a release only after validating its hash, commit and member paths."""
import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import tarfile


def extract(archive, destination, commit, digest):
    if not re.fullmatch('[a-f0-9]{40}', commit) or not re.fullmatch('[a-f0-9]{64}', digest):
        raise ValueError('Invalid commit or SHA256')
    destination = Path(destination)
    if destination.exists():
        raise ValueError('Release destination already exists; never overwrite a deployed release')
    with Path(archive).open('rb') as handle:
        if hashlib.file_digest(handle, 'sha256').hexdigest() != digest:
            raise ValueError('Release checksum mismatch')
        handle.seek(0)
        with tarfile.open(fileobj=handle, mode='r:gz') as package:
            members = package.getmembers()
            names = set()
            if sum(member.size for member in members) > 2_000_000_000 or len(members) > 30000:
                raise ValueError('Release exceeds extraction limits')
            for member in members:
                path = PurePosixPath(member.name)
                if path.is_absolute() or '..' in path.parts or '\\' in member.name or not (member.isfile() or member.isdir()):
                    raise ValueError('Unsafe release archive member')
                normalized = str(path)
                if normalized in names:
                    raise ValueError('Duplicate archive member')
                names.add(normalized)
            manifest = package.extractfile('release.json')
            if manifest is None or json.load(manifest).get('commit') != commit:
                raise ValueError('Release commit mismatch')
            for required in ['backend/requirements.lock.txt', 'scripts/native_admin.py', 'web/index.html']:
                if required not in names:
                    raise ValueError('Incomplete release')
            destination.mkdir(parents=True, mode=0o755)
            package.extractall(destination, members=members, filter='data')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archive', type=Path)
    parser.add_argument('destination', type=Path)
    parser.add_argument('commit')
    parser.add_argument('sha256')
    args = parser.parse_args()
    extract(args.archive, args.destination, args.commit, args.sha256)
