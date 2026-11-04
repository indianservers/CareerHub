"""Bound release storage, keeping the active release and two recent predecessors."""
from pathlib import Path
import re
import shutil


def prune(root, active):
    root = Path(root)
    if root.resolve() != root or not root.is_dir():
        raise ValueError('Unexpected release storage path')
    active = Path(active).resolve(strict=True)
    if active.parent != root:
        raise ValueError('Active release must be inside the release directory')
    candidates = sorted(
        [path for path in root.iterdir() if re.fullmatch('[a-f0-9]{40}', path.name)
         and not path.is_symlink() and path.is_dir()],
        key=lambda path: path.stat().st_mtime, reverse=True,
    )
    keep = {active}
    for path in candidates:
        if len(keep) >= 3:
            break
        if (path / '.deployed').is_file():
            keep.add(path)
    for path in candidates:
        if path not in keep:
            if path.resolve().parent != root or path.is_symlink():
                raise ValueError('Unexpected release path')
            shutil.rmtree(path)
    print('Release retention applied: active plus up to two previous releases.')


if __name__ == '__main__':
    prune(Path('/opt/campushub/releases'), Path('/opt/campushub/current'))
