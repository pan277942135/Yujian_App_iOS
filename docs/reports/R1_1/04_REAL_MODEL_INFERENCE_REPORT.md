# Real Model Inference Report

## Python model reference: executed

The licensed Wikimedia Commons yellow-catfish smoke photo ran through ONNX Runtime 1.29.0 CPU and LiteRT 1.4.0 in the Cloud Linux environment. The script calls InferenceSession.run() and Interpreter.invoke() on the frozen app models.

- Photo SHA-256: 9e8d67756076cd28d7c5ca76594aae75ee311cb6f2ff0965af554d2633afa3ee
- Detector input: [1,3,416,416], SHA-256 e000eb72a1f1574c81462808371f32ae6ec2c7b6e8b8992976a6e94f8f2c437e
- Detector output: [1,3549,6], SHA-256 9a70a6a312aaa53b5446d05cb6a06159a648ca66c39ebbc26b84158d374379d7
- Post-NMS: one detection, confidence 0.8411562, BBOX [0.0221574,0.1784734,0.9638820,0.7539406], quality gate ready
- Classifier input: [1,3,224,224], SHA-256 4083857b17fdeee45f8a7d3f29fe8324726170ed4078f83895db8396d67b93ba
- Classifier output: [1,15], SHA-256 534a50be867fa491634c13bf05b1911ed8efae8fa8f141c22c433baa223cee55
- Reference Top 1: class 14 yellow_catfish / 黄骨鱼, confidence 0.9775758
- Contract source: Android Main `a0bf3eb481e988f2977f41f484a22c77470d0c0c`; this pins the source basis and does not imply Android runtime execution.

The machine-readable output is [04_python_model_reference_yellow_catfish.json](04_python_model_reference_yellow_catfish.json). Python's crop/resize reference is not an Android runtime result and is not claimed as iOS runtime parity.

## iOS Simulator

The committed XCUITest passes this CC BY 3.0 image through the app fixture handoff, production ONNX/TFLite adapters, single-fish gate, editable catch form, local persistence/readback, relaunch, and Evidence export. It does not substitute model outputs. Run 48917998372 passed CocoaPods deployment but stopped on a Swift 6 Sendable error before Simulator launch. The string-only MainActor fix requires another macOS run.

## Fixture authorization

The photo is Huangdan2060's Wikimedia Commons Pelteobagrus fulvidraco image under CC BY 3.0. Attribution and derivative SHA are in [UITest resource README](../../../Tests/UITests/Resources/README.md). This is a positive smoke photo, not a 15-class benchmark.

The four Android `test_catches` files were SHA-256 inventoried but not copied into this Public repository: no photo license or attribution was found beside them or in the upstream third-party notices. The second file also has PNG bytes despite its `.jpg` suffix.

| Android test fixture | SHA-256 |
|---|---|
| `test_fish_01_catfish.jpg` | `a01d70680eadfceac1b9a53ecf6a30ceb01b538bea76972dcad15780cfc6662f` |
| `test_fish_02_yellow_catfish.jpg` | `9a761a78be05a6635b5b545657aae59fef948ff12c67f7574cb4310d4d41c70e` |
| `test_fish_03_mandarin_fish.jpg` | `ad0c22956cc11288972e0b3d958508f0dd0cb3f3ec44f335af27e258f211b154` |
| `test_fish_04_mandarin_perch.jpg` | `88987b1d31db0f76e8680b4ded1b3ecebbcc3962dab521b9f7b1e4dae6718a7e` |
