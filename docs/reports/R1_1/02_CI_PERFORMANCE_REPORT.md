# CI Performance Report

## Workflow design

- L0: Linux model SHA/contracts, workflow parsing, Python checks, cache-manifest tests, git diff --check.
- L1: macOS 15 app build, real iPhone Simulator, XCUITest model/result flow, app and .xcresult artifacts.
- L2: preserved full build/simulator regression, now restoring a source/Xcode/SDK/platform/build-script keyed ONNX Runtime cache.
- Xcode 27: separate official standard xcode-27 runner workflow.

The new fast and Vision workflows are manually dispatchable and run on pull requests. They are intentionally not launched in parallel with the initial L2 push run, avoiding simultaneous cold ONNX Runtime builds.

## Baseline

The most recent verified pre-R1.1 L2 run is [48794223909](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48794223909). Its job duration was 78 minutes 49 seconds:

| Step | Duration |
|---|---:|
| ONNX Runtime source build | 69m 33s |
| CocoaPods runtime install | 2m 48s |
| Swift Domain tests | 23s |
| Simulator app build | 1m 01s |
| Simulator UI tests | 4m 23s |
| Remaining setup, contracts, and artifact | about 41s |

## R1.1 run

- Run: [48905851254](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48905851254)
- Source: d9b8670dea312cae2d43765785b4c5b35dd75062
- Runner: macOS 15, Xcode 16.4 (16F6), Swift 6.1.2, iOS Simulator SDK 18.5.
- Run time: 00:27:19–01:53:03 UTC (85m44s).
- Runtime cache: cold build completed successfully in 79m19s; the manifest was valid and the verified cache was saved. Cache key: `onnxruntime-ios-8aa51049362b6ff6611bef0c8d54374faf8ef0661c15e8bafc9e3df218ff5d95`.
- Swift Domain tests, model hashes and model contracts passed.
- The app build failed at 01:52:54 UTC before Simulator boot or UI tests. Swift 6 rejected `UIDevice.current.systemVersion` and `.model` in nonisolated `RecognitionEvidenceExporter.environmentIdentity()`.
- The run artifact `ios-ci-d9b8670dea312cae2d43765785b4c5b35dd75062` includes the build log, cache identity and verified cache manifest. It contains no Simulator result bundle.

The actor-isolation fix is present in the local working tree. A new macOS run is required before claiming app compilation, Simulator inference or cache reuse. The cache warm-repeat timing and P95 remain unmeasured.
