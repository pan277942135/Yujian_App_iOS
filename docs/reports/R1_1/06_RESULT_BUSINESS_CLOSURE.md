# Recognition Result Business Closure

## Implemented in the controlled candidate path

- Recognition admission stays closed in the normal app configuration; a controlled build or explicit candidate launch argument starts recognition after photo preparation.
- Photo, attempt ID, model identities, detector BBOX, classifier output, Result, save, and readback share one attempt.
- The classifier gate allows the Android warning paths for weak detections and edge-touching fish, blocks no-fish/multiple-fish/too-small inputs, and never auto-picks a multi-fish candidate. Top-K is sorted by confidence, not class index.
- Model prediction and user-confirmed species are stored separately. The candidate can edit species, catch time, length, weight, location, and story.
- Catch records include the photo SHA. A deterministic client record ID prevents the same attempt from being saved twice.
- Result and save do not depend on an Apple Vision mask. No BBOX is shown as a fish contour.

## Automated acceptance

The L2 Simulator run [150513067173](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48937134712/job/150513067173) passed all five XCUITests. The licensed smoke photo ran through real ONNX/TFLite models. The candidate view presented the prediction; the test corrected the species, changed catch fields, saved and read back the record, rejected a duplicate save, relaunched, and read the catch again.

The model prediction (`yellow_catfish`) remained distinct from the user's confirmed species (`bighead_carp`). The same photo SHA was stored and read back. Evidence ZIP validation passed with the original image omitted. The strict L2 run then failed at the frozen model-reference parity gate, so this candidate flow is tested but not admitted for public production recognition.

The follow-up Xcode 16 run [48951955515](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48951955515) and Xcode 27 run [48952041649](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48952041649) both passed the five-test UI suite. In the latest Xcode 16 evidence, the saved species readback is `bighead_carp`; this confirms the keyboard-focus fix did not regress correction/save/readback.
