# R1.2 V2 Evidence Index

All controlled image/tensor evidence comes from the licensed CC-BY-3.0 test fixture, SHA `9e8d67756076cd28d7c5ca76594aae75ee311cb6f2ff0965af554d2633afa3ee`. Diagnostic ZIPs contain no original photo, user image, credentials, location/story text, or Apple signing secrets.

## iOS build and Runtime

- iOS source `09c0f7104d550739defcaa451158d3fb5312ab30`, real model inference, E01–E08 reference, Result flow, 2 unit + 5 UI tests: Run [48994002942](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48994002942).
- D prime artifact: https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48999859087/artifacts/16628531529; warm-1: https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48999859087/artifacts/16629665048; warm-2: https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48999859087/artifacts/16629949049; warm-3: https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48999859087/artifacts/16631105587.
- Xcode 27.1 ARM64 iPhoneOS Release Device Build / unsigned Archive: Run [48993950951](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48993950951).
- Xcode 27.1 Vision SeedBox and Foreground Instance diagnostics: Run [48992125802](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48992125802).
- First exact-source Simulator cache prime and 3-warm-run baseline, candidate `94f8a15673f3eb773fb6fc1080357c2bb01e560b`: Run [48999859087](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48999859087). Its measured median was 606 sec and max 704 sec; all three runs passed tests/evidence, but median exceeded the budget by 6 sec.
- New Swift Domain build cache candidate `d07b23b158b0851d35b05454ece38c97bbe6f0f0`, exact-source prime + 3-warm-run: Run [49007612244](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49007612244); three warm runs passed with median 582 sec and max 682 sec. See `D_CI/WARM_RUN_ACCEPTANCE.md`.
- d07 warm-1 artifact [16631902920](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49007612244/artifacts/16631902920): 22 Domain + 2 unit + 5 UI tests and Evidence validation passed; Swift Domain, CocoaPods and Simulator DerivedData exact caches hit; `script_to_exit=682` seconds.
- d07 warm-2 artifact [16633062128](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49007612244/artifacts/16633062128): 22 Domain + 2 unit + 5 UI tests and Evidence validation passed; Swift Domain, CocoaPods and Simulator DerivedData exact caches hit; `script_to_exit=582` seconds.
- d07 warm-3 artifact [16634535577](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/49007612244/artifacts/16634535577): 22 Domain + 2 unit + 5 UI tests and Evidence validation passed; Swift Domain, CocoaPods and Simulator DerivedData exact caches hit; `script_to_exit=539` seconds.

## Android API 36 Runtime and parity

- Fixed diagnostic test source `468eaa74e669098408238fe4e5457cfcc454dae7`, API 36 x86_64 production model Runtime plus strict iOS reference comparison: Run [49002849611](https://github.com/pan277942135/Yujian_App_Aistudio/actions/runs/49002849611).
- Full Runtime tensors, same-input comparisons, manifests and emulator logs: [Run 490028 artifact](https://github.com/pan277942135/Yujian_App_Aistudio/actions/runs/49002849611/artifacts/16629204427). Android Runtime instrumentation succeeded; full strict parity failed E01/E02/E06/E08. See `A_RECOGNITION/ANDROID_IOS_RUNTIME_PARITY.md`.
- Prior Android Run [49000656648](https://github.com/pan277942135/Yujian_App_Aistudio/actions/runs/49000656648) exported production Runtime but did not compare because string instrumentation flag was parsed as a Bundle boolean. Run [49002849611](https://github.com/pan277942135/Yujian_App_Aistudio/actions/runs/49002849611) fixes the flag parsing and contains the complete comparator result.
- API 36 KVM preflight: Run [48989817861](https://github.com/pan277942135/Yujian_App_Aistudio/actions/runs/48989817861).

## Frozen model and archive identities

- Detector DET_FISH v0.3 SHA-256: `98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1`.
- Classifier MODEL_CROP_M1 v0.2 SHA-256: `29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18`.
- iOS Canonical RGB8 SHA-256: `d8829d55650d234d017145494fcc21f7c5d3986e243039f375df5707d3b80b11`.
- Unsigned iOS Archive SHA-256: `c3cfb51297fde227761ec703c25d5d19561ec75dc88acbd10178b16093580e36`; no signed IPA exists.
- E01 decode difference heatmap: `A_RECOGNITION/E01_decoder_difference_heatmap.png`.
