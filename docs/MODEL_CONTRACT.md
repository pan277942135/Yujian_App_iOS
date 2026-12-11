# Recognition model contracts

## DET_FISH v0.3

Source binary `Models/Detector/fish_detector_yolox_nano_v0_1.onnx` is YOLOX Nano, one `fish` class, 416 input, SHA-256 `98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1`. Its source path, source commit, file size and missing SPDX declaration are in `Models/Manifests/detector_release_contract.json`.

The recognition pipeline contract uses strong confidence `0.35`, weak confidence `0.20`, NMS IoU `0.45`, minimum primary area ratio `0.08` and incomplete edge margin `0.015`. Crop expansion is `0.15`.

`Models/Manifests/detector_runtime_contract.json` records the sanitized Android runtime schema from the locked source commit. The ONNX input is float32 `images` with shape `[1,3,416,416]` in NCHW layout. The output is float32 `[1,3549,6]`; each row is decoded `[center_x, center_y, width, height, objectness, fish_probability]` in 416-input pixels. Confidence is `objectness * fish_probability`; candidates enter NMS at the weak threshold `0.20` and NMS uses IoU `0.45`.

Detector preprocessing reads RGB source pixels, emits BGR NCHW values, applies top-left letterboxing with fill `114`, and uses the source Android runtime's Pillow-compatible bilinear filter. Its bounded orientation retry is `ORIGINAL`, `CW90`, `CCW90` and runs only after `NO_FISH`. The exact source metadata hash and its relationship to the model binary are recorded in the runtime manifest. `YujianDomain` implements the source output-row decode, inverse letterbox mapping, confidence product, NMS, and rotation retry coordinate restoration. CI validates the schema and domain contracts; ONNX runtime inference and detector image preprocessing are still absent, so this does not claim model inference parity.

## MODEL_CROP_M1 v0.2

The classifier is release `mobile-model-v0.2`, model `MODEL_CROP_M1_v0.2`, dataset `DS_M1_v1.1`. Its exact bytes, metadata and class-map hashes are checked by `scripts/validate_model_contracts.py` and `Models/SHA256SUMS`.

Input is float32 `[1,3,224,224]`, NCHW. Output is float32 `[1,15]` logits. Preprocessing uses RGB letterbox, crop expansion `0.15`, padding RGB `[124,116,104]`, mean `[0.485,0.456,0.406]` and standard deviation `[0.229,0.224,0.225]`.

Class order is immutable and `species_key` is the stable product identifier. It is not interchangeable with the numeric index.

| Index | `species_key` | Chinese name |
|---:|---|---|
| 0 | `bighead_carp` | 鳙鱼 |
| 1 | `black_carp` | 青鱼 |
| 2 | `blunt_snout_bream` | 鳊鱼 / 武昌鱼 |
| 3 | `chinese_catfish` | 鲶鱼 |
| 4 | `common_carp` | 鲤鱼 |
| 5 | `crucian_carp` | 鲫鱼 |
| 6 | `grass_carp` | 草鱼 |
| 7 | `largemouth_bass` | 加州鲈 |
| 8 | `mandarin_fish` | 鳜鱼 |
| 9 | `sharpbelly` | 白条 |
| 10 | `silver_carp` | 白鲢 |
| 11 | `snakehead` | 黑鱼 |
| 12 | `tilapia` | 罗非鱼 |
| 13 | `topmouth_culter` | 翘嘴鲌 |
| 14 | `yellow_catfish` | 黄骨鱼 |

## Runtime decision

The source Android app uses ONNX Runtime Android `1.29.0` and TensorFlow Lite `2.16.1`. Those are reference versions, not a production iOS runtime selection. Evaluate the iOS ONNX CPU baseline and Core ML Execution Provider, plus the TFLite CPU baseline and available delegates, on the same iPhone and test images. Record class parity before selecting optimized providers. Do not convert or replace the released model without a separately measured parity report.
