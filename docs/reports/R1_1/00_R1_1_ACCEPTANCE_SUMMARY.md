# R1.1 Acceptance Summary

**Task:** `YUJIAN_IOS_NATIVE_MIGRATION_GOAL_V1_0_R1_1`
**Status:** `R1_1_PARTIAL_WITH_EXPLICIT_BLOCKERS`
**Latest code and test source SHA:** `99a5c448e4820bdaf812492fc06c7cc3f4c23452` (CI rerun on `e730036aea40b63fe910e38e5e672b9f39d8e085`, whose changes are documentation only).
**Latest product-source SHA:** `753396c8af88a33d32e4606bfe2aa82b3d9e31bf`

R1.1 delivered a real iOS ONNX + TFLite recognition path, a tested candidate Result/save/readback flow, a verified Runtime cache, and an isolated Vision SeedBox POC. Earlier runs exposed the keyboard-focus and `.xctest` binary-discovery defects; the follow-up runs documented below validate their fixes. The strict frozen Python-reference parity failure and Vision no-mask outcome remain open.

The `e730036` reruns validate the UI and evidence-export fixes: Xcode 16 run [48951955515](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48951955515) passed all five UI tests and Evidence ZIP validation before the unchanged frozen parity gate failed. Xcode 27 run [48952041649](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48952041649) passed all five UI tests, app/POC compilation, and both evidence validators; its Vision JSON confirms three quality requests returned no masks while the asset remained `notReady`. Cache run [48952041892](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48952041892) passed three warm samples in 15m30s, 16m57s, and 13m47s; median 15m30s and maximum 16m57s exceed the 10m P50 and 15m P95 budgets.

| Stage | Status | Evidence and remaining boundary |
|---|---|---|
| P0 CI and Runtime cache | PARTIAL | Cold ONNX Runtime build and cache verification passed. On `82d122a`, all three warm samples passed but exceeded the 10m P50 and 15m P95 budgets. Cache run [48952041892](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48952041892) validates the `99a5c44` test-binary fallback: all three samples passed in 15m30s, 16m57s, and 13m47s; the median 15m30s and maximum 16m57s exceed the time limits. |
| P1 real-photo inference | PASS for the licensed positive smoke photo | Production ONNX Runtime 1.29.0 and TensorFlowLiteSwift 2.17.0 ran in Simulator. The app emitted a detector result and 15 logits. This is a single positive smoke photo, not a class-wide benchmark. |
| P2 Android/iOS parity | BLOCKED | iOS vs Python reference fails numeric tensor/output and ordered Top-3 checks. No Android Runtime output for the same photo is available, so Android/iOS Runtime parity remains unproven. Thresholds remain frozen. |
| P3 Result business flow | PASS in controlled candidate path | The latest Xcode 16 and Xcode 27 Simulator UI suites pass five tests, including catch correction, save, readback, and duplicate suppression. Production recognition admission remains closed pending parity. |
| P4 Xcode 27 admission | PARTIAL | Xcode 27 / Swift 6.4 / iOS 27 SDK checks, Runtime cache, lock validation, Pods deployment adjustment, app/POC compile, headless `simctl` execution, five UI tests, and Evidence ZIP validation passed in [48952041649](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48952041649). |
| P5 Vision SeedBox | PARTIAL | The validated POC JSON in run `48952041649` confirms all three requests ran but returned `VisionError`, with no masks and asset status `notReady` after download. The POC remains outside production; the reviewed 45-photo / 15-class mask Ground Truth set is absent. |

The real-iPhone visual, camera, thermal, and physical-memory acceptance remains assigned to the user. The Simulator `.app` is evidence only and is not an iPhone-installable build.

## Evidence links

- [L1/L2 Simulator run on `82d122a`](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48937134712): all five XCUITests passed; strict parity gate then failed as expected from its measured differences.
- [Runtime cache and warm-run acceptance on `82d122a`](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48937183580): cache prime and all three warm samples passed; durations were 15m31s, 17m55s, and 16m26s, all over budget.
- [First exact-source cached UI test attempt on `db1b72c`](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48942461593): the cache key matched, but its `.xctestrun` was missing; the run was cancelled after the fallback build exposed the gap.
- [Xcode 27 build and first Simulator attempt](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48938289206): source `03bd64f`; app build succeeded, then Simulator.app name lookup failed.
- [Xcode 27 standard-path attempt](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48939706110): source `55492c4`; app compiled, then the runner lacked `Simulator.app` at the selected-Xcode path.
- [Headless Xcode 27 retry](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48941921969): source `1e84be8`; `simctl` booted the device and the app ran, but the POC test failed to locate its summary element and no validated Vision artifacts were produced.
- [Xcode 27 label-selector rerun](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48944194770): source `4f488c0`; checks the dynamic POC summary through its visible label.
- [Corrected exact-source cache warm-run acceptance](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48945574419): source `f01b28b`; primes reusable UI test products before the serialized samples.
- [Latest completed Xcode 16 build and Simulator regression on prior source](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48948340445): source `00c677c`; all five UI tests and Evidence validation passed, final gate failed at frozen model-reference parity.
- [Latest completed Xcode 27 Vision SDK admission on prior source](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48948348635): source `00c677c`; reruns Simulator POC and evidence export after the selector fixes.
- [Current cache warm-run acceptance](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48948348590): source `00c677c`; L0/Runtime cache passed, but Simulator test-product validation rejected the test binary because Xcode 16 omitted its test-bundle Info.plist. No warm sample completed.
- [Latest Xcode 16 regression and parity](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48951955515): source/test `99a5c44`; five UI tests and Evidence ZIP validation passed, then the frozen parity gate failed.
- [Latest Xcode 27 Vision POC](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48952041649): source/test `99a5c44`; app and POC built, all five UI tests and validators passed, but all three Vision requests returned no mask.
- [Latest cache warm-run acceptance](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48952041892): all three passed in 15m30s, 16m57s, and 13m47s; median 15m30s and maximum 16m57s exceed budget.
- [Android upstream CI](https://github.com/pan277942135/Yujian_App_Aistudio/actions/runs/48724234591): build/package/unit checks passed; Android Runtime and API 36 emulator jobs were skipped.

See [13_EVIDENCE_INDEX.md](13_EVIDENCE_INDEX.md) for run, artifact, and source identities.
