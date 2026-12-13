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

## R1.2 V2 source recheck (2026-12-12)

`git ls-remote` independently rechecked the three public `main` refs before the R1.2 V2 changes: iOS `ee948fa794ff6073a117d1614774298ef7e8e8aa`, Android `a0bf3eb481e988f2977f41f484a22c77470d0c0c`, and backend/model factory `84f875ab77c097409e5c4b33fc1dba382d775600`. The Android diagnostic work is isolated from Android `main` and starts from its exact SHA `a0bf3eb481e988f2977f41f484a22c77470d0c0c`.

The Android release detector and classifier asset bytes were rehashed at the diagnostic baseline and match the frozen iOS assets: detector `98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1`; classifier `29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18`. Asset identity establishes the same model weights; it does not establish Android runtime output parity.

The Android `main` ref advanced during this same execution to `62db4ad90051359ef4957b762fd510e47a2ff38b` (2026-12-12 13:44 UTC). GitHub identifies `a0bf3eb481e988f2977f41f484a22c77470d0c0c` as its parent. The commit adds only `design/high-fidelity/kf00-home-v2.1/**` and `design/visual-system/**`; it changes no application, recognition runtime, model, Gradle, or workflow files. The isolated Android diagnostic branch now includes this latest `main` commit, and its source/evidence contract records `62db4ad...` as the product Main SHA. Android `main` remains unchanged by this task.

The Android `main` ref was rechecked again at `e8b05e5bf2bd95bdae74bba3d816eb68aefeaf0c` (2026-12-12). It advanced from `62db4ad...` through design and documentation commits only. The isolated R1.2 diagnostic branch merged this latest `main` and records the new Main SHA; Android `main` remains untouched by this task. The iOS `main` ref remains `ee948fa794ff6073a117d1614774298ef7e8e8aa` at this recheck.

The Android `main` ref was rechecked at `ff46dd97464e03e78b6930fdc8c2dcbd2c32fb2d` during R1.2 validation. Changes since `e8b05e5...` are limited to `harness/PHASE_TASK_STATE_MACHINE.yaml` and `harness/UNIFIED_CONTRACT_REGISTRY.yaml`; no application, recognition runtime, model, Gradle or workflow files changed. The R1.2 runtime evidence records `ff46dd9...` as the current Android Main and `e8b05e5...` as the unchanged recognition-runtime source base. The iOS `main` ref remains `ee948fa794ff6073a117d1614774298ef7e8e8aa` at this recheck.

The Android `main` recheck at `9b803e59dfc107c1da6f676346386dbe48b01dc1` was current when the first R1.2 API36 dispatch attempt was prepared. Main subsequently advanced through design and work-state commits to `273c4baa5b64784e75f1325b79136febec7c0aaf`; the full delta from `9b803e5...` includes KF00 design assets/docs, README, project/work execution state, build logs, and KF01 control-plane state, but no app, recognition runtime, model, Gradle, or workflow files. The isolated Runtime diagnostic candidate is `97c648d881b13cfd3c3c0f1e7d995ef65dc5b06a`, with production recognition source still `e8b05e5...`; its API36 hosted Actions run is `49000656648`. Earlier `16c7907...` and `035c228...` runs audited true inputs but skipped the Runtime job because the job omitted `always()` after its API36 preflight dependency was skipped; neither is Runtime evidence. Android Main remains untouched by this work. iOS `main` remains `ee948fa794ff6073a117d1614774298ef7e8e8aa`.

## Backend audit

Backend docs `PROJECT_GUIDE.md`, `CURRENT_ARCHITECTURE.md`, `MODEL_PUBLISH_RUNBOOK.md`, and the actual API routers were reviewed at the locked backend commit. The iOS client should use `GET /api/v1/fish/species` and `GET /api/v1/fish/species/{species_id}/detail` for published fish knowledge. Account login is `POST /api/v1/auth/login`. Catch photos use authenticated `POST /api/v1/catches/upload-image`, then authenticated `POST /api/v1/catches`. Catch create includes `client_record_id`, and the API provides `GET /api/v1/catches/by-client-record/{client_record_id}` for retry and readback. `GET /api/v1/catches` and `/statistics` support the archive.

The backend also exposes `POST /api/feedback/ingest` as a multipart app-feedback endpoint. It requires `source_event_id`, `feedback_type` and an image, accepts optional model/prediction/correction fields, and enforces a 15 MB image limit. The backend architecture document describes this as an ingest-key endpoint; its deployed authentication must be confirmed before adding a client. Fish-knowledge GET routes are public reads; catch and account routes require the user bearer token. No service or ingest key is embedded in the iOS project.

Catch creation requires the user bearer token. The token belongs in Keychain when remote sync is implemented. No backend endpoint, service credential, or user token is embedded in this initial build. The endpoint was not called during this audit.

## Design source

The Android `design/system/core_visual_v1/reference/reference_manifest.json` freezes six app screens, including the empty home, recognition result, catch detail, archive, and fish guide. The empty-home image itself is a reference and is not used as an app screen. The app uses the separately documented Morning Lake background master as a native image layer and records its SHA in `Models/ASSET_PROVENANCE.md`.

### R1.2 V2 final source recheck (2026-12-12)

The iOS candidate branch used for the device archive and recognition flow is `codex/yujian-r1-2-v2` at `09c0f7104d550739defcaa451158d3fb5312ab30`; the optimized Simulator warm-cache workflow uses the later same-branch commit `94f8a15673f3eb773fb6fc1080357c2bb01e560b`. The latest checked iOS `main` remains `ee948fa794ff6073a117d1614774298ef7e8e8aa` before the authorized review/merge. The Android diagnostic branch is `codex/r1-2-runtime-parity` at `468eaa74e669098408238fe4e5457cfcc454dae7`; its Runtime evidence is Actions run `49002849611`. Android `main` is `273c4baa5b64784e75f1325b79136febec7c0aaf`. The diagnostic test/code changes remain isolated from Android `main`.

The Android Runtime artifact records `9b803e59dfc107c1da6f676346386dbe48b01dc1` as the product Main snapshot used by its frozen runtime contract and `e8b05e5bf2bd95bdae74bba3d816eb68aefeaf0c` as the recognition-runtime source. Android Main later advanced to `273c4ba...` only through design, documentation, project state, and control-plane files; no app, recognition Runtime, model, Gradle, or Android CI source changed. Runtime, fixture, model, and full parity outcomes are recorded in `docs/reports/R1_2_V2/A_RECOGNITION/ANDROID_IOS_RUNTIME_PARITY.md`.

The subsequent D timing optimization candidate is `d07b23b158b0851d35b05454ece38c97bbe6f0f0`, which caches exact-source Swift Domain test products under a toolchain-bound key and executes the unchanged tests with a fail-closed build fallback. Its prime and three warm runs are tracked separately from the `94f8a15...` baseline in the R1.2 V2 D reports. The d07 warm script timings are 682, 582, and 539 seconds (median 582, maximum 682); all tests, exact-cache checks, Pod lock validation and Evidence checks passed, satisfying D4's ≤600-second median and ≤900-second maximum budgets. The `94f8a15...` baseline median was 606 seconds and remains recorded as a failed optimization target.
