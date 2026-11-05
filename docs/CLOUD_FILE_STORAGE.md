# College cloud file storage

For mandatory Google routing of new resumes/offer letters, record-ID folders,
DOCX support, current resumes, and migration 0037, see
[Google Drive placement documents](GOOGLE_DRIVE_STORAGE.md).

## Status and ownership

Migration `0036_cloud_storage` adds a shared private storage service under `backend/app/storage`. Google Drive is the default destination. OneDrive, Box and Dropbox are selectable alternatives.

Only a college placement officer with `admin.write`, and without the student role, can manage connections, routing, folders and the file register. Students use the college's connection through existing authorized upload forms. They never connect a personal storage account. A single OAuth application per provider can serve all colleges; each college has its own encrypted authorization and private destination folder. Development and production applications/configuration must be separate.

No production deployment or production routing change was performed. Actual provider OAuth consent and cloud-network acceptance remain pending account configuration. Automated provider tests use explicit test transports; the running local application does not use those test adapters.

## Integrated flows

- Student PDFs, resumes, certificates and immutable document versions; legacy upload URLs remain available.
- Resumable student-intake documents and publication/rollback cleanup.
- Company logos, company exports and CRM exports.
- Recruitment-drive attachments and versioned offer letters.
- Eligibility/grid export workers, scheduled reports and their email attachment reads.
- Custom and lifecycle reports, CSV/XLSX/PDF outputs, student directory exports, Student 360/profile exports and failed-row workbooks.
- Pool-drive application and form-response exports.
- Resume-analysis and outreach attachment reads use the same storage reader.

This repository has no separate HRMS, PMS, invoice, quote or editor-attachment module. Imports and hiring-requirement text extraction remain transient parsing operations; they do not retain uploaded source attachments. Blank import templates and QR images are transient assets. Identity/profile photos, including staged intake photos, remain local. Existing root-level intake photos and photos/ references both stay readable.

All new business attachments require a configured cloud destination. Failure never silently selects permanent local storage. PDF validation/scanning and workbook generation can use temporary staging; normal success and failure paths remove that staging. The application limit defaults to 30 MB; profile documents use the configured limit. Some legacy intake forms keep their smaller limits, and photos/logos remain limited to 2 MB.

## Private local configuration

Edit `.runtime/storage-oauth.env` locally. It is ignored by Git and is loaded by API/workers after `.env`; explicit process environment variables take precedence. A local encryption key has been generated without displaying it. The tracked template is `config/storage-oauth.env.example`.

Do not paste client secrets, account tokens or the encryption key into chat. Preserve the encryption key through restarts and backups. Configuration changes do not erase working connections or move their files. A changed OAuth client requires an explicit reconnect. Keep the legacy `GOOGLE_DRIVE_ENCRYPTION_KEY` and encrypted vault while any `gd:` references remain.

### Google Drive

Enable Drive API and create a Web OAuth application. Request only `https://www.googleapis.com/auth/drive.file`. Register the exact development callback:

`http://localhost:8018/api/v1/storage/providers/google_drive/callback`

Fill `GOOGLE_DRIVE_CLIENT_ID`, `GOOGLE_DRIVE_CLIENT_SECRET` and `GOOGLE_DRIVE_REDIRECT_URI`. The app creates a private college folder. Folder browsing is limited to app-authorized content, rather than requiring full-drive access. Existing legacy callback URLs are also accepted for the new flow.

