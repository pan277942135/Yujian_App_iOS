# Apple Vision segmentation POC

## Contract

Use the DET_FISH v0.3 normalized box from the same photo, session and attempt as the classifier. First verify the installed Apple SDK's availability and runtime behavior for `GenerateIterativeSegmentationRequest(seedBox:)` and `QualityLevel` on the selected minimum iOS version. The Linux environment has no Vision SDK, so this API check has not run.

## SDK availability check (2026-12-11)

Apple's current Vision documentation identifies `GenerateIterativeSegmentationRequest` and its `QualityLevel` as introduced in iOS 27.0. The request accepts a seed point, rectangle or scribble, and the documented interface supports iterative refinement points. This API is not fish-specific and its availability does not establish fish-mask quality.

The app currently targets iOS 17.0, while its verified macOS CI runner reports Xcode 16.4. That toolchain predates the documented iOS 27 API, so the request cannot be compiled or exercised in the current workflow. Keep the production code path behind SDK and runtime availability checks; do not raise the app's minimum OS or silently substitute a different Vision request. Revisit the POC with an Xcode 27 SDK and a compatible physical iPhone before selecting a production path.

Official references:

- [GenerateIterativeSegmentationRequest](https://developer.apple.com/documentation/vision/generateiterativesegmentationrequest) — platform availability reported as iOS 27.0.
- [QualityLevel](https://developer.apple.com/documentation/vision/generateiterativesegmentationrequest/qualitylevel-swift.enum) — platform availability reported as iOS 27.0.

For each qualified single-fish photo, compare Fast, Balanced and Accurate. Record elapsed time, returned mask dimensions, memory peak, fish coverage, tail, dorsal fin and mouth completeness, abdomen edge quality, background inclusion and contour continuity. Restore the mask using the photo orientation and normalized source geometry. Do not stretch a mask to fit a source image.

## Quality and data gate

Before evaluating a model, freeze quality thresholds and obtain at least 45 real photos across the 15 species, plus multi-fish, incomplete-fish, small-fish and no-fish negatives. Ground truth must be manually drawn or manually reviewed. The four Android `test_catches` images are smoke inputs only.

Report per-image and per-species IoU, Dice, Boundary F1, contour completeness, foreground coverage and false background inclusion. Report P50/P95 and separate measurements for each Vision quality level. Compare SlimSAM only on the same device and photos. A source manifest alone is not quality evidence.

Current status is `BLOCKED`: the selected CI SDK is older than the API's documented iOS 27 availability; no compatible iPhone or reviewed 45-image mask dataset is attached. No Vision mask result is claimed.
