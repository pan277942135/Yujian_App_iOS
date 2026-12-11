# Model and visual asset provenance

All paths below refer to the audited Android `main` revision in `docs/SOURCE_LOCK.md`. The binary files in this repository were copied byte-for-byte and verified by `Models/SHA256SUMS`.

| Asset | Android source path | iOS path | SHA-256 | Rights recorded in source |
|---|---|---|---|---|
| DET_FISH v0.3 detector | `app/src/main/assets/fish_detector_yolox_nano_v0_1.onnx` | `Models/Detector/fish_detector_yolox_nano_v0_1.onnx` | `98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1` | No SPDX or model license field. The user authorized migration into this private project. External distribution rights remain unverified. |
| MODEL_CROP_M1 v0.2 classifier | `app/src/main/assets/fish_classifier.tflite` | `Models/Classifier/fish_classifier_v0_2.tflite` | `29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18` | Internal release `mobile-model-v0.2` from the owner-controlled Yujian repository. No SPDX or redistribution terms are recorded. |
| Class map and tensor contracts | Android `app/src/main/assets/` JSON files | `Models/Manifests/` and `Packages/YujianDomain/.../Resources/class_map.json` | See `Models/SHA256SUMS` | Product data contracts from the owner-controlled source repository. |
| Morning Lake background | `design/system/backgrounds/morning_lake_v1/assets/Morning_Lake_Master_V1.png` | `YujianApp/Resources/Assets.xcassets/MorningLakeMaster.imageset/` | `5fba741088ea186e898cd3bee5777e35978436f427492e6e6122528ef6aa91d7` | Product-uploaded frozen art. No standalone license file was found. Use is limited to this private app pending any broader distribution review. |
| SlimSAM reference | `app/src/main/assets/slimsam/` | Not copied | Manifest hashes are recorded in Android source | `Xenova/slimsam-77-uniform`, revision `5850ab45f587c112167512ffef949107115e26a0`, Apache-2.0 in its manifest. It remains a comparison candidate, not the selected production segmenter. |

The detector and classifier were copied for the owner-controlled iOS migration. The current app target does not bundle or execute them yet. The runtime adapters and model parity checks must land before the app claims real recognition. The SlimSAM encoder and decoder were not copied because the Vision-versus-SlimSAM comparison has not been run.

The Android SlimSAM manifest SHA values match the source binaries, but its declared byte sizes do not. It reports `8,880,692` and `4,902,884` bytes while the checked files contain `8,882,165` and `4,903,810` bytes. This inconsistency is recorded for the next upstream model audit. Neither binary is present in this iOS project.
