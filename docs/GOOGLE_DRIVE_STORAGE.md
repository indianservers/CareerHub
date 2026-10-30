# Google Drive file storage

An officer can connect an institution Google account under **Institution settings → File storage**. New student PDFs, document versions, intake attachments, profile photos, company logos, official offer letters, recruitment attachments, queued exports and scheduled report files then use that account's Drive storage. Existing local files remain readable. Database records, authentication and business data still use PostgreSQL.

## Server configuration

1. In a Google Cloud project, enable the Google Drive API. Configure the OAuth consent screen and a **Web application** OAuth client. Request only `https://www.googleapis.com/auth/drive.file`. Add authorized users while testing; configure the consent app appropriately for production use. Google testing-mode refresh tokens can expire, so testing mode is not a permanent deployment configuration.
2. Register an exact redirect URI, for example `https://placement.example.edu/api/v1/storage/google-drive/callback` (or `http://localhost:8018/api/v1/storage/google-drive/callback` for development).
3. Set these environment variables on the API and workers:

   ```dotenv
   GOOGLE_DRIVE_CLIENT_ID=your-web-client-id
   GOOGLE_DRIVE_CLIENT_SECRET=your-client-secret
   GOOGLE_DRIVE_REDIRECT_URI=https://placement.example.edu/api/v1/storage/google-drive/callback
   GOOGLE_DRIVE_ENCRYPTION_KEY=your-fernet-key
   GOOGLE_DRIVE_CREDENTIALS_PATH=/private/persistent/drive-vault
   ```

   Generate the encryption key once using `python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"`. Preserve it in your deployment secret store. Do not regenerate it on restart.
4. Restrict the vault directory to the application service account using OS permissions/Windows ACLs. Mount the same persistent private directory into API and export workers; do not serve it through a web server or place it inside the document storage directory. Encrypted credentials and file mappings must survive deployments. The encrypted recovery bundle utility includes the vault alongside the database; retain the Drive encryption key separately. Losing the vault loses the app's Drive file mappings. Remote file contents remain in Google Drive and are not included in recovery bundles.
5. Restart the API/workers. As an officer, choose **Connect Google Drive**, grant permission in the browser, return to settings and choose **Finish connection** within ten minutes. Keep the settings screen open during consent. A dedicated private folder named **Placement Officer documents** is created in the consenting account's My Drive.

This implementation connects a human account with OAuth; sharing a folder with a service account does not establish this connection. Shared Drive folder selection and migration of existing files are not implemented. Prefer a college-controlled account that can remain available when staff change.

## Access and lifecycle

- Each institution has a separate connection. Only users with `admin.write` may initiate, finish or disconnect it; completion also checks the initiating officer and institution.
- OAuth uses a random, expiring, single-use attempt and PKCE. The callback only stages the code; authenticated completion establishes the connection. Tokens never enter API responses or the institution's public configuration. Avoid logging callback query strings in reverse proxies and application access logs.
- Fernet encrypts credentials, pending OAuth data and Drive file mappings on disk. Business tables retain short opaque references, compatible with existing column sizes. Drive file IDs remain server-side.
- Upload and download authorization stays in the existing routes. Files are not made public. Downloads go through the backend, with private cache headers and the existing document restrictions. Checksums reject Drive files modified outside the app; upload a new app version to replace one.
- PDF validation and configured malware scanning still run before upload. Scanning and report generation may use temporary local files; successful uploads remove those temporary contents. Drive file bytes are not permanently cached locally. The database and encrypted vault still require server storage.
- Disconnect removes the stored refresh token and pauses Drive uploads/downloads. It does not delete Drive files or change them to public access. Reconnect with an account that can access the original folder; reconnect checks that access before replacing credentials. Revoke the app separately in the Google account if desired.
- Drive permission revocation, exhausted quota and network failures return a safe error. A previously connected institution does not silently fall back to local uploads. Institutions without a connection continue using existing local storage.
- Existing document versions retain their original references. Export expiry removes the corresponding local or Drive object. Failed intake publication cleans newly created objects while retaining staged attachments for retry.
- Database and Drive operations cannot commit atomically. Interrupted network uploads or process crashes can leave remote orphan files; reconcile the private folder during operations. Retain old files until an explicit migration and verification is performed.
- Abandoned OAuth attempts expire after ten minutes and cannot be completed. Expired encrypted `state-*` files can be removed during vault maintenance; do not remove `connection-*` or `object-*` files.

## Verification

`python -m pytest backend/tests/test_drive_storage.py` covers consent, authorization, single-use completion, encrypted credentials, tenant isolation, private PDF downloads, integrity checks, local compatibility and provider failures using a mocked Google API. Live Google consent and upload/download acceptance require deployment credentials and an officer's grant.

References: [Google OAuth web server flow](https://developers.google.com/identity/protocols/oauth2/web-server), [Drive file scope](https://developers.google.com/workspace/drive/api/guides/api-specific-auth), [Drive uploads](https://developers.google.com/workspace/drive/api/guides/manage-uploads).
