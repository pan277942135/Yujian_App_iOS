# Source and Baseline Lock

## iOS repository

- Repository: pan277942135/Yujian_App_iOS
- Visibility: Public, unchanged.
- Main before this work: cec1e0a9a4c1e206c4470ab5dd3840d86274c055
- R1.1 commit pushed to main: d9b8670dea312cae2d43765785b4c5b35dd75062
- Previous stable macOS CI: [run 48794223909](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48794223909), successful at product SHA 65e02ffe0d560f92abffffd7895cc258fb0ac8cc.

## Upstream source refs

Rechecked with git ls-remote on 2026-12-12:

| Source | Main SHA | Use |
|---|---|---|
| pan277942135/Yujian_App_Aistudio | a0bf3eb481e988f2977f41f484a22c77470d0c0c | Android product contracts and assets |
| pan277942135/Yujian | e73891d25f5dafb63fe08e2c1e2bd5a388961dc8 | Backend and model factory |

These refs match [SOURCE_LOCK.md](../../SOURCE_LOCK.md). The check only confirms source identity; it does not provide Android device-runtime output.

## Frozen model assets

| Model | Identity | SHA-256 |
|---|---|---|
| DET_FISH v0.3 | Models/Detector/fish_detector_yolox_nano_v0_1.onnx | 98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1 |
| MODEL_CROP_M1 v0.2 | Models/Classifier/fish_classifier_v0_2.tflite | 29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18 |

The 15-class order is unchanged. Model SHA and contract checks pass in Linux validation.

## Protected user change

YujianApp/Features/Catches/YujianAccountAPI.swift contains the pre-existing Keychain diff. It remains unstaged and uncommitted in the local workspace; it is excluded from R1.1 commit d9b8670.

The untracked environment session file :memory:.ses was not read or staged.
