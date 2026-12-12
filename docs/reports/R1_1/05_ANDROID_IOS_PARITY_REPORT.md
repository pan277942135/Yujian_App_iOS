# Android / iOS Runtime Parity Report

**Status:** `IOS_VS_PYTHON_REFERENCE_FAIL`; `ANDROID_IOS_RUNTIME_PARITY_PENDING`.

## Evidence boundary

- iOS Simulator source: `82d122a3a012590e9d3b1f49152b6b2b2608762a`; L2 job [150513067173](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48937134712/job/150513067173) passed build, five UI tests, real-model inference, and Evidence ZIP validation before strict parity rejected the candidate.
- Latest Xcode 16 regression: run [48951955515](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48951955515), source `99a5c44` plus report-only `e730036`; all five UI tests and Evidence ZIP validation passed, then the same frozen numeric and ordered Top-3 parity gate failed. No thresholds were relaxed.
- Android source: `pan277942135/Yujian_App_Aistudio` Main `a0bf3eb481e988f2977f41f484a22c77470d0c0c`.
- Android CI [48724234591](https://github.com/pan277942135/Yujian_App_Aistudio/actions/runs/48724234591) passed build, package, and unit checks. Android Runtime and API 36 emulator jobs were skipped.
- The numeric comparison below is iOS Runtime versus the pinned Python model reference. It is not Android Runtime parity.

## iOS versus Python measurements

The comparison used the same licensed photo SHA, exact model identities, and tensor shapes. Thresholds remain frozen in `scripts/compare_model_reference.py`.

| Check | Maximum | Limit | Mean | Limit | Cosine | Limit | Result |
|---|---:|---:|---:|---:|---:|---:|---|
| Detector input | 3.0 | ≤ 1.0 | 0.060955 | ≤ 0.1 | 0.99999882 | ≥ 0.99999 | Fail |
| Detector raw output | 4.908058 | ≤ 0.005 | 0.056492 | ≤ 0.0001 | 0.99999929 | ≥ 0.9999 | Fail |
| Classifier input | 1.917211 | ≤ 0.02 | 0.022520 | ≤ 0.005 | 0.99347670 | ≥ 0.999 | Fail |
| Classifier logits | 0.551182 | ≤ 0.01 | 0.226016 | ≤ 0.001 | 0.99464160 | ≥ 0.9999 | Fail |

Other checks:

- Photo SHA, model identities, tensor payload hashes, and shapes match.
- Both paths produced one eligible detection with a `ready` gate. BBOX IoU was `0.995525`, above the `0.99` requirement.
- Top 1 was `yellow_catfish` on both paths. Top 3 membership matched, but ranks 2 and 3 swapped. The reference probability gap was about `0.002021`; the iOS gap was about `0.001258`. Both exceed the frozen `0.001` near-tie allowance, so ordered Top 3 fails.
- The expanded reference classifier crop is `960×539`; the iOS crop is `960×542`. The BBOX differs by roughly 1–2 source pixels, so the resized classifier image is 224×125 on the reference and 224×126 on iOS. This is a measured crop difference, not a reason to modify the acceptance threshold.
- Isolated same-input-tensor controls show ONNX Runtime and LiteRT/TensorFlowLite outputs agree within floating-point noise. The end-to-end discrepancy is in preprocessing/detection crop, not a demonstrated model-runtime incompatibility.

## Root-cause isolation

A paired-crop diagnostic reran the Python reference preprocessing and TFLite model with the iOS detector box. This does not replace the independent end-to-end parity gate; it isolates whether the classifier mismatch comes from the crop selection or a runtime difference.

- With the original Python detector box, the classifier input differs from iOS by max `1.917211`, mean `0.022520`, cosine `0.993483`; Python ranks classes `[14,11,3]`.
- With the iOS detector box, the Python crop becomes `960×542`, matching the iOS crop dimensions. Its classifier input delta falls to max `0.034858`, mean `0.000748`, cosine `0.99999923`; Python ranks `[14,3,11]`, matching iOS.
- On that paired crop, Python TFLite logits versus iOS logits differ by max `0.051916`, mean `0.016913`, cosine `0.99996912`. The ordered Top 3 matches, but the frozen logit limits still fail.
- The independently prepared detector tensors differ at `31,195` of `519,168` values, with max delta `3.0`. The iOS decode/preprocessor uses ImageIO/CoreGraphics; the Python reference uses Pillow. The evidence localizes the mismatch to the image-to-tensor and resulting detector-box boundary. It does not prove which decoder operation causes each pixel change.

This narrows the failure: the model runtime itself is not the leading cause; small image tensor changes move the detector box enough to change the classifier crop, and crop-level decoder differences remain after matching the box. Closing strict parity requires a shared, deterministic decoded-pixel contract and same-photo Android Runtime evidence. No crop or parity threshold was changed.

## Android Runtime gap and business contract

There is no verified Android TFLite 2.16.1 output for this exact licensed image. The selected Cloud environment has no Android Emulator or `adb` runtime evidence, and the upstream CI skipped its emulator jobs. Build-only evidence is not Runtime parity.

The pinned Android `FishDetectionQualityGate.kt` permits classification for weak-only detections and edge-touching/incomplete fish, and also permits a highest-ranked candidate when multiple strong detections exist. iOS source commit `753396c` now follows Android's weak/incomplete continuation behavior while preserving R1.1's explicit no-auto-pick rule for multi-fish scenes. Multi-fish behavior therefore remains an intentional product-rule difference, and same-photo Android Runtime tensors are still unavailable. These are independent blockers from the measured iOS-versus-Python preprocessing differences.

## Frozen thresholds

| Comparison | Max absolute difference | Mean absolute difference | Cosine similarity |
|---|---:|---:|---:|
| Detector input tensor | ≤ 1.0 | ≤ 0.1 | ≥ 0.99999 |
| Classifier input tensor | ≤ 0.02 | ≤ 0.005 | ≥ 0.999 |
| Detector raw output | ≤ 0.005 | ≤ 0.0001 | ≥ 0.9999 |
| Classifier logits | ≤ 0.01 | ≤ 0.001 | ≥ 0.9999 |

Additional requirements are exact shapes and model identities, matching detection count and gate eligibility, BBOX IoU ≥ 0.99, and ordered Top 3 except for a probability tie margin ≤ 0.001. No threshold was relaxed after observing the mismatch. Android/iOS Runtime parity remains pending until Android's production Runtime generates outputs for the same photo and its gate behavior is reconciled with the single-fish product rule.
