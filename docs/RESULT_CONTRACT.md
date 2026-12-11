# Catch and result data contract

The backend is the existing `pan277942135/Yujian` service. This app does not create a replacement backend or guess endpoint paths.

## Read-only fish knowledge

- `GET /api/v1/fish/species` returns published `ACTIVE` species with stable IDs and cover fields.
- `GET /api/v1/fish/species/{species_id}/detail` returns species, gallery, profile, fishing, videos, similarity, and dynamic sections.
- Public fish knowledge IDs remain independent from classifier class indexes.

The fish guide reads the published list and detail APIs, with the locked 15-class model catalog as its network-failure fallback. It does not treat model class indexes or local `species_key` values as server fish IDs.

## Authenticated account and catch flow

1. `POST /api/v1/auth/login` accepts username and password and returns a bearer token. The account flow stores it in Keychain and never exposes it in diagnostics.
2. `POST /api/v1/catches/upload-image` uploads the user's photo under the authenticated account and returns `image_upload_id`.
3. `POST /api/v1/catches` creates the catch using `image_upload_id`, `species_id`, `species_name`, confidence, model version, optional detector/classifier result, captured time, length, weight, location, story and `client_record_id`.
4. `GET /api/v1/catches/by-client-record/{client_record_id}` reconciles retries. `GET /api/v1/catches/{catch_id}` and `GET /api/v1/catches` read saved catches.

Network sync follows local persistence so a failed request cannot lose the catch. Catch detail offers per-record registration/login, Keychain token storage, explicit server fish mapping, image upload, idempotent save retry, server readback and local linking. Live server execution and physical-device verification remain pending; see [BACKEND_SYNC](BACKEND_SYNC.md).

Feedback ingest uses a separate server key and is not part of catch save. Never embed that key in the app bundle or GitHub source.
