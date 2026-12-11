# Recognition performance and timing

Every event must carry session ID, attempt ID, image ID, photo SHA-256, model version, stage, start and end time, duration, status and failure reason. The stage names are defined in `Packages/YujianDomain/Sources/YujianDomain/RecognitionRuntime.swift` and include image selection/decode/orientation, detector and classifier preprocessing/inference, BBOX gate, Vision segmentation, mask restoration/quality, FishPath build/render, result first frame/form readiness, catch save and readback.

Run detector and Vision after the same valid BBOX is available. Classification and segmentation may proceed independently. Render the result after classification without waiting for a mask. Reject late updates with a stale attempt ID and cancel work when its screen/session is dismissed.

Do not set device performance budgets until measurements exist on a named iPhone. Record cold start, warm inference, per-stage P50/P95, result first frame, catch persistence, peak resident memory and at least ten continuous recognition cycles. This Linux setup has no iPhone measurements.
