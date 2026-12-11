# Native runtime integration and CI report

## Current code and validation

The runtime integration was validated on code commit `c6757a2d9177a27e9f31a4c05b61b27bacb99686` on `main`. macOS CI run [48778432197](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48778432197) completed successfully on 2026-12-11.

- Microsoft ONNX Runtime v1.29.0 built from pinned commit `2e2543fbe9fae542f921d47a72d21d5a4ef0b710` for iPhone device arm64 and Simulator arm64/x86_64.
- CocoaPods installed ONNX Runtime Objective-C 1.29.0 and TensorFlowLiteSwift 2.17.0.
- Model SHA-256 and runtime contract validation passed.
- Swift domain tests: 14 passed, 0 failed.
- iOS Simulator app build: succeeded.
- iPhone Simulator UI tests: 2 passed, 0 failed.

The CI artifact contains the `.xcresult` bundle and build/test logs. Its generated `Podfile.lock` records absolute runner temporary paths for the locally built ONNX pods, so it is evidence only and is not a portable repository lockfile.

## Runtime status

The iOS app now has ONNX detector and TFLite classifier adapters with model hash checks, input/output schema checks, the domain quality gate, and a DEBUG-only experimental preview. The preview is not a production recognition flow; predictions are not persisted. Android uses TFLite 2.16.1 while iOS uses 2.17.0, so cross-runtime parity is not established.

## Remaining migration gates

- Compare detector and classifier input tensors and outputs with Android on a reviewed, consented image set; resolve preprocessing and runtime-version differences before enabling Release predictions.
- Complete the recognition result and catch flow with production quality controls.
- Implement the Vision mask path and validate mask quality on a reviewed dataset.
- Implement and compare the Metal render path against Android references.
- Wire timing events into app flows, then collect iPhone performance and memory evidence.
- Complete physical iPhone acceptance.
- Configure Apple signing and App Store Connect before claiming TestFlight delivery.

## Environment

The selected Cloud environment is Debian Linux x86_64, running and connected. The local environment has no Xcode, iOS SDK, Simulator, camera, or iPhone. Apple builds and simulator tests run on GitHub's `macos-15` runner. The updated environment start instructions are saved as a configuration draft and still need review and publication in environment settings.
