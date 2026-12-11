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

## Linux cloud environment

Run Python contract and SHA validation. Review Swift source and XcodeGen YAML. This host has no Swift compiler, `xcodebuild`, iOS SDK, Simulator, camera or iPhone. Mark Apple compiler and simulator checks `NOT_RUN_LINUX`, not passed.

## Current evidence

The model files were copied from the locked upstream checkout and their hashes were checked. The Python contract validator, package tests, XcodeGen generation, xcodebuild, simulator UI tests and iPhone tests remain to be run. The macOS workflow is configured but has not run because the target repository is currently public and the GitHub integration denied the private-visibility update.
