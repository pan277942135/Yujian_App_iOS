# Source lock

These revisions were read from the upstream `main` refs on 2026-12-11. GitHub returned the same SHAs for `git ls-remote` and the shallow local checkouts.

| Source | Repository | `main` commit | Use |
|---|---|---|---|
| Android product | `pan277942135/Yujian_App_Aistudio` | `a0bf3eb481e988f2977f41f484a22c77470d0c0c` | Model binaries and contracts, recognition business rules, visual references, catch entry behavior |
| Backend and model factory | `pan277942135/Yujian` | `e73891d25f5dafb63fe08e2c1e2bd5a388961dc8` | Fish knowledge, account and fish-catch APIs, release contracts |

## Android module audit

The eight Gradle modules named in the migration request were checked at the locked commit.

| Android module | Current responsibility | iOS boundary |
|---|---|---|
| `recognition-domain` | JVM recognition states, normalized fish boxes, image geometry | `Packages/YujianDomain` |
| `recognition-runtime` | Recognition presentation and waterlight state, gates, timing, attempt identity | Domain contracts first, then native Swift actors and observability |
| `application-core` | ONNX/TFLite inference, model contracts, auth, catches, fish knowledge, diagnostics | `YujianRecognition`, `YujianData`, `YujianDiagnostics` after runtime validation |
| `waterlight-renderer` | Compose/OpenGL Orb, waterlight, caustics, particles and path effects | `YujianRenderer` with new MSL shaders, not copied AGSL |
| `recognition-ui` | Home, capture, shared recognition UI and fish-photo presentation | Native SwiftUI feature views |
| `recognition-result-components` | Result form, species selector, issue handling, location picker and reveal components | Native SwiftUI result components |
| `recognition-result-ui` | Recognition-result screen orchestration and delivery | Native result flow with mask-independent first frame |
| `app` | Android activity, Compose navigation, CameraX/Photos, storage and app wiring | `YujianApp` SwiftUI app target |

## Model assets audited

- DET_FISH v0.3 source binary SHA-256 `98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1`, 3,753,998 bytes. ONNX YOLOX Nano, 416 input.
- MODEL_CROP_M1 v0.2 source binary SHA-256 `29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18`, 6,244,908 bytes. TFLite, release `mobile-model-v0.2`, dataset `DS_M1_v1.1`.
- Class-map SHA-256 `dcf7ef7b85e7a88fda6669cf5681e41413755a73d4367c2c90a5d5861bc95d5e`.
- Tensor contract SHA-256 `78f74bd1deddfb4815e2a80db7ae83774abc10be4e68b822902172ed91c9fd1b`.
- Preprocessing SHA-256 `8c29aef708d7dfb5b51642210781fd2723778ea76f284d7e6a40581cefdbc750`.

The source confirms 15 classes, float32 NCHW `[1,3,224,224]` input, float32 `[1,15]` logits, RGB letterbox preprocessing, 0.15 crop expansion, padding `[124,116,104]`, mean `[0.485,0.456,0.406]`, and standard deviation `[0.229,0.224,0.225]`. `Models/ASSET_PROVENANCE.md` records source paths and license state.

## R1.1 source recheck (2026-12-12)

`git ls-remote` rechecked both upstream `main` refs during R1.1 execution. Android remains `a0bf3eb481e988f2977f41f484a22c77470d0c0c`; backend/model factory remains `e73891d25f5dafb63fe08e2c1e2bd5a388961dc8`. This confirms the locked source revisions are unchanged; it does not provide Android device-runtime output or Android/iOS parity evidence.

## Backend audit

Backend docs `PROJECT_GUIDE.md`, `CURRENT_ARCHITECTURE.md`, `MODEL_PUBLISH_RUNBOOK.md`, and the actual API routers were reviewed at the locked backend commit. The iOS client should use `GET /api/v1/fish/species` and `GET /api/v1/fish/species/{species_id}/detail` for published fish knowledge. Account login is `POST /api/v1/auth/login`. Catch photos use authenticated `POST /api/v1/catches/upload-image`, then authenticated `POST /api/v1/catches`. Catch create includes `client_record_id`, and the API provides `GET /api/v1/catches/by-client-record/{client_record_id}` for retry and readback. `GET /api/v1/catches` and `/statistics` support the archive.

The backend also exposes `POST /api/feedback/ingest` as a multipart app-feedback endpoint. It requires `source_event_id`, `feedback_type` and an image, accepts optional model/prediction/correction fields, and enforces a 15 MB image limit. The backend architecture document describes this as an ingest-key endpoint; its deployed authentication must be confirmed before adding a client. Fish-knowledge GET routes are public reads; catch and account routes require the user bearer token. No service or ingest key is embedded in the iOS project.

Catch creation requires the user bearer token. The token belongs in Keychain when remote sync is implemented. No backend endpoint, service credential, or user token is embedded in this initial build. The endpoint was not called during this audit.

## Design source

The Android `design/system/core_visual_v1/reference/reference_manifest.json` freezes six app screens, including the empty home, recognition result, catch detail, archive, and fish guide. The empty-home image itself is a reference and is not used as an app screen. The app uses the separately documented Morning Lake background master as a native image layer and records its SHA in `Models/ASSET_PROVENANCE.md`.

## iOS Home R1 · 2026-12-29

For [iOS R1](ios-r1/CONTRACT.md) only. Preserve the preceding R1.1 model and API provenance. This reference refresh does not upgrade dependencies, open recognition admission or certify any backend deployment.

