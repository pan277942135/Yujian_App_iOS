# Account and catch sync

## User flow

The catch detail screen opens a per-record sync sheet. The user can register or sign in, choose the published server fish species that corresponds to the local manual entry, review the fields, and tap **Sync**. Merely opening the sheet does not upload a photo or catch metadata.

The access token is stored in iOS Keychain with `WhenUnlockedThisDeviceOnly` accessibility. The username is stored in app preferences; the password is cleared after successful authentication and is not persisted. Logging out removes the token and keeps local catches and photos.

## Server contract

The client uses the locked backend routes:

1. `POST /api/v1/auth/register` and `POST /api/v1/auth/login` for account creation and bearer authentication.
2. `GET /api/v1/fish/species` to let the user map a local fish name to a stable server `species_id`. The client does not infer a server ID from a model class index or a local `species_key`.
3. `GET /api/v1/catches/by-client-record/{client_record_id}` before a retry to find an existing save.
4. `POST /api/v1/catches/upload-image` to upload a JPEG, followed by `POST /api/v1/catches` using the local `client_record_id` as the idempotency key.
5. `GET /api/v1/catches/{catch_id}` to verify the saved record before linking its server ID to the local SwiftData row.

Only the selected local catch is uploaded. The sync request includes its photo, manual fish name mapped to the selected server fish ID, confidence `0`, model version `MANUAL_ENTRY`, capture time, and optional length, weight, location, and story. No detector or classifier prediction is added to a manual record. A server mismatch leaves the local record intact and does not mark it synced.

The catch photo remains in local Application Support after sync. Removing a local catch removes only its local record and photo; it does not issue a remote delete.

## Verification status

Endpoint payloads and response fields were reviewed against backend `main` locked at `e73891d25f5dafb63fe08e2c1e2bd5a388961dc8`. Live API requests could not be verified from this Cloud environment: its outbound HTTPS proxy presented a certificate for `openai.com` for the backend IP, which did not match the requested host. TLS verification remains enabled. The server login, upload, idempotency, and readback flow therefore still needs an iPhone run against the configured API endpoint with a user account.
