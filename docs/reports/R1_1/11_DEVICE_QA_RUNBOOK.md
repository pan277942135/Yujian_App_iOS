# Device QA Runbook

1. Install the eventual signed candidate on an iPhone running an OS that supports the Vision SeedBox request. The simulator .app artifact is not installable on iPhone.
2. Choose an authorized fish photo and start recognition in a controlled candidate build. Confirm the result photo SHA, detector BBOX quality, 15 classifier logits, Top-K ordering, and candidate status.
3. Correct the species and enter time, length, weight, location, and story. Save; confirm the catch list and detail retain the final species, original prediction, photo, and entered fields after relaunch.
4. Try a repeated save from the same recognition attempt and confirm the catch is not duplicated.
5. If the iOS 27 Vision model asset is available, execute Fast, Balanced, and Accurate using that same attempt's detector box. Record asset status/download separately from warm inference, mask dimensions, coverage, memory, and latency. Do not draw the BBOX as a mask.
6. Export Evidence from the app. Review the manifest and confirm the original image and location/story text are absent before sharing it.
7. Review screenshots, candidate result, catch detail, and Vision overlay on the physical device. This remains the user's acceptance.

## TestFlight

Not produced in R1.1. Signing credentials and a user-approved release process are separate requirements; no IPA or TestFlight link is claimed.
