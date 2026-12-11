# Initial readiness report

This report records the first native iOS development slice for `YUJIAN_IOS_NATIVE_MIGRATION_GOAL_V1_0`, at code commit `2b2d7c65515449a7e8b87b9dcf4fe6f451d0c78c`. It is a historical stage snapshot; the end-to-end migration is not complete. For current progress, see [the runtime integration report](NATIVE_RUNTIME_CI_2026-12-11.md).

| Phase | Status | Evidence or remaining work |
|---|---|---|
| P0 repository foundation | PARTIAL | `pan277942135/Yujian_App_iOS` is established on `main`. The repository is public because the user explicitly chose to keep it public. Branch protection and required status checks are not configured. |
| P1 Android/backend source audit | PARTIAL | Audited Android `main` `a0bf3eb481e988f2977f41f484a22c77470d0c0c` and backend `main` `e73891d25f5dafb63fe08e2c1e2bd5a388961dc8`. Selected model binaries, contracts, and visual assets are copied and hashed. Third-party redistribution rights and runtime output parity still need evidence. |
| P2 native SwiftUI structure | PARTIAL | Four tabs, photo selection/camera capture, offline 15-class guide, and local fish-catch form/detail/archive are implemented. Code commit `2b2d7c65515449a7e8b87b9dcf4fe6f451d0c78c` builds for iOS Simulator and passes two UI tests on GitHub macOS CI. Recognition/result/share flows and full guide content remain. |
| P3 model inference and Vision | IN_PROGRESS | Contracts, geometry quality gate, runtime protocols, and Vision evaluation plan exist. Apple's current docs report `GenerateIterativeSegmentationRequest` introduced in iOS 27.0; the verified runner is Xcode 16.4. No ONNX/TFLite runtime adapter, model parity run, executable seed-box POC, reviewed mask dataset, or production mask is implemented. |
| P4 result and catch | PARTIAL | A user-selected fish is explicitly stored as a manual entry; local photo persistence and record readback are implemented and covered by UI flow. Model result, Top-K, authentication, backend upload/sync, and remote readback remain. |
| P5 Metal visual migration | NOT_STARTED | The app uses the frozen Morning Lake background. Orb, waterlight, verified fish geometry, and Metal rendering/parity remain. |
| P6 performance and memory | PARTIAL | A validated, privacy-safe, actor-isolated JSONL timing recorder and concurrent append tests are implemented. The recorder is not wired into app flows; no iPhone measurements, Instruments capture, or ten-cycle memory run exists. |
| P7 automated validation | PARTIAL | On exact code commit `2b2d7c65515449a7e8b87b9dcf4fe6f451d0c78c`, model SHA/contract validation, 8 Swift domain tests, the iOS Simulator build, and 2 iPhone Simulator UI tests passed. Detector/classifier runtime, Vision mask, Metal, performance, and physical-device tests are not implemented. |
| P8 iPhone acceptance | DEVICE_QA_PENDING_USER | No physical iPhone run or user Evidence is attached. Simulator results do not count as device acceptance. |
| P9 TestFlight | BLOCKED | No Apple Developer account, App Store Connect app, Team ID, or signing material is configured. |

## Environment and repository

The selected managed environment is Debian Linux x86_64, currently `running` and connected. Its observed configuration version matches the latest published version. GitHub CLI is authenticated as `pan277942135`. The repository remains public by the user's explicit direction; no visibility change was attempted. No user fish photos, personal credentials, or signing secrets are committed.

The working checkout is `/workspace/Yujian_App_iOS`. The latest code-bearing commit verified while preparing this report is `2b2d7c65515449a7e8b87b9dcf4fe6f451d0c78c`.

The selected environment has no local Xcode, iOS SDK, Simulator, or physical iPhone. Real Apple builds and Simulator UI tests run on GitHub Actions using `macos-15` (Xcode 16.4, Swift 6.1.2, iOS Simulator SDK version recorded in the CI artifact).

## CI evidence at the time of this initial report

- iOS build and Simulator UI tests: [run 48758532245](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48758532245) — passed on exact SHA `2b2d7c65515449a7e8b87b9dcf4fe6f451d0c78c`; 8 Swift domain tests and 2 UI tests, 0 failures.
- Standalone model contract validation: [run 48757272611](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48757272611) — passed on exact SHA `4978dbafa2f2d12fa58f125a88d121a14a88904c`.

The full iOS CI run also executed `sha256sum -c Models/SHA256SUMS` and `scripts/validate_model_contracts.py` on `2b2d7c65515449a7e8b87b9dcf4fe6f451d0c78c`; both passed. The standalone model-contract run above used the previous code SHA `4978dbafa2f2d12fa58f125a88d121a14a88904c`.

## Remaining migration gates

- Select and integrate detector/classifier runtimes only after validating their packaging, model output contracts, and parity against Android/source outputs.
- Wire timing events into photo intake, inference, result, and catch flows, and persist them only in the device's app-support area.
- Implement the real inference result and complete result/catch flow without presenting manual entries as predictions.
- Revisit the iOS 27 Vision seed-box API with a matching SDK and compatible iPhone, then measure mask quality on a reviewed, consented dataset. The current four Android smoke photos are not sufficient for product acceptance.
- Implement and compare the Metal render path against frozen Android references on a physical iPhone.
- Collect real-device performance, memory, visual, and product acceptance evidence.
- Configure Apple signing and App Store Connect before TestFlight distribution.

## Latest follow-up

The runtime integration, privacy-safe timing wiring, and successful macOS CI run on exact code commit `65e02ffe0d560f92abffffd7895cc258fb0ac8cc` (run `48794223909`) are documented in [NATIVE_RUNTIME_CI_2026-12-11.md](NATIVE_RUNTIME_CI_2026-12-11.md). That follow-up supersedes this snapshot's P3, P6, and CI status while keeping the original stage record intact.
