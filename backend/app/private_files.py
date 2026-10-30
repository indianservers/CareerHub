"""Validate private file boundaries and untrusted workbook containers."""
import io,stat
from pathlib import Path,PurePosixPath
from zipfile import ZipFile,BadZipFile
from fastapi import HTTPException
from .core import settings

def private_path(key,subdirectory=''):
    root=Path(settings().storage_path).resolve()
    candidate=(root/subdirectory/str(key)).resolve()
    if candidate==root or not candidate.is_relative_to(root):raise HTTPException(404,'File unavailable')
    return candidate

def check_workbook_archive(content):
    try:
        with ZipFile(io.BytesIO(content)) as archive:
            entries=archive.infolist()
            if len(entries)>1000 or sum(entry.file_size for entry in entries)>30_000_000:raise ValueError()
            for entry in entries:
                path=PurePosixPath(entry.filename.replace('\\','/'))
                if path.is_absolute() or '..'in path.parts or entry.flag_bits&1 or stat.S_ISLNK(entry.external_attr>>16):raise ValueError()
                if path.suffix.lower()in {'.bin','.exe','.dll','.js','.vbs','.ps1','.com','.bat','.cmd'}:raise ValueError()
    except (BadZipFile,ValueError,RuntimeError):
        raise HTTPException(422,'Workbook contains unsafe entries or exceeds decompression limits')
