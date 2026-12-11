# Catch and result data contract

The backend is the existing `pan277942135/Yujian` service. This app does not create a replacement backend or guess endpoint paths.

## Read-only fish knowledge

- `GET /api/v1/fish/species` returns published `ACTIVE` species with stable IDs and cover fields.
- `GET /api/v1/fish/species/{species_id}/detail` returns species, gallery, profile, fishing, videos, similarity, and dynamic sections.
- Public fish knowledge IDs remain independent from classifier class indexes.

The current app uses the locked model class map offline for manual records. It does not claim that this 15-class map is the complete published fish guide.

## Authenticated account and catch flow

1. `POST /api/v1/auth/login` accepts username and password and returns a bearer token. Save that token in Keychain when account UI is added.
2. `POST /api/v1/catches/upload-image` uploads the user's photo under the authenticated account and returns `image_upload_id`.
3. `POST /api/v1/catches` creates the catch using `image_upload_id`, `species_id`, `species_name`, confidence, model version, optional detector/classifier result, captured time, length, weight, location, story and `client_record_id`.
4. `GET /api/v1/catches/by-client-record/{client_record_id}` reconciles retries. `GET /api/v1/catches/{catch_id}` and `GET /api/v1/catches` read saved catches.

Network sync must follow local persistence so a failed request cannot lose the catch. The current build completes only the local save and local readback. Remote login, photo upload, sync retry and server readback are pending the API client and account flow.

Feedback ingest uses a separate server key and is not part of catch save. Never embed that key in the app bundle or GitHub source.
