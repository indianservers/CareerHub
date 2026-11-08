import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('native_admin_settings', ROOT / 'scripts/native_admin.py')
admin = importlib.util.module_from_spec(spec)
spec.loader.exec_module(admin)


class ReleaseSettingsTests(unittest.TestCase):
    def test_optional_mfa_preserves_secrets_and_original_backup(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            runtime = root / 'runtime.env'
            original = 'REQUIRE_STAFF_MFA=true\nJWT_SECRET=unchanged-private-value\n'
            runtime.write_text(original)
            (root / 'release.json').write_text(json.dumps({'runtime_settings': {'REQUIRE_STAFF_MFA': False}}))
            with patch.object(admin, 'ROOT', root):
                admin.apply_release_settings(root)
                self.assertIn("REQUIRE_STAFF_MFA='false'", runtime.read_text())
                self.assertIn('JWT_SECRET=unchanged-private-value', runtime.read_text())
                admin.apply_release_settings(root)
            self.assertEqual((root / 'runtime.env.before-auth-policy').read_text(), original)

    def test_invalid_settings_never_touch_runtime(self):
        for overrides in [{'JWT_SECRET': False}, {'REQUIRE_STAFF_MFA': 'false'}, []]:
            with self.subTest(overrides=overrides), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                (root / 'runtime.env').write_text('REQUIRE_STAFF_MFA=true\n')
                (root / 'release.json').write_text(json.dumps({'runtime_settings': overrides}))
                with patch.object(admin, 'ROOT', root), self.assertRaises(ValueError):
                    admin.apply_release_settings(root)
                self.assertEqual((root / 'runtime.env').read_text(), 'REQUIRE_STAFF_MFA=true\n')