| Main reference | Commit | Scope |
|---|---|---|
| pan277942135/Yujian_App_Aistudio | `3550a8741aec86a067c2a61f9a8d71fbfdd72f36` | Home HG22, photo planning, gesture routing, empty-home artwork and shutter optics, read only |
| pan277942135/Yujian_App_iOS | `ee948fa794ff6073a117d1614774298ef7e8e8aa` | Pre-contract application, navigation, storage and simulator tests |
| pan277942135/Yujian | `84f875ab77c097409e5c4b33fc1dba382d775600` | Repository revision only. No API changes in R1 |

The R2.2 visual reference digest and the selected asset origins are in the contract and kit manifests. No private capture photos, runtime credentials or Android source code were imported.

## iOS R2.0 architecture review inputs · 2026-12-29

Reference refresh for [the R2.0 contract](ios-r2/CONTRACT.md). Keep the previous R1 and model/API provenance intact. Production source and release admission are unchanged by this documentation update.

| Reference | Verified commit | Scope |
|---|---|---|
| pan277942135/Yujian_App_iOS main before R2.0 documentation | `c1abfc120109dbc270426c6070057184ec882e69` | R1 and R1.6 handoff materials |
| pan277942135/Yujian_App_iOS PR #1 head | `fce5e2f3a2ff3432161653af63214cf71c5ae39b` | Review candidate only. Common ancestor at review time was `ee948fa794ff6073a117d1614774298ef7e8e8aa` |
| pan277942135/Yujian_App_Aistudio main | `f177361236e1d5aef5ee0c42e2dcb2b6483ba168` | Read-only comparison from R1's `3550a8741aec86a067c2a61f9a8d71fbfdd72f36`. Two additional commits affect capture/result flow, tests and records. The frozen home assets remain pinned to R1. |
| pan277942135/Yujian main | `84f875ab77c097409e5c4b33fc1dba382d775600` | R1 reference unchanged, no API migration |

The active local R1.6 revision, working changes and official preview inputs must be measured inside the original session before implementation. The encrypted visual kit is reference material. Recheck all upstream heads and record deltas at execution.

### Local R2 integration

Contract df386534b8ccf37f93de2b103006cd9b8efdce73. Reviewed main df386534b8ccf37f93de2b103006cd9b8efdce73 with unchanged application sources. R1.6f input tree b13b63334fa598c5ee203f5aeea49fd13420e615 on 5f80b73. Adapted PR #1 confirmation controls and admission parsing. PR JPEG bridge, new native dependencies and experimental foreground diagnostics remain isolated pending architecture, license and parity checks. Existing model pins and notices apply.

### R2 simulator parity investigation

Commit 77e52c9 built under Xcode 16.4 but the licensed fixture failed the strict Python reference check. The simulator validation overlay reuses the pinned libjpeg-turbo 3.2.1 bridge, architecture checks, Podfile test host, notices and preprocessing tests reviewed from fce5e2f. Only Debug parity builds use the alternate decoder for unprofiled JPEGs up to 2048 pixels on the longest side. The default project, embedded profiles and larger images keep the ImageIO path. Neither the model assets nor the comparison thresholds changed.

### R2.0 native closeout · 2026-12-29

| Read-only snapshot | Revision | Incremental audit |
| --- | --- | --- |
| pan277942135/Yujian_App_iOS main | `d2681d1f160209acc9a8e7e77ee0c372bc136291` | 15 commits after `df386534b8ccf37f93de2b103006cd9b8efdce73`. See `docs/ios-r2/closeout/CONTRACT.md` and the kit's source index. This records the application baseline before the documentation commit. |
| pan277942135/Yujian_App_Aistudio main | `4a7b017dfa321fa0b3ae64466c917004dfb9a9cf` | From `f177361236e1d5aef5ee0c42e2dcb2b6483ba168` through `aa6846639b579649f6df993ec08ff2c23a6b8a53` the comparison covered five commits and 132 changed paths, including capture, result, detail, fish-body presentation and tests. Two further commits changed eight control and test paths. Use for behavior review only. No iOS model, class mapping, runtime approval or visual re-freeze follows from this change. |
| pan277942135/Yujian main | `84f875ab77c097409e5c4b33fc1dba382d775600` | Unchanged. Preserve offline save, local identity and remote receipt handling. |

PR #1 `fce5e2f3a2ff3432161653af63214cf71c5ae39b` remains a historical reference. Keep the existing fixture and its own historical upstream provenance. Check current heads and record material drift in the original session. No production recognition, segmentation quality or device performance approval is granted by this documentation update.

### R2.0 ordinary decoder correction

Run 52499698583 at 308894a produced two different RGB8 hashes for the same licensed JPEG. The pinned path passed all seven checks while ImageIO failed five. Both hosts now link the existing pinned libjpeg-turbo 3.2.1 XCFramework and ship its notices. Run scripts/prepare_libjpeg_turbo_ios.sh before XcodeGen for device arm64 and simulator arm64/x86_64. Unprofiled JPEGs up to 2048 on each axis use the shared RGB8 bridge. Embedded ICC, larger images and non-JPEG formats retain ImageIO. Encoded input is capped at 64 MB. The release admission gate remains closed. To roll back, revert this decoder integration together with its project settings and tests. Keep the strict comparator and model pins unchanged.
