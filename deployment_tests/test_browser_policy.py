import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('native_admin', ROOT / 'scripts/native_admin.py')
admin = importlib.util.module_from_spec(spec)
spec.loader.exec_module(admin)


class BrowserPolicyTests(unittest.TestCase):
    def test_sync_preserves_vhost_and_is_idempotent(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / 'campushub'
            original = ('server {\n    server_name portal.example;\n'
                        '    add_header Content-Security-Policy "old" always;\n'
                        '    location /api/ { proxy_pass http://127.0.0.1:8018; }\n'
                        '    location / { try_files $uri $uri/ /index.html; }\n}\n')
            target.write_text(original)
            with patch.object(admin, 'run_private') as run:
                admin.sync_browser_policy(target)
                updated = target.read_text()
                self.assertIn('server_name portal.example;', updated)
                self.assertIn('https://identitytoolkit.googleapis.com', updated)
                self.assertIn('frame-src https://trainingplacement-c10df.firebaseapp.com', updated)
                self.assertIn('gzip on;', updated)
                self.assertIn('font/ttf', updated)
                self.assertIn('application/octet-stream', updated)
                self.assertIn('location /api/ { proxy_pass http://127.0.0.1:8018; }', updated)
                self.assertEqual(run.call_count, 2)
                admin.sync_browser_policy(target)
                self.assertEqual(run.call_count, 2)

    def test_validation_failure_restores_original(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / 'campushub'
            original = '    add_header Content-Security-Policy "old" always;\n'
            target.write_text(original)
            with patch.object(admin, 'run_private', side_effect=[RuntimeError('invalid config'), '', '']):
                with self.assertRaises(RuntimeError):
                    admin.sync_browser_policy(target)
            self.assertEqual(target.read_text(), original)

    def test_unrecognized_vhost_refuses_change(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / 'campushub'
            target.write_text('server {}')
            with self.assertRaises(ValueError):
                admin.sync_browser_policy(target)
            self.assertEqual(target.read_text(), 'server {}')
