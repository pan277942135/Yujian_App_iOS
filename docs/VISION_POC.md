# Apple Vision segmentation POC

## Contract

Use the DET_FISH v0.3 normalized box from the same photo, session and attempt as the classifier. First verify the installed Apple SDK's availability and runtime behavior for `GenerateIterativeSegmentationRequest(seedBox:)` and `QualityLevel` on the selected minimum iOS version. The Linux environment has no Vision SDK, so this API check has not run.

For each qualified single-fish photo, compare Fast, Balanced and Accurate. Record elapsed time, returned mask dimensions, memory peak, fish coverage, tail, dorsal fin and mouth completeness, abdomen edge quality, background inclusion and contour continuity. Restore the mask using the photo orientation and normalized source geometry. Do not stretch a mask to fit a source image.

## Quality and data gate

Before evaluating a model, freeze quality thresholds and obtain at least 45 real photos across the 15 species, plus multi-fish, incomplete-fish, small-fish and no-fish negatives. Ground truth must be manually drawn or manually reviewed. The four Android `test_catches` images are smoke inputs only.

Report per-image and per-species IoU, Dice, Boundary F1, contour completeness, foreground coverage and false background inclusion. Report P50/P95 and separate measurements for each Vision quality level. Compare SlimSAM only on the same device and photos. A source manifest alone is not quality evidence.

Current status is `BLOCKED`: no iPhone or Apple Vision SDK is attached to this Linux cloud environment, and this checkout does not include the minimum reviewed 45-image mask dataset. No Vision mask result is claimed.
