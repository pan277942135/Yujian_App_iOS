#!/usr/bin/env bash
# Run after the ordinary group has generated its project and installed Pods.
set -euo pipefail
out="$1"
derived="$2"
mkdir -p "$out"
grep -Fx "$GITHUB_SHA project.yml" "$out/../ordinary/decoder-group.txt"
read -r type runtime < <(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["deviceTypeIdentifier"]+" "+r for r,ds in json.load(sys.stdin)["devices"].items() for d in ds if d["name"].startswith("iPhone") and d["isAvailable"]))')
device="$(xcrun simctl create "ReleaseAdmission-$GITHUB_RUN_ID" "$type" "$runtime")"
trap 'xcrun simctl delete "$device" || true' EXIT
xcodebuild -workspace YujianApp.xcworkspace -scheme YujianReleaseAdmission \
  -configuration Release -destination "platform=iOS Simulator,id=$device" \
  -derivedDataPath "$derived" -resultBundlePath "$out/Admission.xcresult" \
  -parallel-testing-enabled NO -only-testing:YujianAppUITests/AdmissionTests \
  YUJIAN_SOURCE_SHA="$GITHUB_SHA" CODE_SIGNING_ALLOWED=NO test | tee "$out/launch.log"
for method in testRecognitionClosedByDefault testReleaseRejectsCandidateArguments; do
  grep -E "Test Case .*AdmissionTests.*$method.* passed" "$out/launch.log"
done
# Xcode may shut its destination down when the test action finishes.
xcrun simctl bootstatus "$device" -b
app="$(xcrun simctl get_app_container "$device" com.yujian.ai.ios app)"
value="$(/usr/libexec/PlistBuddy -c 'Print :YUJIAN_RECOGNITION_CANDIDATE_ADMISSION' "$app/Info.plist")"
printf '%s Release admission=%s\n' "$GITHUB_SHA" "$value" | tee "$out/admission.txt"
test "$value" = NO
