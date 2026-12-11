# Initial readiness report

This report covers the first native project slice from `YUJIAN_IOS_NATIVE_MIGRATION_GOAL_V1_0`.

| Phase | Status | Evidence or remaining work |
|---|---|---|
| P0 repository foundation | BLOCKED | Project files are local. Existing GitHub repo is empty and public. The connected integration can read it but its API denied the visibility change, so no code has been pushed. |
| P1 Android/backend source audit | PARTIAL | Audited Android `main` `a0bf3eb481e988f2977f41f484a22c77470d0c0c` and backend `main` `e73891d25f5dafb63fe08e2c1e2bd5a388961dc8`. Selected model binaries and contracts were copied and hashed. Runtime and external distribution rights still need evidence. |
| P2 native SwiftUI structure | IN_PROGRESS | Four native tabs, camera/photo selection, offline model species list and local fish-catch forms are implemented. The app has not compiled because this host is Linux without Swift/Xcode. |
| P3 model inference and Vision | BLOCKED | Model assets and quality contracts are present. ONNX/TFLite runtime adapters, parity against source outputs and Vision API availability/mask POC remain unimplemented. |
| P4 result and catch | PARTIAL | Manual catch can save locally with explicit source and readback verification. Model result UI, sign-in, authenticated upload, remote sync and server readback remain. |
| P5 Metal visual migration | NOT_STARTED | Native home uses the frozen Morning Lake background. Orb, waterlight, verified FishPath and Metal parity are pending. |
| P6 performance and memory | NOT_STARTED | Timing stages are defined. No iPhone data exists. |
| P7 automated validation | PARTIAL | JSON/plist parsing, model-contract checks, Python bytecode compilation and all copied-asset SHA256 checks passed locally. Domain and UI tests, XcodeGen generation, xcodebuild and Simulator runs remain unrun. macOS CI is configured, awaiting a safe repository push. |
| P8 iPhone acceptance | DEVICE_QA_PENDING_USER | No iPhone, recordings or user evidence are attached. |
| P9 TestFlight | BLOCKED | Apple account and signing material are not configured. |

## Environment

The managed machine is Debian Linux x86_64. `gh` is authenticated as `pan277942135`, and read access to the two upstream repositories and the empty iOS repository succeeded. GitHub reports the iOS repository as public and with no branch. A visibility-change request returned `403 Resource not accessible by integration`. The workflow was not switched to a browser or another channel to bypass that denial. Do not push project files to the current public repository.

The app repository's current remote has no commits. The working source remains local in `/workspace/Yujian_App_iOS`. The owner needs to change the repository to private or grant the connected integration the permission to do that; the local source can then be pushed to establish the `main` branch and run CI.

## Local validation on 2026-12-11

- `python3 scripts/validate_model_contracts.py` passed classifier bytes, release metadata, tensor and preprocessing contracts, class order, detector bytes and pipeline thresholds.
- `sha256sum -c Models/SHA256SUMS` passed for the detector, classifier, JSON contracts, class map, and Morning Lake art.
- All JSON assets/manifests and `YujianApp/Info.plist` parsed successfully.
- The Python validator compiled with `python3 -m py_compile`.
- Swift, Xcode, XcodeGen, iOS SDK, Simulator and a physical iPhone are unavailable in this Linux environment. No Swift compile or XCTest result is claimed.
