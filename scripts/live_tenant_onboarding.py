"""Live local acceptance using two new, isolated synthetic colleges.

Reads the private local operator file; never prints credentials or tokens.
Synthetic colleges are closed at the end, preserving an auditable test history.
"""
import json
from pathlib import Path
import secrets
import sys
import httpx

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend.app.core import settings


def run():
    config = settings()
    if config.environment != 'development' or not config.onboarding_enabled:
        raise SystemExit('This acceptance script requires enabled local development onboarding')
    credentials = json.loads((ROOT / '.runtime/multitenant-platform-access.json').read_text())
    client = httpx.Client(base_url='http://localhost:8018/api', timeout=60)
    suffix = secrets.token_hex(4).upper()
    password = 'Synthetic-' + secrets.token_urlsafe(24) + 'A1'
    result = {'colleges': [], 'checks': {}}

    def call(method, path, body=None, token=None, expected=200):
        response = client.request(method, path, json=body, headers={'Authorization': 'Bearer ' + token} if token else {})
        if response.status_code != expected:
            # No response payload can accidentally disclose sensitive input.
            raise AssertionError(f'{method} {path}: expected {expected}, received {response.status_code}')
        return response.json()

    def login(email, secret):
        return call('POST', '/auth/login', {'email': email, 'password': secret})['access_token']

    def signup(kind, body):
        response = call('POST', '/auth/onboarding/' + kind + '-signup', body, expected=202)
        row = call('POST', '/auth/onboarding/status', {'token': response['receipt']})
        token = (Path(config.onboarding_outbox) / (row['id'] + '.txt')).read_text()
        call('POST', '/auth/onboarding/verify-email', {'token': token})
        return row['id']

    platform = login(credentials['email'], credentials['password'])
    tenants = []
    try:
        for label in ['A', 'B']:
            code = 'SYNTH-MT-' + label + '-' + suffix
            email = 'college-' + label.lower() + '-' + suffix.lower() + '@example.com'
            request_id = signup('college', {'name': 'Synthetic Officer ' + label, 'email': email, 'password': password,
                'college_name': 'SYNTHETIC Multi-tenant College ' + label, 'college_code': code, 'location': 'Synthetic QA only'})
            call('POST', f'/auth/onboarding/college-requests/{request_id}/review',
                {'decision': 'approve', 'note': 'Synthetic local acceptance request'}, platform)
            officer = login(email, password)
            me = call('GET', '/me', token=officer)
            tenant = {'id': me['institution_id'], 'code': code, 'officer': officer}
            tenants.append(tenant)
            student_email = 'student-' + label.lower() + '-' + suffix.lower() + '@example.com'
            request_id = signup('student', {'name': 'Synthetic Student ' + label, 'email': student_email, 'password': password,
                'college_code': code, 'roll_number': 'SAME-ROLL', 'registration_number': 'SAME-REG'})
            call('POST', f'/auth/onboarding/student-requests/{request_id}/review',
                {'decision': 'approve', 'note': 'Synthetic identity and roster checked'}, officer)
            tenant['student'] = login(student_email, password)
            tenant['student_id'] = call('GET', '/me', token=tenant['student'])['student_id']
            call('GET', f"/v1/students/{tenant['student_id']}/360", token=tenant['student'])
            company = call('POST', '/companies', {'name': 'Synthetic Company ' + label}, officer, expected=201)
            tenant['company_id'] = company['id']
            rows = call('GET', '/students', token=officer)['items']
            assert len(rows) == 1 and rows[0]['id'] == tenant['student_id']
            result['colleges'].append({'code': code, 'id': tenant['id']})
        a, b = tenants
        call('GET', '/students/' + b['student_id'], token=a['officer'], expected=404)
        call('GET', '/students/' + a['student_id'], token=b['student'], expected=404)
        call('GET', '/companies/' + b['company_id'], token=a['officer'], expected=404)
        call('GET', '/auth/onboarding/student-requests', token=a['student'], expected=403)
        call('GET', '/auth/onboarding/college-requests', token=a['officer'], expected=403)
        call('PATCH', '/auth/onboarding/tenants/' + b['id'], {'status': 'suspended', 'note': 'Synthetic suspension acceptance check'}, platform)
        call('GET', '/me', token=b['student'], expected=401)
        call('GET', '/me', token=a['student'])
        result['checks'] = {name: True for name in ['college_approval', 'student_approval', 'same_roll_in_different_colleges',
            'student_profile', 'college_scoped_lists', 'foreign_student_denied', 'foreign_company_denied',
            'student_cannot_approve', 'officer_cannot_manage_platform', 'suspension_revokes_access', 'other_college_remains_active']}
        result['status'] = 'passed'
    finally:
        for tenant in tenants:
            call('PATCH', '/auth/onboarding/tenants/' + tenant['id'], {'status': 'closed', 'note': 'Synthetic acceptance complete; keep history and disable access'}, platform)
        client.close()
        (ROOT / '.runtime' / 'tenant-live-acceptance.json').write_text(json.dumps(result, indent=2), encoding='utf-8')
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    run()
