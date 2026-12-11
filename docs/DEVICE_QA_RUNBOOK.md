# iPhone device QA runbook

**Current status:** `DEVICE_QA_PENDING_USER`. No physical iPhone run or user evidence is recorded yet. Simulator results do not count as device acceptance.

This runbook covers the app that currently exists: Home, Recognition, Fish Guide, local manual catch entry, catch archive/detail, and the explicitly initiated account sync flow. Release recognition remains gated. The DEBUG model preview is experimental and must not be reported as production recognition.

## Record the build under test

Before testing, record:

- iPhone model and iOS version.
- App commit SHA, build configuration (`Debug` or `Release`), and bundle version.
- Xcode version and signing Team ID (record the ID only; never attach signing credentials).
- Whether the run used camera capture, PhotosPicker, or both.
- Network state and account/sync steps, if any.

Use a development-signed build installed from Xcode. The simulator `.xcresult` is not an installable device build, and this repository does not currently provide a signed IPA.

## Smoke and persistence checklist

1. Launch the app and confirm the Home screen renders. Visit all four tabs: 首页, 识鱼, 鱼鉴, and 鱼获.
2. In 识鱼, open PhotosPicker, select a photo, cancel a selection, then select another photo. Confirm the latest selection appears and the screen stays responsive.
3. If camera permission is available, capture a photo. Also check the denied-permission path and confirm the app offers PhotosPicker without crashing.
4. From a selected photo, choose **手动记录这条鱼**. Enter a fish, time, and optional length, weight, location, and story. Save, open 鱼获, and verify the row and detail retain the selected fields and photo after leaving and reopening the screen.
5. Relaunch the app and confirm the saved local catch still appears. Search for it, open its detail, then test deletion and its confirmation prompt with a disposable record.
6. Add a manual catch directly from 鱼获, without a photo. Confirm it saves and reads back as a manual entry.
7. If explicitly authorized and a test account is available, use **同步** on a disposable record. Confirm the app performs login/registration only with that account, requires the user's sync action, maps the fish to a server fish ID, and shows server readback. Do not put passwords, tokens, or personal catch photos in the evidence bundle or repository. Skip this step if the backend is unavailable or no test account was provided.
8. Force-quit and relaunch. Record any lost fields, duplicate rows, incorrect photo links, or stale server state.

## Experimental model preview

In a DEBUG build, the Recognition screen may expose **运行本地检测与分类模型**. Use only consented test photos. Record this as a model smoke check, not a product recognition pass: Android tensor/output parity, production quality, and iPhone acceptance have not been established. Do not use its predictions to create or sync a catch.

Capture any failure with the photo source, step, expected behavior, observed behavior, device, OS, build SHA, and timestamp. Keep test photos private and outside Git.

## Timing evidence

The app writes privacy-safe timing events to:

```text
Library/Application Support/Yujian/Diagnostics/recognition-timing.jsonl
```

For a development-signed app, download its container from Xcode **Window → Devices and Simulators → Installed Apps → Download Container**, then inspect `AppData/Library/Application Support/Yujian/Diagnostics/recognition-timing.jsonl`. The log contains image hashes and opaque IDs, but no photo bytes, account credentials, or localized errors. Keep the file private and redact identifiers before sharing it outside the project team.

If collecting performance evidence, use Instruments on the named iPhone and record cold and warm model runs, per-stage P50/P95, result first frame, catch save/readback, peak resident memory, and at least ten continuous recognition cycles. Do not invent budgets or mark performance PASS without those measurements.

## Evidence package and acceptance status

Return a private evidence package containing the build/device details above, a completed checklist, relevant screen recordings or screenshots, test outcomes, and any approved timing log. Keep photos, credentials, signing files, and private QA evidence out of the public repository. Summarize results in a report and identify each item as pass, fail, skipped, or blocked.

Keep the project status at `DEVICE_QA_PENDING_USER` until the user has run the app on a real iPhone and reviewed the evidence. A device smoke run alone does not establish Vision mask quality, Metal parity, production recognition quality, or TestFlight delivery.
