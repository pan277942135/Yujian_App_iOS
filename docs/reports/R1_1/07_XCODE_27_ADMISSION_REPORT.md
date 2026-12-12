# Xcode 27 Admission Report

**Status:** PENDING.

The independent .github/workflows/ios-xcode27-vision-poc.yml job targets GitHub's standard xcode-27 runner. It records macOS/architecture, selected Xcode and Swift versions, iPhoneOS and Simulator SDKs, Simulator runtimes and devices; it requires Xcode 27 and iOS 27 SDKs before building the app and running the same Simulator test.

The job was not started before the initial Xcode 16.4 cache build finished. No Xcode 27 compilation claim is made yet. It uses the regular runner size, not an xlarge runner.
