# Repository instructions

## Product scope

- This repository is an independent native iOS application. Do not import Android build files, Kotlin, Compose, Activities, or Android history.
- Keep Android and backend sources read-only. Record their exact `main` commit SHAs in `docs/SOURCE_LOCK.md` and refresh the audit when their source revision changes.
- Work in the existing checkout. Do not create a Git worktree unless the user asks for one.
- Use the frozen product contracts in `docs/` and the assets in `Models/`. Preserve model class order, preprocessing, tensor shapes, quality statuses, photo/session/attempt identity, and local catch readback.

## Recognition integrity

- Never produce a fish label from a placeholder, fixed image, or manual species selection and present it as model inference.
- Never use a detector bounding box as a fish contour or an invented mask as Vision output.
- Keep `species_id` independent from classifier class indices.
- A recognized result can be shown before segmentation completes. A missing or rejected mask must not block the result.
- Model weights, user photos, authentication tokens, and build signing files must not be logged or placed in source-control artifacts.

## Engineering

- Swift 6, SwiftUI, and iOS 17 minimum deployment target.
- Run domain package tests, model contract and SHA validation, macOS `xcodebuild build`, and the relevant simulator tests before reporting those checks as passed.
- Linux cannot validate Apple SDK compilation. Report its Xcode and simulator checks as unrun until a macOS runner completes them.
- Keep real user images out of fixtures. Tests use generated geometry and contract data only.
- Keep project assets selected and documented. Do not copy Android asset directories wholesale.

## Delivery status

Use only `NOT_STARTED`, `IN_PROGRESS`, `PASS`, `PARTIAL`, `BLOCKED`, and `DEVICE_QA_PENDING_USER`. A source audit, local build, simulator run, iPhone acceptance, and TestFlight delivery are separate evidence.
