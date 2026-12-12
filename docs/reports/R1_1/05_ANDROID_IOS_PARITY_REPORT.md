# Android / iOS Runtime Parity Report

**Status:** MODEL_REFERENCE_COMPARISON_PENDING_IOS_SIMULATOR; ANDROID_IOS_RUNTIME_PARITY_PENDING.

## Evidence available

- Android source is pinned to `pan277942135/Yujian_App_Aistudio` Main `a0bf3eb481e988f2977f41f484a22c77470d0c0c`; model binaries and contracts are frozen to SHA values listed in 01_SOURCE_AND_BASELINE_LOCK.md.
- Python reference execution produced real ONNX/TFLite tensors, hashes, detector BBOX, logits, and Top-3. See the per-photo JSON.
- iOS app runtime code records actual model input tensors in a test-only sidecar and records input/output SHA, tensor shapes, complete 15 logits, Top-K output, class map, and BBOX in an Evidence ZIP. The simulator comparison is implemented but has not run yet.

## Verified business-contract conflict

Android `FishDetectionQualityGate.kt` marks multiple strong detections and edge-touching/incomplete fish as `WARNING`, selects the highest-ranked detection, and keeps the classifier eligible. This conflicts with R1.1's explicit requirement that a multi-fish scene must not automatically choose one fish for the formal classifier/result/FishPath. The iOS gate retains the explicit no-auto-pick safety boundary. Therefore Android/iOS business parity remains pending even if the single-fish model tensor comparison passes; no source behavior is represented as equivalent.

## Missing comparison data

No verified Android device/production-runtime output for this exact photo is available in the current workspace. No iOS Simulator execution output has completed yet. Therefore no tensor-difference, BBOX-IoU, detector-count, or Top-K cross-runtime parity metric is declared.

The Python report is a model reference only. It does not substitute for Android TFLite 2.16.1 or iOS TensorFlowLiteSwift 2.17.0.

## Frozen comparison thresholds

No numeric max/mean error or cosine contract was found in the checked-in model release metadata. These engineering thresholds are frozen in `scripts/compare_model_reference.py` before the first iOS comparison. They account for image-resize/decode rounding at input and float-runtime differences at output; they are acceptance limits, not claims about measured parity.

| Comparison | Max absolute difference | Mean absolute difference | Cosine similarity |
|---|---:|---:|---:|
| Detector input tensor | ≤ 1.0 | ≤ 0.1 | ≥ 0.99999 |
| Classifier input tensor | ≤ 0.02 | ≤ 0.005 | ≥ 0.999 |
| Detector raw output | ≤ 0.005 | ≤ 0.0001 | ≥ 0.9999 |
| Classifier logits | ≤ 0.01 | ≤ 0.001 | ≥ 0.9999 |

Additional requirements: exact tensor shapes and declared payload hashes, exact post-NMS detection counts, exact quality-gate status/eligibility, primary BBOX IoU ≥ 0.99, and exact Top-3 membership/order. A Top-3 order inversion is accepted only when the corresponding probabilities in both runs differ by at most 0.001. Any mismatch is reported; thresholds are not relaxed after observing results.
