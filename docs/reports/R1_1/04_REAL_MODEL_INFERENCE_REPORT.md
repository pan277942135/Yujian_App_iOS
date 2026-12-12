# Real Model Inference Report

## Python model reference

The pinned Cloud Linux environment ran the licensed Wikimedia Commons yellow-catfish photo through ONNX Runtime 1.29.0 CPU and LiteRT 1.4.0. The script called `InferenceSession.run()` and `Interpreter.invoke()` on the frozen app models.

- Photo SHA-256: `9e8d67756076cd28d7c5ca76594aae75ee311cb6f2ff0965af554d2633afa3ee`.
- Detector input: `[1,3,416,416]`; SHA-256 `e000eb72a1f1574c81462808371f32ae6ec2c7b6e8b8992976a6e94f8f2c437e`.
- Detector output: `[1,3549,6]`; SHA-256 `9a70a6a312aaa53b5446d05cb6a06159a648ca66c39ebbc26b84158d374379d7`.
- NMS result: one detection, confidence `0.8411562`, BBOX `[0.0221574,0.1784734,0.9638820,0.7539406]`, quality gate `ready`.
- Classifier input: `[1,3,224,224]`; SHA-256 `4083857b17fdeee45f8a7d3f29fe8324726170ed4078f83895db8396d67b93ba`.
- Classifier output: `[1,15]`; SHA-256 `534a50be867fa491634c13bf05b1911ed8efae8fa8f141c22c433baa223cee55`.
- Reference Top 1: class 14 `yellow_catfish` / 黄骨鱼, confidence `0.9775758`.

The machine-readable result is [04_python_model_reference_yellow_catfish.json](04_python_model_reference_yellow_catfish.json). It is a model reference, not an Android Runtime result.

## iOS Simulator

The Xcode 16.4 / iOS 18.5 Simulator job [150513067173](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48937134712/job/150513067173), source `82d122a`, executed the same licensed photo through the production ONNX Runtime Objective-C 1.29.0 detector and TensorFlowLiteSwift 2.17.0 classifier. It predicted `yellow_catfish` at `98.823%` confidence and emitted all 15 logits.

All five XCUITests passed. The flow corrected the candidate species to `bighead_carp`, edited catch fields, saved, read back, suppressed a duplicate save, relaunched, and read the catch again. Evidence ZIP validation returned `valid=true`, with 34 timing records, 12 memory samples, one detector result, 15 logits, and `original_photo_included=false`. The production path reports `NOT_RUN_IN_RECOGNITION_PIPELINE` for mask and `bbox_used_as_mask=false`; Result/save completed without a mask.

The strict iOS-vs-Python comparison in the same L2 run failed the frozen numeric and ordered Top-3 checks. See [05_ANDROID_IOS_PARITY_REPORT.md](05_ANDROID_IOS_PARITY_REPORT.md). This run proves real iOS Runtime inference and candidate Result closure, not Android/iOS Runtime parity.

## Fixture authorization

The photo is Huangdan2060's Wikimedia Commons *Pelteobagrus fulvidraco* image under CC BY 3.0. Attribution and derivative SHA are in the [UITest resource README](../../../Tests/UITests/Resources/README.md). It is one positive smoke photo, not a 15-class benchmark.

The four Android `test_catches` files were SHA-256 inventoried but not copied into this Public repository because no photo license or attribution was found next to them or in the upstream third-party notices. The second file has PNG bytes despite its `.jpg` suffix.

| Android test fixture | SHA-256 |
|---|---|
| `test_fish_01_catfish.jpg` | `a01d70680eadfceac1b9a53ecf6a30ceb01b538bea76972dcad15780cfc6662f` |
| `test_fish_02_yellow_catfish.jpg` | `9a761a78be05a6635b5b545657aae59fef948ff12c67f7574cb4310d4d41c70e` |
| `test_fish_03_mandarin_fish.jpg` | `ad0c22956cc11288972e0b3d958508f0dd0cb3f3ec44f335af27e258f211b154` |
| `test_fish_04_mandarin_perch.jpg` | `88987b1d31db0f76e8680b4ded1b3ecebbcc3962dab521b9f7b1e4dae6718a7e` |
