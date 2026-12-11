# iOS architecture

## Current targets

`YujianApp` owns native navigation, camera/photo selection, SwiftData persistence and presentation. `Packages/YujianDomain` owns stable fish IDs, model-index mapping, recognition status values, normalized box geometry and the attempt/timing contracts. `Models/` stores selected source binaries and their contracts separately from app UI code.

The first executable feature slice supports four tabs: Home, Recognition, Fish Guide and My Catches. The manual catch path persists the selected local `species_key`, optional server `species_id`, date, optional measurements, location, story and photo SHA. Photo bytes remain in the app's Application Support container. A local save is reported as successful only after SwiftData saves and a readback confirms the record fields.

The fish guide requests the published backend catalog and detail endpoints and falls back to the 15 model classes when networking fails. Catch detail supports per-record registration/login and sync. It keeps the bearer token in Keychain, asks the user to map the manual local fish to a published server fish, and only uploads after an explicit tap. It uses `client_record_id` for retry lookup, then verifies the returned catch and a second server read before adding the server catch ID locally. Network code currently lives in the feature targets; the live backend flow still needs device verification.

## Recognition boundary

The copied detector and classifier binaries are included in the app bundle. `ONNXFishDetector` runs the detector with ONNX Runtime Objective-C 1.29.0; `TFLiteFishClassifier` runs the crop classifier with TensorFlowLiteSwift 2.17.0. Both verify the model SHA before creating their native session and check runtime tensor names, shapes, and dtypes. The detector uses the source Android Pillow-compatible 22-bit RGB resampler, BGR NCHW input, top-left letterbox, decoder, NMS, quality gate, and bounded orientation retry. The classifier applies detector-expanded crop geometry, a centered 224 RGB letterbox, ImageNet normalization, and class-order validation.

The domain includes the source DET_FISH output-row decoder, inverse letterbox mapping, confidence calculation, NMS, and the Android orientation retry policy with coordinate restoration. A quality gate only permits classification for one strong, sufficiently large fish whose box stays inside the configured edge margin. Multiple, weak, incomplete and small-fish statuses remain explicit. DEBUG builds expose an explicitly experimental model preview. Release recognition and catch persistence do not consume the preview because runtime tensor parity has not been measured. ImageIO downsamples photos larger than 16 MP to a 4096-pixel longest edge; classifier scaling uses Core Graphics filtering, so those inputs still need direct Android comparison.

## Remaining native components

- `YujianSegmentation` for Vision seed-box requests, mask restoration and mask quality gates.
- `YujianRenderer` for a Metal render pipeline and one FishPath geometry source.
- `YujianDiagnostics` as a reusable diagnostics module. The current app has a photo-free JSONL recorder wired into DEBUG model preview and photo-backed manual catch save/readback; it is not yet a reusable package or wired into a production recognition result flow.

These packages are not created as empty directories. Implement them when their API contracts and Apple SDK verification are ready.
