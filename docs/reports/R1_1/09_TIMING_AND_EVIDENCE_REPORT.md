# Timing and Evidence Report

## Instrumentation and privacy boundary

- Recognition stages pair wall-clock timestamps with `ProcessInfo.systemUptime`; duration uses the monotonic delta.
- Records include session/attempt/image IDs, photo SHA, source SHA, model IDs/SHAs, Runtime version, status, and stable failure code.
- App-process physical footprint is sampled around photo readiness, detector/classifier execution, Result, form, and catch readback.
- `RESULT_VIEW_APPEAR` records view appearance, not a rendered frame.
- The user-operated Evidence ZIP excludes the original photo, photo tensor, location text, story text, and credentials by default.
- The ZIP contains attempt timing, detector outputs, tensor hashes/shapes, all 15 TFLite logits and Top-K, BBOX gate, mask-not-run status, build/environment identity, memory samples, and catch readback.
- Linux validation checks inventory, hashes/CRC, attempt identity, required stages, no image content, classifier output, and confirmed catch readback.

## Simulator evidence

Job [150513067173](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48937134712/job/150513067173), source `82d122a`, exported and validated an app-created ZIP for the tested recognition attempt.

- Validator: `valid=true`; 34 timing records, 12 memory samples, 15 classifier logits, and one detector result.
- The attempt, image, photo SHA, model IDs/SHAs, Runtime version, and source SHA are bound in the evidence.
- Original photo, photo tensor, location text, story text, and credentials are absent.
- The saved species readback is distinct from the model prediction. The validator passed after export.
- The comparison report is separate: valid evidence packaging does not convert the parity failure into a pass.

The Simulator run is not physical-device memory, thermal, or rendering evidence. See [13_EVIDENCE_INDEX.md](13_EVIDENCE_INDEX.md) for source and job links.

## Latest R1.1 reruns

- Xcode 16 run [48951955515](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48951955515) passed the five UI tests and Evidence ZIP validation: 34 timing records, 12 memory samples, 15 classifier logits, one detector result, and confirmed saved-species readback `bighead_carp`. The ZIP omitted the original photo. The job then failed only at the frozen parity gate.
- Xcode 27 run [48952041649](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48952041649) passed the UI suite and both validators. Its Evidence ZIP had 37 timing records, 23 memory samples, 15 logits, one detection, and no original photo. The separate POC JSON was valid and records three failed quality requests with no mask; these timings are simulator-only.
