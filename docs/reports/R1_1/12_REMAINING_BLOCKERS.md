# Remaining Blockers

1. IOS_SIMULATOR_MODEL_RUN_PENDING: run 48917998372 passed the corrected CocoaPods lock but failed compilation because `[String: Any]` crossed from MainActor. The local fix now returns only Sendable device strings; a new macOS run must confirm it and complete real app inference, form, readback, and Evidence export.
2. ANDROID_IOS_RUNTIME_PARITY_PENDING: verified Android device-runtime tensors and outputs for the same licensed photo are not available. Latest Android source also allows classification of multiple/incomplete fish, conflicting with R1.1's no-auto-pick rule; keep this policy mismatch explicit.
3. VISION_RUNTIME_PENDING: Xcode 27 compilation and Simulator asset/model availability have not been observed. If Simulator cannot execute SeedBox, a compatible iPhone is required.
4. VISION_QUALITY_DATASET_PENDING: there is no reviewed 45-photo/15-class Ground Truth mask dataset.
5. DEVICE_QA_PENDING_USER: real iPhone rendering, camera flow, memory, thermal behavior, and visual acceptance require the user's device.
6. TestFlight signing and distribution were not requested as a R1.1 completion gate and remain separate.

Do not mark these pending items as PASS based on the Python reference, source inspection, or documentation.
