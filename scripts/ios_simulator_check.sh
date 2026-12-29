#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
artifact_directory="${1:-$repo_root/artifacts}"
derived_data_directory="${2:-${RUNNER_TEMP:-/tmp}/yujian-ios-derived-data}"
source_sha="${GITHUB_SHA:-$(git -C "$repo_root" rev-parse HEAD)}"
mkdir -p "$artifact_directory"
cd "$repo_root"

xcodebuild -version | tee "$artifact_directory/xcode-version.txt"
swift --version | tee "$artifact_directory/swift-version.txt"
xcrun --sdk iphonesimulator --show-sdk-version | tee "$artifact_directory/ios-simulator-sdk-version.txt"

case "${YUJIAN_DECODER_GROUP:-controlled}" in
  controlled)
    bash "$repo_root/scripts/prepare_libjpeg_turbo_ios.sh" "$artifact_directory"
    spec=project-parity.yml ;;
  ordinary) spec=project.yml ;;
  *) echo "Unknown decoder group" >&2; exit 2 ;;
esac
printf '%s %s\n' "$source_sha" "$spec" | tee "$artifact_directory/decoder-group.txt"
xcodegen generate --spec "$repo_root/$spec"
runtime_pods_directory="${YUJIAN_ORT_PODS_DIR:-${TMPDIR:-/tmp}/yujian-onnxruntime-pods-1.29.0}"
if [[ -f "$runtime_pods_directory/onnxruntime-c/onnxruntime-c.podspec" \
  && -f "$runtime_pods_directory/onnxruntime-objc/onnxruntime-objc.podspec" ]]; then
  # CocoaPods calculates local podspec checksums from the toolchain-built
  # framework spec. Refresh those two derived values, then enforce the frozen
  # versions, remote pod checksums and graph against the checked-in template.
  pod install --project-directory="$repo_root" \
    | tee "$artifact_directory/pod-install-local-spec-refresh.log"
  python3 scripts/validate_materialized_podfile_lock.py \
    --template "$repo_root/Podfile.lock.template" \
    --lockfile "$repo_root/Podfile.lock" \
    --runtime-directory "$runtime_pods_directory" \
    | tee "$artifact_directory/pod-lock-validation.json"
  pod install --deployment --project-directory="$repo_root" \
    | tee "$artifact_directory/pod-install.log"
else
  pod install --deployment --project-directory="$repo_root" \
    | tee "$artifact_directory/pod-install.log"
fi
simulator_sdk_major="$(xcrun --sdk iphonesimulator --show-sdk-version | cut -d. -f1)"
if [[ "$simulator_sdk_major" =~ ^[0-9]+$ && "$simulator_sdk_major" -ge 27 ]]; then
  python3 scripts/adjust_pods_deployment_target.py \
    --pods-project "$repo_root/Pods/Pods.xcodeproj/project.pbxproj" \
    --app-project-config "$repo_root/project.yml" \
    | tee "$artifact_directory/pods-deployment-target-adjustment.json"
fi
(
  cd "$repo_root"
  sha256sum -c Models/SHA256SUMS
  python3 scripts/validate_model_contracts.py
  python3 -m py_compile scripts/validate_recognition_evidence.py
  swift test --package-path Packages/YujianDomain
)

set -o pipefail
if [[ "${YUJIAN_SKIP_GENERIC_SIMULATOR_BUILD:-0}" == "1" ]]; then
  printf 'Generic Simulator build skipped; the selected-device xcodebuild test builds the app under test.\n' \
    | tee "$artifact_directory/ios-build.log"
else
  YUJIAN_SOURCE_SHA="$source_sha" xcodebuild \
    -workspace "$repo_root/YujianApp.xcworkspace" \
    -scheme YujianApp \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$derived_data_directory" \
    YUJIAN_SOURCE_SHA="$source_sha" \
    CODE_SIGNING_ALLOWED=NO \
    build | tee "$artifact_directory/ios-build.log"
fi

