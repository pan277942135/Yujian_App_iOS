# R1.1 Acceptance Summary

**Task:** YUJIAN_IOS_NATIVE_MIGRATION_GOAL_V1_0_R1_1
**Status:** IN_PROGRESS — the cold Runtime build passed and the legacy cache was rekeyed successfully. Two Simulator attempts stopped before Simulator boot; the actor-isolation fix and corrected CocoaPods checksum still need macOS validation.
**Public main commit:** d9b8670dea312cae2d43765785b4c5b35dd75062

## Gate state after two macOS attempts

| Gates | Status | Evidence |
|---|---|---|
| G01 product build | PENDING | Run 48905851254 failed Swift 6 actor isolation. Run 48917456960 confirmed cache rekey, then failed CocoaPods deployment because the checked-in ObjC spec checksum was stale; both fixes need a new run. |
| G02 Runtime cache | PARTIAL | Cold manifest verification/save passed in 79m19s; run 48917456960 verified and rekeyed the legacy cache in about 0.4s. Corrected template fingerprint is pending. |
| G03 three warm runs | PENDING | Dispatch after the initial cache has been saved. |
| G04 simulator app | PENDING | The first run failed app compilation; the second stopped at CocoaPods deployment. Neither booted Simulator. |
| G05/G06 real ONNX/TFLite on iOS | PENDING | The UI integration test runs both app runtimes; no Simulator evidence exists yet. Python reference inference passed. |
| G07 single fish gate | PARTIAL | Python reference and Swift domain contracts cover a positive and synthetic multi-fish case. No licensed real multi-fish negative is available. |
| G08 input/output tensors | PARTIAL | Python report contains raw detector output, input tensors, hashes and 15 logits; iOS tensor and output comparison awaits Simulator evidence. |
| G09 Top-K | PARTIAL | Confidence-order domain tests passed in the first run; the UI result path has not compiled or run. |
| G10–G15 Result, persistence, mask independence, timing, Evidence ZIP | PENDING | App path and end-to-end XCUITest are present; test artifacts are pending. |
| G16/G17 Xcode 27 and SeedBox compile | PENDING | Dispatch the official xcode-27 workflow after stable Xcode CI. |
| G18 three Vision modes | BLOCKED | Runtime availability and model assets have not been verified on a compatible Simulator; no mask is claimed. |
| G19 stable Xcode regression | PENDING | Runs 48905851254 and 48917456960 exposed sequential blockers before Simulator launch; corrected candidate is pending. |
| G20 source/CI/artifact identity | PARTIAL | Both failure artifacts are tied to public SHAs d9b8670 and 87b20bc; current lockfile fix has not run yet. |

R1.1 is not complete until every feasible gate has an observed run result. Android Runtime evidence and device-only Vision/iPhone checks remain separate gates.
