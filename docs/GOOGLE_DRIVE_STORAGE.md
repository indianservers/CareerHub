# Google Drive storage

The shared college storage implementation supersedes the original Google-only vault uploader. See [Cloud file storage](CLOUD_FILE_STORAGE.md) for current setup, officer-only access, module folders, migration and verification.

Keep the original `GOOGLE_DRIVE_ENCRYPTION_KEY` and encrypted vault while existing `gd:` attachment references remain. Existing URLs and files stay readable. New business files use the database file register and do not fall back to permanent server storage.

## Placement resumes and offer letters

All **new student resumes and official offer letters** use the institution placement officer's connected **Google Drive** account. A Box, Dropbox or OneDrive default cannot reroute these documents. If Google is disconnected, unavailable or ambiguous, the upload fails with an actionable connection error; it never falls back to another provider or permanent local storage. Existing attachments keep their original references and locations.

The institution administrator is the existing `officer` role with `admin.write`. Platform administrators do not acquire access to another institution's files. Assistants need the existing explicit document grants; there is no company-user portal/role in this application.

Settings → Files & Storage provides Google connection status, account label, connect/reconnect, Finish connection, disconnect and folder selection. Choose a Google destination for **Documents** and **Offers** (or a Google default). If multiple Google accounts are connected, explicitly select the account for each module. Students never connect an account; their uploads use the placement office's institution connection.

Within the selected destination, profile documents use:

```text
Students / <batch UUID or Unassigned Batch> / <student UUID> / Resumes
Students / <batch UUID or Unassigned Batch> / <student UUID> / Certificates
Students / <batch UUID or Unassigned Batch> / <student UUID> / Other Documents
Companies / <company UUID> / <placement drive UUID> / Offer Letters / <student UUID>
```

Names are labels only; stable IDs determine ownership. Each remote filename includes an operation UUID so multiple offers and versions with identical filenames cannot overwrite each other. The file register stores category, student/company/drive/offer IDs, Drive file/folder IDs, original filename, MIME type, size, checksum, uploader and timestamps. Business document/letter version tables retain version numbers and original file references. New student versions also retain their filename and MIME type.

An intake draft has no committed student ID yet. Its resume is staged in the selected Google destination, then published into the final student's hierarchy as part of the existing intake workflow. Other modules retain their configured cloud routing.

## Google Cloud setup

1. Create/select a Google Cloud project and enable **Google Drive API**.
2. Configure Google Auth Platform branding, audience, support/contact details and consent. Use Internal only for an eligible Workspace organization; otherwise use External and add the officer as a test user while testing.
3. Declare only `https://www.googleapis.com/auth/drive.file` under data access. Do not request full-Drive access. This is Google's recommended per-file scope. Complete any branding/domain/publishing requirements applicable to the chosen audience.
4. Create an OAuth client of type **Web application**. Register the exact backend redirect URI, including protocol, host, port and path:
   `http://localhost:8018/api/v1/storage/providers/google_drive/callback` for development, or `https://YOUR_HOST/api/v1/storage/providers/google_drive/callback` for production. Production requires HTTPS. This is a backend callback, not a Flutter route.
5. Set server environment values from [the configuration example](../config/storage-oauth.env.example): `GOOGLE_DRIVE_CLIENT_ID`, `GOOGLE_DRIVE_CLIENT_SECRET`, `GOOGLE_DRIVE_REDIRECT_URI`, and a persistent `STORAGE_ENCRYPTION_KEY`. Generate the latter locally using `cryptography.fernet.Fernet.generate_key()`; back it up securely. Never place these values in Flutter `--dart-define`, source code, logs or screenshots.
6. Optionally set `STORAGE_MAX_FILE_BYTES` (default 30,000,000; supported range 1,000,000–100,000,000). Keep reverse-proxy request limits and `MAX_REQUEST_BYTES` large enough for multipart overhead. The profile limit is capped by `MAX_REQUEST_BYTES` minus 64 KiB of multipart allowance, and upload controls obtain that effective limit from the server. The example sets `MAX_REQUEST_BYTES=32000000`; also raise Nginx's existing 12m body limit if needed. Some legacy intake forms retain their smaller UI limits.
7. Apply migrations with `.venv/Scripts/python.exe -m alembic -c backend/alembic.ini upgrade head`, restart API/workers, sign in as the institution officer, connect Google, approve consent, return and select Finish connection. Choose the destination folders.
8. Test a resume and a draft offer letter using synthetic records, then test a student download. Disconnect/reconnect the same Google account to verify recovery. Disconnect clears stored tokens and disables access without deleting files.

