import hashlib
import importlib.util
import io
import json
from pathlib import Path
import stat
import tarfile
import tempfile
import unittest
import os

ROOT = Path(__file__).resolve().parents[1]


def module(name):
    spec = importlib.util.spec_from_file_location(name, ROOT / 'scripts' / (name + '.py'))
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


config = module('native_config')
release = module('release_archive')
retention = module('native_prune')


class PrivateConfigurationTests(unittest.TestCase):
    def test_private_credentials_are_distinct_and_generation_never_overwrites(self):
        with tempfile.TemporaryDirectory() as folder:
            target = Path(folder) / 'private'
            config.generate(target, 'Campus.Example.org', 'admin@example.org')
            runtime = (target / 'runtime.env').read_text()
            passwords = json.loads((target / 'db-roles.json').read_text())
            self.assertEqual(6, len(set(passwords.values())))
            self.assertNotIn('DATABASE_ADMIN_URL', runtime)
            self.assertNotIn('MALWARE_SCANNER', runtime)
            self.assertIn('DATABASE_MAX_OVERFLOW=0', runtime)
            self.assertIn('REQUIRE_STAFF_MFA=false', runtime)
            self.assertIn('https://campus.example.org', runtime)
            self.assertNotIn(next(iter(passwords.values())), (target / 'deployment.json').read_text())
            before = (target / 'maintenance.env').read_bytes()
            with self.assertRaises(ValueError):
                config.generate(target, 'campus.example.org', 'admin@example.org')
            self.assertEqual(before, (target / 'maintenance.env').read_bytes())
            if __import__('os').name == 'posix':
                self.assertEqual(0o600, stat.S_IMODE((target / 'maintenance.env').stat().st_mode))

    def test_invalid_domain_and_repository_paths_are_refused_before_writing(self):
        with tempfile.TemporaryDirectory() as folder:
            target = Path(folder) / 'private'
            for domain in ['https://example.org', 'example.org;id', '../example.org', 'localhost']:
                with self.assertRaises(ValueError):
                    config.generate(target, domain, 'admin@example.org')
            self.assertFalse(target.exists())
        with self.assertRaises(ValueError):
            config.generate(ROOT / 'forbidden-secrets', 'example.org', 'admin@example.org')


class ReleaseExtractionTests(unittest.TestCase):
    commit = 'a' * 40

    def archive(self, folder, extra=None, commit=None):
        path = Path(folder) / 'release.tar.gz'
        files = {'release.json': json.dumps({'commit': commit or self.commit}).encode(),
                 'backend/requirements.lock.txt': b'', 'scripts/native_admin.py': b'', 'web/index.html': b'web'}
        with tarfile.open(path, 'w:gz') as archive:
            for name, data in files.items():
                info = tarfile.TarInfo(name)
                info.size = len(data)
                archive.addfile(info, io.BytesIO(data))
            if extra:
                archive.addfile(extra, io.BytesIO(b'x') if extra.isfile() else None)
        return path, hashlib.sha256(path.read_bytes()).hexdigest()

    def test_valid_release_and_existing_release_protection(self):
        with tempfile.TemporaryDirectory() as folder:
            archive, digest = self.archive(folder)
            target = Path(folder) / 'destination'
            release.extract(archive, target, self.commit, digest)
            self.assertEqual(b'web', (target / 'web/index.html').read_bytes())
            with self.assertRaises(ValueError):
                release.extract(archive, target, self.commit, digest)

    def test_hash_and_commit_mismatches_do_not_create_destination(self):
        with tempfile.TemporaryDirectory() as folder:
            archive, digest = self.archive(folder, commit='b' * 40)
            target = Path(folder) / 'destination'
            for checksum in ['0' * 64, digest]:
                with self.assertRaises(ValueError):
                    release.extract(archive, target, self.commit, checksum)
                self.assertFalse(target.exists())

    def test_traversal_and_symlinks_are_rejected_before_extraction(self):
        with tempfile.TemporaryDirectory() as folder:
            target = Path(folder) / 'destination'
            traversal = tarfile.TarInfo('../escape')
            traversal.size = 1
            symlink = tarfile.TarInfo('web/escape')
            symlink.type = tarfile.SYMTYPE
            symlink.linkname = '/etc/passwd'
            for member in [traversal, symlink]:
                archive, digest = self.archive(folder, extra=member)
                with self.assertRaises(ValueError):
                    release.extract(archive, target, self.commit, digest)
                self.assertFalse(target.exists())


class ReleaseRetentionTests(unittest.TestCase):
    def test_active_and_recent_successful_releases_survive_pruning(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            paths = []
            for number in range(1, 6):
                path = root / (str(number) * 40)
                path.mkdir()
                if number != 5:
                    (path / '.deployed').touch()
                os.utime(path, (number, number))
                paths.append(path)
            (root / 'operator-notes').mkdir()
            retention.prune(root, paths[0])
            self.assertTrue(paths[0].exists())  # Active even though oldest.
            self.assertFalse(paths[1].exists())
            self.assertTrue(paths[2].exists())
            self.assertTrue(paths[3].exists())
            self.assertFalse(paths[4].exists())  # Failed release.
            self.assertTrue((root / 'operator-notes').exists())

    def test_outside_active_path_refuses_to_prune(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder) / 'releases'
            root.mkdir()
            candidate = root / ('a' * 40)
            candidate.mkdir()
            with self.assertRaises(ValueError):
                retention.prune(root.resolve(), Path(folder))
            self.assertTrue(candidate.exists())


if __name__ == '__main__':
    unittest.main()
