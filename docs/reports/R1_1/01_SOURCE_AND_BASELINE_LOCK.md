# Source and Baseline Lock

## iOS repository

- Repository: `pan277942135/Yujian_App_iOS`.
- Visibility: Public; unchanged at the user's direction.
- Latest source containing code changes: `99a5c448e4820bdaf812492fc06c7cc3f4c23452` (the following pushed commit updates reports only).
- Latest product-source SHA: `753396c8af88a33d32e4606bfe2aa82b3d9e31bf`.
- The user's pre-existing Keychain diff in `YujianApp/Features/Catches/YujianAccountAPI.swift` remains local, unstaged, and uncommitted. It is not part of the R1.1 code SHA.
- The untracked `:memory:.ses` workspace file was left untouched.

## R1.1 code changes

| Commit | Change |
|---|---|
| `919d33e` | Identify the Simulator `.app` by bundle ID. |
| `ef90f5e` | Skip a redundant generic build in L1; `xcodebuild test` still builds the selected Simulator app. |
| `eaecae6` | Cache exact-source DerivedData with Xcode and SDK identity. |
| `1ee3f57` | Validate the materialized pod lock, permitting only checksums for locally generated ONNX Runtime podspecs to vary. |
| `82d122a` | On Xcode 27, raise only generated Pods deployment targets below the app's iOS 17 minimum. The app target is unchanged. |
| `03bd64f` | Adapt the isolated Vision POC to Xcode 27's `CVReadOnlyPixelBuffer` and `NormalizedRect` APIs; the full app build passed on Xcode 27. |
| `55492c4` | Resolve `Simulator.app` from the selected Xcode developer directory rather than relying on Launch Services' app-name lookup. |
| `1e84be8` | Continue Simulator tests through `simctl` when the Xcode 27 runner lacks `Simulator.app` at the standard paths. |
| `db1b72c` | Reuse complete exact-source Simulator test products with `test-without-building`; fall back to full build when the cache or its app, test bundle, or `.xctestrun` is incomplete. |
| `4f488c0` | Find the dynamic iOS 27 Vision POC summary by its visible label so the test can archive the runtime report. |
| `f01b28b` | Prime the exact-source Simulator cache with `build-for-testing` so the cache contains the `.xctestrun` file required for warm `test-without-building` runs. |
| `7a7b47e` | Select an alternate species option exposed by the platform's SwiftUI picker; broaden `.xctestrun` discovery and report missing test products. |
| `753396c` | Align weak-detection and incomplete-fish continuation with Android's warning paths while blocking multi-fish auto-selection as R1.1 requires. |
| `00c677c` | Keep the selected species label for catch readback after making the picker selection dynamic. |
| `99a5c44` | Resolve the UI test binary from its target name when Xcode omits test bundle `Info.plist`; wait for keyboard focus and retry field taps; export POC JSON and `.xcresult` attachments even when UI tests fail. |

Previous stable macOS CI: [48794223909](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48794223909), successful at product SHA `65e02ffe0d560f92abffffd7895cc258fb0ac8cc`.

The `82d122a` Xcode 16.4 / iOS 18.5 Simulator L2 job [150513067173](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48937134712) passed app build, five UI tests, real ONNX/TFLite inference, and Evidence ZIP validation. The `03bd64f` job [48938272586](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48938272586) repeated the same checks and failed at the strict parity gate. Xcode 16 run [48940979565](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48940979565) on `1e84be8` passed five UI tests and evidence validation, then failed only at strict Python-reference parity. The `db1b72c` Xcode 16 run [48942445216](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48942445216) also passed five UI tests and evidence validation before the frozen parity gate failed. Source `4f488c0` is under Xcode 16 CI [48944186707](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48944186707) and Xcode 27 Simulator validation [48944194770](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48944194770). The exact-source cache acceptance remains on `db1b72c`.

The `db1b72c` cache attempt [48942461593](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48942461593) matched its exact-source key but lacked `.xctestrun`, so its first warm job fell back to a 14m39 full build; the remaining duplicate samples were cancelled. Commit `f01b28b` changed cache priming to `build-for-testing`, but acceptance [48945574419](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48945574419) still failed the generated product completeness check before samples. Commit `7a7b47e` broadened discovery and diagnostics; its first L1 attempt failed to compile because three later UI-test assertions still referenced the renamed `alternateSpecies` variable. Commit `00c677c` fixes the stale UI-test references. Its Xcode 16 L2 run [48948340445](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48948340445) passed five UI tests and Evidence ZIP validation in 18m40s, then failed the frozen model-reference gate. Its Xcode 27 run [48948348635](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48948348635) compiled the app/POC and passed four of five tests; the recognition/save test failed when `catch-length` did not receive keyboard focus. Cache acceptance [48948348590](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48948348590) passed L0/Runtime checks but rejected products because the test bundle had no Info.plist. Commit `99a5c44` implements the target-name fallback, keyboard-focus waits/retry, and artifact export after UI-test failure; all three fixes await new CI evidence.

## Upstream source refs

Rechecked with `git ls-remote` on 2026-12-12:

| Source | Main SHA | Use |
|---|---|---|
| `pan277942135/Yujian_App_Aistudio` | `a0bf3eb481e988f2977f41f484a22c77470d0c0c` | Android product contracts and assets. |
| `pan277942135/Yujian` | `e73891d25f5dafb63fe08e2c1e2bd5a388961dc8` | Backend and model factory. |

These refs match [SOURCE_LOCK.md](../../SOURCE_LOCK.md). Source identity does not supply Android device-runtime output.

## Frozen model assets

| Model | Identity | SHA-256 |
|---|---|---|
| Detector | `DET_FISH_v0.3`; `Models/Detector/fish_detector_yolox_nano_v0_1.onnx` | `98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1` |
| Classifier | `MODEL_CROP_M1_v0.2`; `Models/Classifier/fish_classifier_v0_2.tflite` | `29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18` |

The classifier remains 15-class NCHW Float32 input and logits output. Model SHA and contract checks pass in L0 validation.

Current job/artifact references and acceptance boundaries are in [13_EVIDENCE_INDEX.md](13_EVIDENCE_INDEX.md).
