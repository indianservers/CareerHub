"""Only for disposable GitHub integration hosts, never a real officer account."""
import json
import os
import sys
from pathlib import Path
import time
import urllib.request

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))


def main():
    if os.environ.get('NATIVE_SMOKE_DISPOSABLE') != 'true':
        raise ValueError('Requires a disposable integration host')
    from native_admin import load_environment
    load_environment(Path('/etc/campushub'))
    from backend.app.mfa import totp
    from backend.app.core import settings

    def request(path, payload=None, token=None):
        headers = {'Host': 'ci.example.org', 'Origin': 'https://ci.example.org'}
        if payload is not None:
            headers['Content-Type'] = 'application/json'
        if token:
            headers['Authorization'] = 'Bearer ' + token
        req = urllib.request.Request('http://127.0.0.1:8018/api' + path,
            data=json.dumps(payload).encode() if payload is not None else None, headers=headers)
        with urllib.request.urlopen(req, timeout=30) as response:
            return json.load(response), response.headers

    login, headers = request('/auth/login', {'email': 'ci@example.org', 'password': os.environ['BOOTSTRAP_PASSWORD']})
    if settings().require_staff_mfa:
        assert login['mfa_required'] and login['enrollment_secret'] and 'access_token' not in login
        proof = {'challenge': login['challenge'], 'code': totp(login['enrollment_secret'], int(time.time()) // 30)}
        verified, headers = request('/auth/mfa/verify', proof)
        assert verified['access_token'] and verified['recovery_codes']
    else:
        assert login['access_token'] and not login.get('mfa_required')
        assert 'enrollment_secret' not in login and 'challenge' not in login
        verified = login
    assert any('Secure' in cookie and 'HttpOnly' in cookie for cookie in headers.get_all('Set-Cookie'))
    me, _ = request('/me', token=verified['access_token'])
    assert me['email'] == 'ci@example.org'
    ready, _ = request('/v1/system/readiness', token=verified['access_token'])
    assert next(item for item in ready['checks'] if item['id'] == 'scanner')['state'] == 'disabled'
    print('Native configured authentication policy, officer access, secure cookies and scanner-disabled readiness passed.')


if __name__ == '__main__':
    main()