`drive.file` permits files created by or explicitly opened with this application; it is not a browser for the officer's entire Drive. The app creates a separate private institution root and supports selecting/creating folders **inside that root**. Reconnect preserves that root. Arbitrary pre-existing Drive folders require a separate Google Picker consent flow and are not exposed by this folder browser. Do not manually share the institution root publicly.

Google External apps in Testing generally receive refresh tokens expiring after seven days when Drive scopes are requested. Publish/configure the consent audience appropriately before relying on long-running production storage. Revocation, administrator policy and account changes can also invalidate authorization. Reconnect from Settings when prompted.

Official documentation checked on 2026-11-05: [Drive scopes](https://developers.google.com/workspace/drive/api/guides/api-specific-auth), [web server OAuth/offline access](https://developers.google.com/identity/protocols/oauth2/web-server), [refresh token expiration](https://developers.google.com/identity/protocols/oauth2#expiration), and [multipart/resumable uploads and retry behavior](https://developers.google.com/workspace/drive/api/guides/manage-uploads).

## Document behavior and operational recovery

Profile → Documents supports PDF/DOCX resumes and PDF/PNG/JPEG certificate evidence. Offer letters remain PDF-only and attach to the selected offer's server-validated student, company and drive. A replacement creates a new immutable file/version; previous bytes remain accessible through authorized version downloads. The most recently uploaded active resume is labelled Current resume; verifying a different resume does not change that selection.

Preview is an authenticated in-app text preview for PDF/DOCX and an image preview for certificates. Scanned PDFs without text must be downloaded to view the original. No third-party document viewer or public Drive link is used. Upload progress distinguishes transfer from cloud saving. Server validation checks sizes, signatures, PDF actions, bounded DOCX archives and unsafe external references. Optional configured malware scanning retains the application's existing policy.

Duplicate initial student submissions return the existing document. Persistent operation keys and PostgreSQL transaction advisory locks serialize retries across API processes. Failed or interrupted uploads retain reconciliation metadata; retry the same bytes/name/record/version against the same connection. Google reconciliation checks the operation-specific name and checksum before creating a file. Provider failures never create a successful business attachment. Statuses and remote identifiers are kept in the file register so uncertain operations remain traceable. Transfers over 5 MB use Google's resumable endpoint; interrupted transfers restart/reconcile the bounded file rather than preserving browser byte offsets. Keep request timeouts appropriate for the configured maximum size and network.

Deleting from the profile requires confirmation and archives the active document while retaining authorized historical access and audit records. An officer can separately move a cloud object to trash from the file register after confirmation, and restore it there while the provider retains it. Replacing documents never trashes previous versions. Download/preview, upload/replacement and deletion use the existing audit/history tables. Database IDs and Drive URLs are not download permissions; access remains through authorized business-record endpoints.

Migration `0037_placement_documents` is additive. It does not copy, migrate, delete or reclassify existing documents. Do not run the optional legacy-copy command unless a separate migration is intended.

## Verification

Run the focused database checks in disposable local databases:

```powershell
.venv/Scripts/python.exe scripts/check_migrations.py
.venv/Scripts/python.exe scripts/check_placement_documents_migration.py
.venv/Scripts/python.exe scripts/validate_security.py backend/tests/test_database_roles.py backend/tests/test_placement_documents.py backend/tests/test_drive_storage.py backend/tests/test_cloud_storage.py backend/tests/test_phase2.py backend/tests/test_student360.py backend/tests/test_intake_attachments.py
cd frontend
C:/tools/flutter/bin/flutter.bat analyze
C:/tools/flutter/bin/flutter.bat test --no-pub test/google_drive_storage_test.dart test/profile_sections_test.dart test/lifecycle_test.dart
```

Provider HTTP/OAuth contracts and file content round trips are tested with deterministic adapters. Live Google consent, real-account refresh/revocation, quota handling, and real-network transfers require administrator credentials/account sign-in and have **not** been verified against a live Google account in this implementation session.
