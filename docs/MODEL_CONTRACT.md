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

## iOS runtime integration status

The app bundles ONNX Runtime Objective-C 1.29.0 and TensorFlowLiteSwift 2.17.0 through CocoaPods. CI builds the ONNX Runtime Apple framework from the official Microsoft v1.29.0 source commit `2e2543fbe9fae542f921d47a72d21d5a4ef0b710`; the local pod avoids the official prebuilt download host, which returned a TLS certificate hostname mismatch in the selected runner. The detector runtime matches the Android ONNX Runtime version. The classifier package differs from Android's TFLite 2.16.1 and remains unverified for output parity. Both adapters check frozen model SHA values, tensor names/shapes, and float32 types at runtime. DEBUG builds can invoke the two real model assets for engineering inspection; the preview is not saved or used by the Release capture flow.

The detector input resizer follows the Android implementation's Pillow-compatible 22-bit fixed point contract. The classifier crop uses a Core Graphics filtered draw to simulate Android Canvas scaling. Pixel equality between these platform image renderers has not been measured. ImageIO downsamples source photos above 16 MP to a 4096-pixel longest edge before preprocessing to bound memory use. Treat these as implementation details pending the source parity corpus, not as parity evidence.

## Runtime decision

The source Android app uses ONNX Runtime Android `1.29.0` and TensorFlow Lite `2.16.1`. The current iOS CPU baseline uses ONNX Runtime Objective-C `1.29.0` and TensorFlowLiteSwift `2.17.0`. Evaluate the iOS and Android outputs on the same consented image corpus and physical iPhone. Record class and tensor parity before enabling production capture results or selecting optimized providers. Do not convert or replace the released model without a separately measured parity report.