resolve_ui_test_binary() {
  local bundle_path="$1"
  local executable_name=""

  if [[ -f "$bundle_path/Info.plist" ]]; then
    executable_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$bundle_path/Info.plist" 2>/dev/null || true)"
  fi
  if [[ -z "$executable_name" ]]; then
    # Xcode 16's build-for-testing output may omit Info.plist from the .xctest
    # bundle. Its linked test binary uses the bundle's target name.
    executable_name="$(basename "${bundle_path%.xctest}")"
  fi

  if [[ -f "$bundle_path/$executable_name" ]]; then
    printf '%s\n' "$bundle_path/$executable_name"
  fi
}

device_id="$(xcrun simctl list devices available -j | python3 -c 'import json,os,re,sys; d=json.load(sys.stdin)["devices"]; required=os.environ.get("YUJIAN_REQUIRED_SIMULATOR_OS_MAJOR"); devices=((runtime,x) for runtime,group in d.items() for x in group if x["isAvailable"] and x["name"].startswith("iPhone") and (not required or (re.search(r"iOS-(\d+)",runtime) and re.search(r"iOS-(\d+)",runtime).group(1)==required))); item=next(devices,None); print(item[1]["udid"] if item else ""); sys.exit(0 if item else 1)')"
if [[ -z "$device_id" ]]; then
  required_major="${YUJIAN_REQUIRED_SIMULATOR_OS_MAJOR:-any}"
  printf 'No available iPhone Simulator matches the required iOS major version: %s\n' "$required_major" >&2
  exit 5
fi
if [[ "$spec" == project.yml && "${GITHUB_ACTIONS:-}" == true ]]; then
  # A separate Simulator container prevents B's evidence or saved catches from leaking into A.
  read -r type runtime < <(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["deviceTypeIdentifier"]+" "+r for r,ds in json.load(sys.stdin)["devices"].items() for d in ds if d["udid"]==sys.argv[1]))' "$device_id")
  device_id="$(xcrun simctl create "Yujian-ordinary-$GITHUB_RUN_ID" "$type" "$runtime")"
  trap 'xcrun simctl delete "$device_id" || true' EXIT
fi
printf '%s\n' "$device_id" > "$artifact_directory/simulator-device-id.txt"
simulator_details="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; target=sys.argv[1]; print(next(runtime + " · " + device["name"] for runtime,group in d.items() for device in group if device["udid"]==target))' "$device_id")"
printf '%s\n' "$simulator_details" > "$artifact_directory/simulator-device-runtime.txt"
xcrun simctl boot "$device_id" 2>/dev/null || true
simulator_app=""
for candidate_app in \
  "$(xcode-select -p)/Applications/Simulator.app" \
  "/Applications/Simulator.app"; do
  if [[ -d "$candidate_app" ]]; then
    simulator_app="$candidate_app"
    break
  fi
done
if [[ -n "$simulator_app" ]]; then
  printf '%s\n' "$simulator_app" > "$artifact_directory/simulator-app-path.txt"
  open -a "$simulator_app" --args -CurrentDeviceUDID "$device_id"
else
  printf 'Simulator.app is not installed at the standard Xcode paths; continuing with the booted device through simctl.\n' \
    | tee "$artifact_directory/simulator-app-path.txt"
fi
xcrun simctl bootstatus "$device_id" -b

rm -rf "$artifact_directory/YujianApp.xcresult"
test_bundle="$derived_data_directory/Build/Products/Debug-iphonesimulator/YujianAppUITests-Runner.app/PlugIns/YujianAppUITests.xctest"
test_binary="$(resolve_ui_test_binary "$test_bundle")"
cached_test_run="$(find "$derived_data_directory" -type f \
  -name '*.xctestrun' -print -quit 2>/dev/null || true)"