See [Google's scope guidance](https://developers.google.com/workspace/drive/api/guides/api-specific-auth). Provider consent/testing-mode token policies must be configured for the intended deployment.

### OneDrive

Register a confidential Web application in Microsoft Entra. Configure the supported account types to match `ONEDRIVE_TENANT`: `common` supports work/school and personal accounts when the application registration permits both; `organizations` restricts work/school; a tenant ID restricts one organization. Request delegated `Files.ReadWrite.AppFolder` and `offline_access`.

Register `http://localhost:8018/api/v1/storage/providers/onedrive/callback` and fill the `ONEDRIVE_*` configuration. A college folder is created inside the application's OneDrive app folder. No application-wide or user-directory permissions are requested.

See [Microsoft app-folder permissions](https://learn.microsoft.com/en-us/graph/onedrive-sharepoint-appfolder). The [restore API is limited to OneDrive Personal](https://learn.microsoft.com/en-us/graph/api/driveitem-restore?view=graph-rest-1.0), and the minimal app-folder permission may not permit an account's restore operation. If the provider rejects restore, restore through its recycle bin and select Restore in this app again; the app verifies the active cloud file and checksum before re-enabling it.

### Box

Create a standard OAuth application, enable file read/write access, and request only `root_readwrite`; no user administration, enterprise content or sharing-management scope is requested. Register `http://localhost:8018/api/v1/storage/providers/box/callback` and fill `BOX_*`. The app creates a private college folder and enforces that folder boundary. Box's file scope is account-wide; see [Box scope definitions](https://developer.box.com/guides/api-calls/permissions-and-errors/scopes).

### Dropbox

Create a scoped Dropbox application with **App Folder** access. Enable `files.content.read`, `files.content.write`, `files.metadata.read` and `files.metadata.write`. Offline authorization requests refresh tokens. Register `http://localhost:8018/api/v1/storage/providers/dropbox/callback` and fill `DROPBOX_*`. A separate college folder is created under the app folder. See [Dropbox OAuth](https://docs.dropboxapi.com/dropbox-api/docs/oauth).

After configuration, restart API/workers. Sign in as that college's placement officer, open Settings → Files & Storage, connect the account, complete provider consent, then select Finish connection. Keep the settings page open while authorizing. Select a default destination and any module overrides. Reconnecting the same account preserves its existing folder; adding another account does not silently reroute existing connections.

Disconnect disables application access and clears that connection's stored tokens. It does not delete files or other colleges' connections. Provider-side application consent can also be removed in the account's connected-app settings.

## File register and authorization

New records use stable `cf:<UUID>` application references. PostgreSQL stores provider/connection IDs, remote file/folder IDs, filename, MIME type, size, SHA-256 checksum, module, business association, uploader, timestamps, attempts, upload/error state and deletion state. Contents are not stored in new file-register rows. New directory export jobs contain a cloud reference rather than a base64 file body; old base64 jobs remain readable until their existing expiry.

Provider IDs identify objects. Operation-specific cloud names permit interrupted-upload reconciliation without overwriting business filenames. Failed associated uploads can retry the same file ID. Uploads are bounded; Google transfers above 5 MB use its resumable endpoint. Retries restart/reconcile the bounded object rather than persisting resumable byte chunks on the application server.

The service verifies cloud content after upload and on download. Business associations finalize after successful business commits; a failed finalization does not delete an already committed business attachment. Existing record-level download/preview checks remain in their original endpoints. There is no generic student file-ID download bypass. File-register actions additionally check the module permission.

Connections, credentials and the file register are auth-service-only database tables. PostgreSQL tenant relationship triggers reject foreign-college connections/uploaders. OAuth state is hashed, expiring, single use and bound to its initiating officer/college. Codes and refresh/access tokens are encrypted with Fernet. Box refresh rotation is serialized using a connection-row lock. Scoped encrypted folder-page tokens cannot be replayed against another college, connection or parent folder.

Files stay private: the adapters do not create sharing links. Downloads stream through application endpoints with no-store, nosniff and sandbox headers. Provider capability URLs stay on the backend and storage transport diagnostics are suppressed to prevent logging them. Run the API without access logs and configure the deployment proxy to omit OAuth query strings from callback logs.

Deletion moves new cloud files to provider trash/recycle facilities and retains the register and business reference. Restore verifies content before marking a file active. Provider retention, account policy and restore support still apply. Existing local files are retained; archival of a business record preserves its historical file references.

## Explicit legacy migration

The additive schema migration does not move or delete existing files. Existing local and encrypted `gd:` references remain readable. Existing encrypted Google connection metadata is imported lazily without moving contents.

Run from the repository root, using the configured migration database account:

```powershell
.venv/Scripts/python.exe -m backend.app.storage.migrate --institution COLLEGE_UUID
.venv/Scripts/python.exe -m backend.app.storage.migrate --institution COLLEGE_UUID --officer OFFICER_UUID --apply --limit 100
```

The first command is a dry run. The second requires an active officer in that college and an already configured destination. It copies registered legacy attachment fields, verifies bytes, records a checkpoint/legacy-key alias and keeps the original files, business keys and owner assignments. Repeat the command to resume; migrated aliases are skipped. Photos are excluded. Old inline directory-export payloads are retained for their existing expiry, rather than deleted by this process. Cloud contents are not included in the existing database/local-storage recovery bundle; provider backup/version retention is separate. Back up server encryption keys securely alongside the operational recovery procedure.

## Verification performed locally

- Fresh PostgreSQL migrations and real runtime/auth/student database-role isolation.
- Google Drive/OneDrive/Box/Dropbox adapter request contracts and mocked OAuth completion, reconnect and separate college roots.
- Cloud byte/checksum round trips, module overrides, forbidden folders, encrypted pagination boundaries, trash/restore, tampered contents, quota failure, revoked/expired credentials and retries.
- Actual application workflows for resumes, intake publication/rollback, company logos, drive documents, offer letters, generated reports, background exports and scheduled reports.
- Explicit legacy migration dry run, copy, unchanged source/reference and resumed skip.
- Local browser officer storage cards, student settings without connection controls, and a named disposable resume failure/retry while OAuth is unconfigured.
- Flutter storage widgets, static analysis and web compilation.

Evidence is under `outputs/cloud-storage-qa/`. Live provider consent, real-account quotas/token expiry and live-network interoperability still require configured OAuth applications and account sign-in. No live cloud-upload success is claimed from mocked tests.
