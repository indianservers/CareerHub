"""Officer-visible deployment configuration inventory; never exposes secrets."""
from pathlib import Path
from fastapi import APIRouter,Depends
from .core import settings
from .security import require
router=APIRouter(prefix='/api/v1/system',tags=['Deployment readiness'])

@router.get('/readiness')
async def readiness(actor=Depends(require('admin.write'))):
    c=settings()
    def check(id,label,configured,detail):
        return {'id':id,'label':label,'state':'configured' if configured else 'needs_configuration','detail':detail}
    return {'environment':c.environment,'production_acceptance_complete':False,'checks':[
        check('mfa','Authenticator encryption',bool(c.mfa_encryption_key),'Key material is configured privately; no key is returned here.'),
        check('mfa_policy','Require staff MFA',c.require_staff_mfa,'Enforcement also rejects older sessions that never completed MFA.'),
        check('smtp','Email transport',bool(c.smtp_host and c.smtp_sender),'TLS SMTP acceptance and actual inbox delivery require an account test.'),
        check('whatsapp','WhatsApp Business transport',bool(c.whatsapp_access_token and c.whatsapp_phone_number_id and c.whatsapp_api_version),'Approved sender, templates and signed callback acceptance require the institution account.'),
        check('external','External delivery switch',c.external_delivery_enabled,'Each institution channel also needs an explicit external-mode configuration.'),
        check('recovery','Password recovery email',c.recovery_email_enabled and c.external_delivery_enabled and bool(c.smtp_host and c.mfa_encryption_key),'Recovery emails use a committed encrypted outbox; uncertain sends are not automatically repeated.'),
        ({'id':'scanner','label':'Upload scanner','state':'disabled','detail':'Optional scanner disabled by deployment choice. Accepted uploads are recorded as not_configured, not malware-scanned.'} if not c.malware_scanner else check('scanner','Upload scanner',Path(c.malware_scanner).is_file(),'Configured executable existence does not establish current signatures or malware acceptance. Configured scan failures reject uploads.')),
        check('database_roles','Separate database service accounts',all([c.auth_database_url,c.student_database_url,c.student_write_database_url,c.migration_database_url,c.worker_database_url]),'Production startup checks actual role privileges and row security.'),
        check('https','HTTPS configuration',c.cookie_secure and all(origin.startswith('https://') for origin in c.cors_origins),'Actual DNS, certificate chain and ingress configuration must be checked at deployment.'),
    ],'acceptance_required':['Live provider sandbox and delivery receipts',*(['Scanner signatures and rejection acceptance'] if c.malware_scanner else []),'Off-machine encrypted backup retention and operational restore drill','Physical Android/iOS, screen reader, native file sharing and QR/camera acceptance']}
