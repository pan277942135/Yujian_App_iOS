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

## Cache migration and lockfile retry

- Run: [48917456960](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48917456960), source `87b20bc09025b29f247d08c64d28bad23b6ab326`.
- Runtime cache restore used the previous verified cache, validated every manifest file, and reported `HIT_REKEYED` in about 0.4s. It promoted and saved the new fingerprint, avoiding another cold Runtime build.
- The Simulator workflow then stopped at `pod install --deployment` before Swift compilation: the lock template had ONNX Runtime ObjC spec checksum `a11e763f…`, while the cached generated podspec resolved to `bb6d98c6…`.
- The lock template and its materialization test now pin the checksum observed in the CI failure. The next run must validate the corrected lock, Swift actor fix, and Simulator test path.

## Corrected lockfile and Swift actor follow-up

- Run: [48917998372](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48917998372), source `f4198c4f09f35e90746bf29558d41b39897b93ca`, 6m31s.
- The current lock-template fingerprint restored and rekeyed the same verified 84-file Runtime cache in about 0.4s. `pod install --deployment` then passed with the corrected `bb6d98c6…` local podspec checksum.
- Swift compilation reached the Evidence exporter and rejected returning non-Sendable `[String: Any]` from a MainActor-isolated method. The local follow-up now reads only the two `UIDevice` strings on MainActor, then builds the dictionary outside that actor.
- The run stopped during app compilation before Simulator boot or UI tests. The cache key and manifest for the corrected dependency lock are valid and saved.

The cache warm-repeat timing and P95 remain unmeasured. No run has reached Simulator boot or UI tests.
