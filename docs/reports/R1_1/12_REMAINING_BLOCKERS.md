# Remaining Blockers

Overall state: `R1_1_PARTIAL_WITH_EXPLICIT_BLOCKERS`.

1. **P0 / warm-run budget:** The original three warm samples took 15m31s, 17m55s, and 16m26s, all over budget. The new exact-source acceptance [48952041892](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48952041892) validates commit `99a5c44`'s test-binary fallback. All three warm samples passed in 15m30s, 16m57s, and 13m47s. The median was 15m30s and the maximum 16m57s, exceeding the 10m P50 and 15m P95 budgets. Do not claim target attainment.
2. **P2 / model-reference parity:** iOS detector/classifier inputs and outputs exceed frozen numeric thresholds; ordered Top 3 differs. The same-photo crop sizes are 960×539 for Python and 960×542 for iOS. Same-tensor Runtime controls agree within floating-point noise, but end-to-end preprocessing and crop parity remains unresolved. No threshold was relaxed.
3. **Android/iOS Runtime parity:** No Android Runtime outputs for the same licensed photo exist. Android CI skipped emulator/runtime jobs. Android's multi-fish and incomplete-fish eligibility also conflicts with the single-fish no-auto-pick rule.
4. **P4 / P5 Vision:** Xcode 27 run [48952041649](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48952041649) passes SDK/dependency checks, app/POC compilation, all 22 domain tests, all five UI tests, Evidence ZIP validation, and POC JSON validation. The POC confirms asset status `notReady` after `DOWNLOAD_COMPLETED`; Fast, Balanced, and Accurate all returned `VisionError`, with zero masks. The iOS 27 Simulator therefore does not establish a working mask path; physical-device behavior remains untested.
5. **Mask acceptance dataset:** The reviewed 45-photo / 15-class Ground Truth mask set is not available. No mask-quality pass can be claimed without it.
6. **Physical iPhone QA:** Camera flow, final rendering, device memory/thermal behavior, Vision model availability, and visual approval remain user-owned as specified.

The real-photo iOS recognition and candidate Result/save/readback path pass on Simulator for the licensed positive fixture. These results do not resolve the remaining gates. TestFlight signing and distribution are separate from R1.1 acceptance; no IPA or TestFlight link is claimed.
