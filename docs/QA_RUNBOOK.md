# Build and QA runbook

## macOS developer machine or GitHub runner

```sh
brew install xcodegen
brew install cocoapods
xcodebuild -version
swift --version
xcrun --sdk iphonesimulator --show-sdk-version
xcodegen generate --spec project.yml
scripts/build_onnxruntime_ios.sh
pod install --project-directory=.
swift test --package-path Packages/YujianDomain
python3 scripts/validate_model_contracts.py
sha256sum -c Models/SHA256SUMS
xcodebuild -workspace YujianApp.xcworkspace -scheme YujianApp \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

For simulator UI tests, select an available iPhone UDID from `xcrun simctl list devices available` and run `xcodebuild test` with that exact destination. Preserve the `.xcresult` bundle with the run. A successful build does not establish model parity, Vision mask quality, iPhone acceptance, or TestFlight delivery. The ONNX Runtime script clones the pinned Microsoft v1.29.0 source and builds local iOS device/simulator pods; TensorFlowLiteSwift is installed from CocoaPods 2.17.0. The Android reference classifier uses TFLite 2.16.1; compare tensor inputs and outputs on the same photos before enabling Release recognition.

For real-device steps, evidence requirements, and privacy handling, follow the [iPhone device QA runbook](DEVICE_QA_RUNBOOK.md). A physical-device smoke run remains `DEVICE_QA_PENDING_USER` until the user records and reviews the evidence.

## Linux cloud environment

Run Python contract and SHA validation. Review Swift source and XcodeGen YAML. This host has no Swift compiler, `xcodebuild`, iOS SDK, Simulator, camera or iPhone. Mark Apple compiler and simulator checks `NOT_RUN_LINUX`, not passed.

## Current evidence

The latest code commit `65e02ffe0d560f92abffffd7895cc258fb0ac8cc` is being validated in [macOS CI run 48794223909](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48794223909). The run has generated the Xcode project and is building the pinned ONNX Runtime source; it is not yet a pass.

The preceding macOS CI run on commit `c6757a2d9177a27e9f31a4c05b61b27bacb99686` passed: [run 48778432197](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48778432197). It built Microsoft ONNX Runtime v1.29.0 from the pinned source commit, installed CocoaPods runtimes, verified model hashes and contracts, passed all 14 Swift domain tests, built the iOS Simulator app, and passed both iPhone Simulator UI tests. The run artifact contains the `.xcresult` bundle and build/test logs.

This CI result does not establish Android/iOS tensor parity, production recognition quality, Vision mask quality, Metal rendering parity, physical iPhone acceptance, or TestFlight delivery. The current model preview is DEBUG-only and its predictions are not persisted. See [the latest runtime integration report](reports/NATIVE_RUNTIME_CI_2026-12-11.md) for status and remaining gates.
