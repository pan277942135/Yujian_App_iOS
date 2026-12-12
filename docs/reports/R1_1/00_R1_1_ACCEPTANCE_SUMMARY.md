# R1.1 Acceptance Summary

**Task:** YUJIAN_IOS_NATIVE_MIGRATION_GOAL_V1_0_R1_1
**Status:** IN_PROGRESS — the cold Runtime build and current-cache rekey passed. Three Simulator attempts stopped before Simulator boot; the CocoaPods lock now passes, and a second Swift 6 actor fix needs validation.
**Public main commit:** f4198c4f09f35e90746bf29558d41b39897b93ca

## Gate state after three macOS attempts

| Gates | Status | Evidence |
|---|---|---|
| G01 product build | PENDING | Run 48917998372 passed CocoaPods deployment and reached app compilation, then failed on a non-Sendable `[String: Any]` actor crossing. The local string-only MainActor read needs validation. |
| G02 Runtime cache | PASS | Cold manifest verification/save passed in 79m19s; runs 48917456960 and 48917998372 verified the 84-file legacy cache and rekeyed it in about 0.4s. The current lock-template fingerprint is saved. |
| G03 three warm runs | PENDING | Dispatch after the initial cache has been saved. |
| G04 simulator app | PENDING | All three attempts stopped before Simulator boot; the latest reached app compile. |
| G05/G06 real ONNX/TFLite on iOS | PENDING | The UI integration test runs both app runtimes; no Simulator evidence exists yet. Python reference inference passed. |
| G07 single fish gate | PARTIAL | Python reference and Swift domain contracts cover a positive and synthetic multi-fish case. No licensed real multi-fish negative is available. |
| G08 input/output tensors | PARTIAL | Python report contains raw detector output, input tensors, hashes and 15 logits; iOS tensor and output comparison awaits Simulator evidence. |
| G09 Top-K | PARTIAL | Confidence-order domain tests passed in the first run; the UI result path has not compiled or run. |
| G10–G15 Result, persistence, mask independence, timing, Evidence ZIP | PENDING | App path and end-to-end XCUITest are present; test artifacts are pending. |
| G16/G17 Xcode 27 and SeedBox compile | PENDING | Dispatch the official xcode-27 workflow after stable Xcode CI. |
| G18 three Vision modes | BLOCKED | Runtime availability and model assets have not been verified on a compatible Simulator; no mask is claimed. |
| G19 stable Xcode regression | PENDING | Runs 48905851254, 48917456960 and 48917998372 exposed sequential blockers before Simulator launch; local compile follow-up is pending. |
| G20 source/CI/artifact identity | PARTIAL | Failure artifacts are tied to public SHAs d9b8670, 87b20bc and f4198c4; the latest local compile fix has not run yet. |

R1.1 is not complete until every feasible gate has an observed run result. Android Runtime evidence and device-only Vision/iPhone checks remain separate gates.
