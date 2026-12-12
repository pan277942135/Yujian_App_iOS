# Recognition Result Business Closure

## Implemented in the candidate path

- Admission is closed in the normal app configuration; a controlled build or explicit candidate launch argument starts recognition automatically after photo preparation.
- The selected photo, attempt ID, model identities, detector BBOX, classifier output, Result, save, and readback share the same attempt.
- A single-fish quality gate must pass before classification. Top-K is sorted by confidence, not class index.
- The model prediction and user-confirmed fish species are stored separately. The user can edit species, catch time, length, weight, location, and story.
- Catch records include the photo SHA. Re-saving the same recognition attempt is guarded by its deterministic client record ID.
- Result and catch saving do not depend on an Apple Vision mask. No BBOX is presented as a fish contour.

## Automated acceptance

The UI test uses a licensed positive smoke photo, verifies the real model result and tensor contract, corrects species, edits catch fields, saves/readbacks, tries a duplicate save, reopens the same catch after relaunch, and exports an Evidence ZIP.

The relevant XCUITest has been pushed. Its build and execution result remains pending run 48905851254.
