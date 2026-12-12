# R1.1 Acceptance Summary

**Task:** YUJIAN_IOS_NATIVE_MIGRATION_GOAL_V1_0_R1_1
**Status:** IN_PROGRESS — the cold Runtime cache build passed, while the first app build exposed a Swift actor-isolation compile error. The local fix and next macOS regression are pending.
**Public main commit:** d9b8670dea312cae2d43765785b4c5b35dd75062

## Gate state after the first macOS run

| Gates | Status | Evidence |
|---|---|---|
| G01 product build | PENDING | Run 48905851254 reached app compilation but failed on `UIDevice.current` actor isolation; local fix needs macOS validation. |
| G02 Runtime cache | PARTIAL | Cold cache build and manifest verification passed in 79m19s, then cache save succeeded; warm restore is pending. |
| G03 three warm runs | PENDING | Dispatch after the initial cache has been saved. |
| G04 simulator app | PENDING | App compilation failed before Simulator boot or UI tests. |
| G05/G06 real ONNX/TFLite on iOS | PENDING | The UI integration test runs both app runtimes; no Simulator evidence exists yet. Python reference inference passed. |
| G07 single fish gate | PARTIAL | Python reference and Swift domain contracts cover a positive and synthetic multi-fish case. No licensed real multi-fish negative is available. |
| G08 input/output tensors | PARTIAL | Python report contains raw detector output, input tensors, hashes and 15 logits; iOS tensor and output comparison awaits Simulator evidence. |
| G09 Top-K | PARTIAL | Confidence-order domain tests passed in the first run; the UI result path has not compiled or run. |
| G10–G15 Result, persistence, mask independence, timing, Evidence ZIP | PENDING | App path and end-to-end XCUITest are present; test artifacts are pending. |
| G16/G17 Xcode 27 and SeedBox compile | PENDING | Dispatch the official xcode-27 workflow after stable Xcode CI. |
| G18 three Vision modes | BLOCKED | Runtime availability and model assets have not been verified on a compatible Simulator; no mask is claimed. |
| G19 stable Xcode regression | PENDING | The first full CI run failed; rerun after the local fix. |
| G20 source/CI/artifact identity | PARTIAL | Run artifact is tied to public SHA d9b8670; the fixed candidate has not run yet. |

R1.1 is not complete until every feasible gate has an observed run result. Android Runtime evidence and device-only Vision/iPhone checks remain separate gates.
