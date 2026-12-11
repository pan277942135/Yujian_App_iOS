# Recognition performance and timing

Every event must carry session ID, attempt ID, image ID, photo SHA-256, model version, stage, start and end time, duration, status and failure reason. The stage names are defined in `Packages/YujianDomain/Sources/YujianDomain/RecognitionRuntime.swift` and include image selection/decode/orientation, detector and classifier preprocessing/inference, BBOX gate, Vision segmentation, mask restoration/quality, FishPath build/render, result first frame/form readiness, catch save and readback.

`RecognitionTimingRecord` validates the hash, identity, time interval and status/reason pairing. `RecognitionTimingRecorder` appends one JSON object per line under actor isolation. Status values are `SUCCESS`, `FAILURE`, `CANCELLED` and `SKIPPED`; non-success events use a stable reason code. Do not write localized errors, file paths, locations, image bytes or other user content to this log. The recorder is implemented but not yet wired into the app's photo or catch flows.

Run detector and Vision after the same valid BBOX is available. Classification and segmentation may proceed independently. Render the result after classification without waiting for a mask. Reject late updates with a stale attempt ID and cancel work when its screen/session is dismissed.

Do not set device performance budgets until measurements exist on a named iPhone. Record cold start, warm inference, per-stage P50/P95, result first frame, catch persistence, peak resident memory and at least ten continuous recognition cycles. This Linux setup has no iPhone measurements.
