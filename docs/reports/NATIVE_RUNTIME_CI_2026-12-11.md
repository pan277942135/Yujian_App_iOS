# Native runtime integration and CI report

## Current code and validation

The latest code commit is `65e02ffe0d560f92abffffd7895cc258fb0ac8cc` on `main`. Its macOS CI run [48794223909](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48794223909) is in progress. The macOS runner has completed checkout, toolchain recording, XcodeGen/CocoaPods setup, and Xcode project generation; it is currently building Microsoft ONNX Runtime from its pinned source. Do not treat this commit as Apple-build validated until that run completes.

The preceding exact code commit `c6757a2d9177a27e9f31a4c05b61b27bacb99686` passed macOS CI run [48778432197](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48778432197):

- Microsoft ONNX Runtime v1.29.0 built from pinned commit `2e2543fbe9fae542f921d47a72d21d5a4ef0b710` for iPhone device arm64 and Simulator arm64/x86_64.
- CocoaPods installed ONNX Runtime Objective-C 1.29.0 and TensorFlowLiteSwift 2.17.0.
- Model SHA-256 and runtime contract validation passed.
- Swift domain tests: 14 passed, 0 failed.
- iOS Simulator app build: succeeded.
- iPhone Simulator UI tests: 2 passed, 0 failed.

The successful run artifact contains the `.xcresult` bundle and build/test logs. Its generated `Podfile.lock` records absolute runner temporary paths for locally built ONNX pods, so it is evidence only and is not a portable repository lockfile.

On the current Cloud Linux host, `sha256sum -c Models/SHA256SUMS`, `python3 scripts/validate_model_contracts.py`, and `git diff --check` passed. The host has no Swift compiler, Xcode, iOS SDK, Simulator, camera, or iPhone.

## Runtime and timing status

The iOS app has ONNX detector and TFLite classifier adapters with model hash checks, input/output schema checks, the domain quality gate, and a DEBUG-only experimental preview. The preview is not a production recognition flow; predictions are not persisted. Android uses TFLite 2.16.1 while iOS uses 2.17.0, so cross-runtime parity is not established.

Commit `65e02ff` wires privacy-safe JSONL timing into photo intake, image decode, detector preprocessing/inference, BBOX selection, classifier preprocessing/inference, result first frame, and photo-backed manual catch save/readback. Unimplemented Vision, mask, FishPath, and production-result stages are recorded as skipped. CI compilation and actual iPhone measurements are still pending. No performance budget, peak-memory result, Instruments capture, or ten-cycle device run is claimed.

## Migration status snapshot

| Area | Status | Evidence or blocker |
|---|---|---|
| Repository foundation | `PARTIAL` | Public `main` is preserved at the user's direction; branch protection and asset redistribution rights are not established. |
| Android asset/contracts | `PARTIAL` | Model hashes and contracts pass; iOS/Android runtime parity and redistribution rights remain unverified. |
| SwiftUI product flows | `PARTIAL` | Four tabs, fish guide, local manual catch form/archive/detail, account sign-in, and explicit catch sync exist; production recognition/result and share-center flows are incomplete. |
| Native recognition | `PARTIAL` | ONNX/TFLite adapters and a DEBUG-only preview exist; predictions are not enabled in Release and parity is unmeasured. |
| Vision mask | `BLOCKED` | Seed-box work needs an iOS 27 SDK, compatible iPhone, and reviewed mask data. |
| Metal rendering | `NOT_STARTED` | Work remains gated on recognition and mask evidence. |
| Performance and memory | `PARTIAL` | Timing events are wired; device measurements, Instruments capture, and ten-cycle memory evidence are pending. |
| Automated validation | `IN_PROGRESS` | Earlier exact code SHA passed macOS CI; run 48794223909 is validating `65e02ff`. |
| iPhone acceptance | `DEVICE_QA_PENDING_USER` | See [the device QA runbook](../DEVICE_QA_RUNBOOK.md); no user device evidence has been supplied. |
| TestFlight | `BLOCKED` | Apple Developer, App Store Connect, Team ID, and signing setup are absent. |

## Remaining migration gates

- Compare detector and classifier input tensors and outputs with Android on a reviewed, consented image set; resolve preprocessing and runtime-version differences before enabling Release predictions.
- Complete the production recognition result and catch flow. Current catch entries are explicitly manual.
- Implement the Vision mask path. The currently documented seed-box API requires an iOS 27 SDK; the app targets iOS 17 and the verified runner is Xcode 16.4. No compatible iPhone run or reviewed 45-image mask dataset was supplied for this task.
- Implement and compare the Metal render path only after the recognition and mask gate is established.
- Collect iPhone performance, memory, visual, and product acceptance evidence. The DEBUG model preview is not a substitute.
- Configure Apple signing and App Store Connect before claiming TestFlight delivery.

## Environment

The selected Cloud environment is Debian Linux x86_64, running and connected, with unrestricted network access. The repository is checked out at `/workspace/Yujian_App_iOS`; the user-directed public visibility remains unchanged. Updated startup instructions are saved in an environment configuration draft, which still needs review and publication in environment settings.