cached_app_path=""
for candidate_app in "$derived_data_directory/Build/Products/Debug-iphonesimulator"/*.app; do
  [[ -d "$candidate_app" ]] || continue
  candidate_bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$candidate_app/Info.plist" 2>/dev/null || true)"
  if [[ "$candidate_bundle_id" == "com.yujian.ai.ios" ]]; then
    cached_app_path="$candidate_app"
    break
  fi
done
cache_key_prefix="${YUJIAN_DERIVED_DATA_CACHE_KEY_PREFIX:-}"
cache_matched_key="${YUJIAN_DERIVED_DATA_CACHE_MATCHED_KEY:-}"
use_cached_test_products=0
if [[ -n "$cache_key_prefix" ]]; then
  cache_status="MISS_BUILD_TEST_PRODUCTS"
  cache_reason="No exact-source DerivedData cache matched; build-for-testing will create reusable Simulator test products."
else
  cache_status="CACHE_NOT_CONFIGURED_FULL_TEST"
  cache_reason="No DerivedData cache key was configured; run the standard full Simulator test build."
fi
if [[ -n "$cache_key_prefix" && "$cache_matched_key" == "$cache_key_prefix"* ]]; then
  if [[ -f "$cached_test_run" && -d "$cached_app_path" && -f "$test_binary" ]]; then
    use_cached_test_products=1
    cache_status="HIT_TEST_WITHOUT_BUILD"
    cache_reason="Exact-source cache key and Simulator app, UI test bundle, and xctestrun products validated."
  else
    cache_status="HIT_PRODUCTS_INCOMPLETE_REBUILD_TEST_PRODUCTS"
    cache_reason="The exact-source cache matched, but one or more required Simulator test products were missing; build-for-testing will regenerate them."
  fi
fi
python3 - "$artifact_directory/simulator-build-cache-status.json" "$source_sha" \
  "$cache_status" "$cache_reason" "$cache_key_prefix" "$cache_matched_key" \
  "$cached_test_run" <<'PY'
import json
import sys

path, source_sha, status, reason, expected_prefix, matched_key, xctestrun = sys.argv[1:]
payload = {
    "source_sha": source_sha,
    "status": status,
    "reason": reason,
    "exact_source_key_match": bool(expected_prefix and matched_key.startswith(expected_prefix)),
    "matched_key": matched_key or None,
    "xctestrun": xctestrun or None,
}
with open(path, "w", encoding="utf-8") as output:
    json.dump(payload, output, indent=2)
    output.write("\n")
PY

shared_test_arguments=(
  -workspace "$repo_root/YujianApp.xcworkspace"
  -scheme YujianApp
  -destination "platform=iOS Simulator,id=${device_id}"
  -derivedDataPath "$derived_data_directory"
  -parallel-testing-enabled NO
  -maximum-concurrent-test-simulator-destinations 1
  "YUJIAN_SOURCE_SHA=$source_sha"
  CODE_SIGNING_ALLOWED=NO
)
test_arguments=(
  "${shared_test_arguments[@]}"
  -resultBundlePath "$artifact_directory/YujianApp.xcresult"
)
run_ui_tests() {
  local operation="$1"
  YUJIAN_SOURCE_SHA="$source_sha" xcodebuild \
    "${test_arguments[@]}" \
    "$operation" | tee "$artifact_directory/ios-ui-tests.log"
}
ui_test_exit_code=0
if [[ "$use_cached_test_products" == "1" ]]; then
  if run_ui_tests test-without-building; then
    :
  else
    ui_test_exit_code=$?
  fi
elif [[ -n "$cache_key_prefix" ]]; then
  cache_status_before_build="$cache_status"
  YUJIAN_SOURCE_SHA="$source_sha" xcodebuild \
    "${shared_test_arguments[@]}" \
    build-for-testing | tee "$artifact_directory/ios-build.log"
  cached_test_run="$(find "$derived_data_directory" -type f \
    -name '*.xctestrun' -print -quit 2>/dev/null || true)"
  test_binary="$(resolve_ui_test_binary "$test_bundle")"
  cached_app_path=""
  for candidate_app in "$derived_data_directory/Build/Products/Debug-iphonesimulator"/*.app; do
    [[ -d "$candidate_app" ]] || continue
    candidate_bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$candidate_app/Info.plist" 2>/dev/null || true)"
    if [[ "$candidate_bundle_id" == "com.yujian.ai.ios" ]]; then
      cached_app_path="$candidate_app"
      break
    fi
  done
  if [[ -z "$cached_test_run" || ! -d "$cached_app_path" || ! -f "$test_binary" ]]; then
    printf 'Reusable Simulator product check: xctestrun=%s app=%s test_bundle=%s test_binary=%s\n' \
      "${cached_test_run:-missing}" "${cached_app_path:-missing}" \
      "$test_bundle" "$test_binary" >&2
    find "$derived_data_directory" -type f -name '*.xctestrun' -print >&2 2>/dev/null || true
    printf 'build-for-testing did not produce a complete reusable Simulator app, test bundle, and xctestrun file.\n' >&2
    exit 6
  fi
  if [[ "$cache_status_before_build" == "MISS_BUILD_TEST_PRODUCTS" ]]; then
    cache_status_after_build="BUILT_TEST_PRODUCTS_CACHE_PRIME"
    cache_reason_after_build="Cache miss; build-for-testing generated the Simulator app, UI test bundle, and xctestrun for exact-source cache reuse."
  else
    cache_status_after_build="REBUILT_TEST_PRODUCTS_FROM_INCOMPLETE_CACHE"
    cache_reason_after_build="The restored cache was incomplete; build-for-testing regenerated the Simulator app, UI test bundle, and xctestrun."
  fi
  python3 - "$artifact_directory/simulator-build-cache-status.json" \
    "$cache_status_after_build" "$cache_reason_after_build" \
    "$cached_test_run" "$cached_app_path" "$test_binary" <<'PY'
import json
import sys

path, status, reason, xctestrun, app, test_binary = sys.argv[1:]
with open(path, encoding="utf-8") as source:
    payload = json.load(source)
payload.update({
    "status": status,
    "reason": reason,
    "xctestrun": xctestrun,
    "simulator_app": app,
    "ui_test_executable": test_binary,
    "test_products_complete": True,
})
with open(path, "w", encoding="utf-8") as output:
    json.dump(payload, output, indent=2)
    output.write("\n")
PY
  if run_ui_tests test-without-building; then
    :
  else
    ui_test_exit_code=$?
  fi
else
  if run_ui_tests test; then
    :
  else
    ui_test_exit_code=$?
  fi
fi

if ! xcrun xcresulttool export attachments \
  --path "$artifact_directory/YujianApp.xcresult" \
  --output-path "$artifact_directory/screenshots" \
  > "$artifact_directory/xcresult-attachment-export.log" 2>&1
then
  printf 'xcresulttool could not export screenshots separately; the .xcresult still contains UI attachments.\n' \
    | tee -a "$artifact_directory/xcresult-attachment-export.log"
fi

app_container="$(xcrun simctl get_app_container "$device_id" com.yujian.ai.ios data)"
vision_poc_validation_exit_code=0
vision_poc_directory="$app_container/Documents/RecognitionEvidence/VisionSeedBoxPOC"
if [[ -d "$vision_poc_directory" ]]; then
  mkdir -p "$artifact_directory/vision-seedbox-poc"
  cp -R "$vision_poc_directory"/. "$artifact_directory/vision-seedbox-poc/"
else
  printf 'The app did not emit a Vision SeedBox POC result for this Simulator run.\n' \
    > "$artifact_directory/vision-seedbox-poc-not-run.txt"
fi
if [[ "${YUJIAN_EXPECT_VISION_POC:-0}" == "1" ]]; then
  if python3 scripts/validate_vision_seedbox_poc.py \
    --directory "$artifact_directory/vision-seedbox-poc" \
    --simulator-runtime-file "$artifact_directory/simulator-device-runtime.txt" \
    | tee "$artifact_directory/vision-seedbox-poc-validation.json"; then
    :
  else
    vision_poc_validation_exit_code=$?
  fi
fi
if [[ "$ui_test_exit_code" != "0" ]]; then
  exit "$ui_test_exit_code"
fi
if [[ "$vision_poc_validation_exit_code" != "0" ]]; then
  exit "$vision_poc_validation_exit_code"
fi

evidence_directory="$app_container/Documents/RecognitionEvidence"
evidence_file="$(find "$evidence_directory" -maxdepth 1 -type f -name 'recognition-evidence-*.zip' -print -quit 2>/dev/null || true)"
if [[ -z "$evidence_file" ]]; then
  printf 'The model-result UI test did not persist an Evidence ZIP in the Simulator app container.\n' >&2
  exit 4
fi
mkdir -p "$artifact_directory/evidence"
cp "$evidence_file" "$artifact_directory/evidence/recognition-evidence.zip"
python3 scripts/validate_recognition_evidence.py "$artifact_directory/evidence/recognition-evidence.zip" \
  | tee "$artifact_directory/evidence/evidence-validation.json"

validation_tensor_directory="$app_container/Documents/RecognitionEvidence/ValidationTensors"
attempt_id="$(RECOGNITION_EVIDENCE_ZIP="$artifact_directory/evidence/recognition-evidence.zip" python3 -c 'import json,os,zipfile; z=zipfile.ZipFile(os.environ["RECOGNITION_EVIDENCE_ZIP"]); print(json.loads(z.read("manifest.json"))["attempt_id"])')"
selected_orientation="$(RECOGNITION_EVIDENCE_ZIP="$artifact_directory/evidence/recognition-evidence.zip" python3 -c 'import json,os,zipfile; z=zipfile.ZipFile(os.environ["RECOGNITION_EVIDENCE_ZIP"]); print(json.loads(z.read("detector_summary.json"))["selected_orientation"])')"
tensor_attempt_directory="$validation_tensor_directory/$attempt_id"
mkdir -p "$artifact_directory/model-reference-tensors"
cp "$tensor_attempt_directory/detector-input-$selected_orientation.f32le" "$artifact_directory/model-reference-tensors/detector-input.f32le"
cp "$tensor_attempt_directory/classifier-input.f32le" "$artifact_directory/model-reference-tensors/classifier-input.f32le"
rm -f "$artifact_directory/model-reference-parity.json"
if python3 scripts/compare_model_reference.py \
  --reference "$repo_root/docs/reports/R1_1/04_python_model_reference_yellow_catfish.json" \
  --ios-evidence "$artifact_directory/evidence/recognition-evidence.zip" \
  --ios-tensors "$artifact_directory/model-reference-tensors" \
  --output "$artifact_directory/model-reference-parity.json" \
  | tee "$artifact_directory/model-reference-parity-console.json"
then
  :
else
  parity_exit_code=$?
  expected_parity_mismatch=""
  if [[ "$parity_exit_code" == "1" \
    && "${YUJIAN_ALLOW_MODEL_REFERENCE_PARITY_FAILURE:-0}" == "1" \
    && -f "$artifact_directory/model-reference-parity.json" ]]; then
    expected_parity_mismatch="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("status", ""))' \
      "$artifact_directory/model-reference-parity.json" || true)"
  fi
  if [[ "$expected_parity_mismatch" == "MODEL_REFERENCE_PARITY_FAIL" ]]; then
    printf 'MODEL_REFERENCE_PARITY_FAIL recorded; continuing this independent validation lane.\n' \
      | tee "$artifact_directory/model-reference-parity-policy.txt"
  else
    exit "$parity_exit_code"
  fi
fi

app_product_directory="$derived_data_directory/Build/Products/Debug-iphonesimulator"
app_path=""
for candidate_app in "$app_product_directory"/*.app; do
  [[ -d "$candidate_app" ]] || continue
  candidate_bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$candidate_app/Info.plist" 2>/dev/null || true)"
  if [[ "$candidate_bundle_id" == "com.yujian.ai.ios" ]]; then
    app_path="$candidate_app"
    break
  fi
done
if [[ -z "$app_path" ]]; then
  printf 'Simulator app product with bundle ID com.yujian.ai.ios not found in: %s\n' \
    "$app_product_directory" >&2
  exit 3
fi
ditto "$app_path" "$artifact_directory/YujianApp-Simulator.app"
cat > "$artifact_directory/simulator-app-identity.json" <<EOF
{
  "artifact_type": "iOS Simulator .app",
  "installable_on_iphone": false,
  "source_sha": "$source_sha",
  "simulator_device_id": "$device_id"
}
EOF
