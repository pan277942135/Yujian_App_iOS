# Timing and Evidence Report

## Implemented

- RecognitionTimepoint pairs wall-clock timestamps with ProcessInfo.systemUptime; stage durations use the monotonic delta.
- Timing records carry session, attempt, image, photo SHA, source SHA, detector/classifier model IDs and SHAs, runtime version, status, and a stable failure code.
- App-process physical footprint is sampled with TASK_VM_INFO around photo readiness, detector/classifier execution, Result, form, and catch readback.
- Result view appearance is recorded as RESULT_VIEW_APPEAR; it is not reported as a rendered frame.
- The app presents a user-operated ZIP exporter. The default ZIP excludes the original photo, photo tensor, location text, story text, and credentials.
- The ZIP contains the selected attempt's Timing JSONL, complete ONNX output values, model tensor hashes/shapes, full 15 TFLite logits and Top-K, BBOX gate, mask-not-run status, build/environment identity, memory samples, and catch readback.
- The Linux ZIP validator checks file inventory, SHA/CRC, attempt identity, required event stages, no image content, the 15-logit output, and confirmed catch readback.

App-level export and Simulator-created ZIP validation are pending the XCUITest run.
