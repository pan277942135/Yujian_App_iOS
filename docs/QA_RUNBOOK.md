# Build and QA runbook

## macOS developer machine or GitHub runner

```sh
brew install xcodegen
xcodebuild -version
swift --version
xcrun --sdk iphonesimulator --show-sdk-version
xcodegen generate --spec project.yml
swift test --package-path Packages/YujianDomain
python3 scripts/validate_model_contracts.py
sha256sum -c Models/SHA256SUMS
xcodebuild -project YujianApp.xcodeproj -scheme YujianApp \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

For simulator UI tests, select an available iPhone UDID from `xcrun simctl list devices available` and run `xcodebuild test` with that exact destination. Preserve the `.xcresult` bundle with the run. A successful build does not establish model inference, Vision mask quality, iPhone acceptance, or TestFlight delivery.

## Linux cloud environment

Run Python contract and SHA validation. Review Swift source and XcodeGen YAML. This host has no Swift compiler, `xcodebuild`, iOS SDK, Simulator, camera or iPhone. Mark Apple compiler and simulator checks `NOT_RUN_LINUX`, not passed.

## Current evidence

The model files were copied from the locked upstream checkout and their hashes were checked. The Python contract validator, package tests, XcodeGen generation, xcodebuild, simulator UI tests and iPhone tests remain to be run. The macOS workflow is configured but has not run because the target repository is currently public and the GitHub integration denied the private-visibility update.
