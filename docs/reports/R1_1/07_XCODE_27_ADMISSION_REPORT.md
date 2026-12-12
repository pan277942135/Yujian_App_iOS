# Xcode 27 Admission Report

**Status:** `XCODE_27_APP_BUILD_PASS`; `HEADLESS_SIMULATOR_BOOT_PASS`; `VISION_POC_OUTPUT_NOT_VALIDATED`.

## Toolchain and dependency checks

The official `xcode-27` runner passed the Xcode 27, Swift 6.4, iPhoneOS 27, and Simulator SDK 27 checks. It recorded the available Simulator runtimes and selected an iPhone runtime. The ONNX Runtime 1.29.0 cache was verified for this exact toolchain without a cold rebuild.

The generated local ONNX Runtime podspec checksums passed the lock validator; every other dependency graph/version/hash matched `Podfile.lock.template`. The Xcode 27-specific adjustment raised only generated Pods deployment settings below the app's iOS 17 minimum. The app deployment target is unchanged.

## Vision compile and Simulator status

Run [48937180908](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48937180908), source `82d122a`, passed SDK, Runtime cache, lock, and deployment checks, then found Xcode 27 Vision API mismatches. Source commit `03bd64f` adapted the isolated POC to `CVReadOnlyPixelBuffer`, `withUnsafeBuffer`, and `NormalizedRect.origin`.

The exact `03bd64f` run [48938289206](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48938289206) built the full app successfully with Xcode 27. It selected an iPhone 18 Pro on iOS 27.0, then failed because `open -a Simulator` could not resolve the app by name. Commit `55492c4` tried the selected-Xcode app path, but run [48939706110](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48939706110) proved `Simulator.app` is absent there too. Commit `1e84be8` falls back to booted-device `simctl`. Run [48941921969](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48941921969) confirms headless boot, app launch, and UI execution. The POC summary reported `asset=notReady/DOWNLOAD_COMPLETED/notReady` and `REQUEST_FAILED` for all three quality modes. Commit `4f488c0` made the summary selector use its visible label; run [48944194770](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48944194770) later failed at species correction before POC evidence export. Commit `7a7b47e` made species selection dynamic; its first test build had stale references to the prior local variable. Commit `00c677c` fixes those references. Xcode 27 run [48948348635](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48948348635) compiled the app/POC and passed four of five UI tests; the recognition/save test failed because a tap on `catch-length` did not produce keyboard focus. The screen showed the Fast, Balanced, and Accurate mode summaries, but the script stopped before copying the POC JSON. Commit `99a5c44` adds focus-aware waits and a coordinate retry, and exports `.xcresult` attachments/POC JSON even after a failing `xcodebuild test`; this awaits CI validation.

## Admission boundary

Xcode 27 toolchain checks and full app compilation are proven on source `03bd64f`; headless simulator execution is proven on `1e84be8`. The Vision requests returned failures without a mask, and their JSON evidence was not archived. The corrected summary and species selectors have been exercised on `00c677c`; the keyboard and artifact-export fixes in `99a5c44` await CI validation. The `xcode-27` runner is the official standard runner, not a larger machine. The compile-gated POC remains isolated from Xcode 16 and from production recognition.
