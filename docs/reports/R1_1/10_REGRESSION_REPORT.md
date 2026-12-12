# Regression Report

## Verified on Linux Cloud

- Seven Python unit tests pass: four runtime-cache manifest tests and three Evidence ZIP validation tests.
- Model byte SHA and model-contract validation pass.
- Python scripts compile; shell scripts pass bash -n; all workflow YAML files parse; git diff --check passes.
- The licensed fixture completed one actual Python ONNX + LiteRT smoke reference.

## macOS verification

The full L2 run for commit d9b8670dea312cae2d43765785b4c5b35dd75062 is running at [Actions run 48905851254](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48905851254). Swift Domain tests, iOS build, Simulator XCUITest, result bundle, screenshot attachments, .app, and Evidence ZIP validation are pending.

The previous known stable run was [48794223909](https://github.com/pan277942135/Yujian_App_iOS/actions/runs/48794223909).
