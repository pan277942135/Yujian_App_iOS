# iOS architecture

## Current targets

`YujianApp` owns native navigation, camera/photo selection, SwiftData persistence and presentation. `Packages/YujianDomain` owns stable fish IDs, model-index mapping, recognition status values, normalized box geometry and the attempt/timing contracts. `Models/` stores selected source binaries and their contracts separately from app UI code.

The first executable feature slice supports four tabs: Home, Recognition, Fish Guide and My Catches. The manual catch path persists the selected local `species_key`, optional server `species_id`, date, optional measurements, location, story and photo SHA. Photo bytes remain in the app's Application Support container. A local save is reported as successful only after SwiftData saves and a readback confirms the record fields.

The fish guide requests the published backend catalog and detail endpoints and falls back to the 15 model classes when networking fails. Catch detail supports per-record registration/login and sync. It keeps the bearer token in Keychain, asks the user to map the manual local fish to a published server fish, and only uploads after an explicit tap. It uses `client_record_id` for retry lookup, then verifies the returned catch and a second server read before adding the server catch ID locally. Network code currently lives in the feature targets; the live backend flow still needs device verification.

## Recognition boundary

The copied model binaries are not currently included in the app bundle or executed. Runtime adapters must implement `FishDetectorProtocol`, `FishClassifierProtocol` and `FishSegmenterProtocol`. Their first implementations need measured parity against the locked Android outputs before the capture screen can enable recognition.

The domain includes the source DET_FISH output-row decoder, inverse letterbox mapping, confidence calculation, NMS, and the Android orientation retry policy with coordinate restoration. A quality gate only permits classification for one strong, sufficiently large fish whose box stays inside the configured edge margin. Multiple, weak, incomplete and small-fish statuses remain explicit. ONNX/TFLite runtime adapters, image preprocessing and a UI result path are not wired yet; the current UI cannot mistake manual species entry for a model prediction.

## Planned native packages

- `YujianRecognition` for image normalization, ONNX Runtime detection, TFLite classification and source/model parity.
- `YujianSegmentation` for Vision seed-box requests, mask restoration and mask quality gates.
- `YujianRenderer` for a Metal render pipeline and one FishPath geometry source.
- `YujianDiagnostics` for session-correlated JSONL timing and privacy-safe error reporting.

These packages are not created as empty directories. Implement them when their API contracts and Apple SDK verification are ready.
