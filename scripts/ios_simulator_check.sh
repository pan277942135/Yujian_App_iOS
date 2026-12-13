#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
artifact_directory="${1:-$repo_root/artifacts}"
derived_data_directory="${2:-${RUNNER_TEMP:-/tmp}/yujian-ios-derived-data}"
source_sha="${GITHUB_SHA:-$(git -C "$repo_root" rev-parse HEAD)}"
mkdir -p "$artifact_directory"
cd "$repo_root"
SECONDS=0
script_started_seconds=0
phase_started_seconds=0
phase_name=""
timing_file="$artifact_directory/phase-timings.tsv"
: > "$timing_file"
trap 'printf "script_to_exit\t%s\n" "$((SECONDS - script_started_seconds))" >> "$timing_file"' EXIT

begin_phase() {
  phase_name="$1"
  phase_started_seconds="$SECONDS"
}

finish_phase() {
  printf '%s\t%s\n' "$phase_name" "$((SECONDS - phase_started_seconds))" >> "$timing_file"
  phase_name=""
}

begin_phase toolchain_inventory
xcodebuild -version | tee "$artifact_directory/xcode-version.txt"
swift --version | tee "$artifact_directory/swift-version.txt"
xcrun --sdk iphonesimulator --show-sdk-version | tee "$artifact_directory/ios-simulator-sdk-version.txt"
finish_phase

begin_phase prepare_libjpeg_turbo
bash "$repo_root/scripts/prepare_libjpeg_turbo_ios.sh" "$artifact_directory"
finish_phase

begin_phase xcodegen
xcodegen generate --spec "$repo_root/project.yml"
finish_phase

device_id="$(xcrun simctl list devices available -j | python3 -c 'import json,os,re,sys; d=json.load(sys.stdin)["devices"]; required=os.environ.get("YUJIAN_REQUIRED_SIMULATOR_OS_MAJOR"); devices=((runtime,x) for runtime,group in d.items() for x in group if x["isAvailable"] and x["name"].startswith("iPhone") and (not required or (re.search(r"iOS-(\d+)",runtime) and re.search(r"iOS-(\d+)",runtime).group(1)==required))); item=next(devices,None); print(item[1]["udid"] if item else ""); sys.exit(0 if item else 1)')"
if [[ -z "$device_id" ]]; then
  required_major="${YUJIAN_REQUIRED_SIMULATOR_OS_MAJOR:-any}"
  printf 'No available iPhone Simulator matches the required iOS major version: %s\n' "$required_major" >&2
  exit 5
fi
printf '%s\n' "$device_id" > "$artifact_directory/simulator-device-id.txt"
simulator_details="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; target=sys.argv[1]; print(next(runtime + " · " + device["name"] for runtime,group in d.items() for device in group if device["udid"]==target))' "$device_id")"
printf '%s\n' "$simulator_details" > "$artifact_directory/simulator-device-runtime.txt"
simulator_boot_started_at="$(date +%s)"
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
(
  xcrun simctl bootstatus "$device_id" -b
  date +%s > "$artifact_directory/simulator-boot-completed-epoch.txt"
) > "$artifact_directory/simulator-boot-status.log" 2>&1 &
simulator_boot_pid=$!

runtime_pods_directory="${YUJIAN_ORT_PODS_DIR:-${TMPDIR:-/tmp}/yujian-onnxruntime-pods-1.29.0}"
if [[ -f "$runtime_pods_directory/onnxruntime-c/onnxruntime-c.podspec" \
  && -f "$runtime_pods_directory/onnxruntime-objc/onnxruntime-objc.podspec" ]]; then
  # CocoaPods calculates local podspec checksums from the toolchain-built
  # framework spec. Refresh those two derived values, then enforce the frozen
  # versions, remote pod checksums and graph against the checked-in template.
  begin_phase pod_install_local_spec_refresh
  pod install --project-directory="$repo_root" \
    --no-repo-update \
    | tee "$artifact_directory/pod-install-local-spec-refresh.log"
  finish_phase
  begin_phase validate_materialized_pod_lock
  python3 scripts/validate_materialized_podfile_lock.py \
    --template "$repo_root/Podfile.lock.template" \
    --lockfile "$repo_root/Podfile.lock" \
    --runtime-directory "$runtime_pods_directory" \
    | tee "$artifact_directory/pod-lock-validation.json"
  finish_phase
  begin_phase pod_install_deployment
  pod install --deployment --project-directory="$repo_root" \
    --no-repo-update \
    | tee "$artifact_directory/pod-install.log"
  finish_phase
else
  begin_phase pod_install_deployment
  pod install --deployment --project-directory="$repo_root" \
    --no-repo-update \
    | tee "$artifact_directory/pod-install.log"
  finish_phase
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
  begin_phase model_asset_sha_validation
  sha256sum -c Models/SHA256SUMS
  python3 scripts/validate_model_contracts.py
  finish_phase
  begin_phase python_syntax_validation
  python3 -m py_compile scripts/validate_recognition_evidence.py scripts/run_preprocessing_experiments.py
  finish_phase
  begin_phase yujian_domain_tests
  domain_cache_hit="${YUJIAN_SWIFT_DOMAIN_BUILD_CACHE_HIT:-false}"
  domain_test_log="$artifact_directory/yujian-domain-tests.log"
  if [[ "$domain_cache_hit" == "true" ]]; then
    if swift test --skip-build --package-path Packages/YujianDomain 2>&1 | tee "$domain_test_log"; then
      domain_test_status="HIT_TEST_WITHOUT_BUILD"
      domain_test_command="swift test --skip-build"
    else
      printf 'Exact-source Swift Domain cache was incomplete; falling back to a full build and test.\n' \
        | tee "$domain_test_log"
      swift test --package-path Packages/YujianDomain 2>&1 | tee -a "$domain_test_log"
      domain_test_status="HIT_FALLBACK_BUILD_AND_TEST"
      domain_test_command="swift test (fallback after --skip-build failed)"
    fi
  else
    swift test --package-path Packages/YujianDomain 2>&1 | tee "$domain_test_log"
    domain_test_status="MISS_BUILD_AND_TEST"
    domain_test_command="swift test"
  fi
  python3 - "$artifact_directory/swift-domain-test-run.json" "$source_sha" \
    "$domain_cache_hit" "$domain_test_status" "$domain_test_command" <<'PY'
import json
import sys

path, source_sha, cache_hit, status, command = sys.argv[1:]
payload = {
    "source_sha": source_sha,
    "exact_source_cache_hit": cache_hit == "true",
    "status": status,
    "command": command,
    "test_scope": "Packages/YujianDomain Swift package tests; executed on every run",
}
with open(path, "w", encoding="utf-8") as output:
    json.dump(payload, output, indent=2)
    output.write("\n")
PY
  finish_phase
)

set -o pipefail
if [[ "${YUJIAN_SKIP_GENERIC_SIMULATOR_BUILD:-0}" == "1" ]]; then
  printf 'Generic Simulator build skipped; the selected-device xcodebuild test builds the app under test.\n' \
    | tee "$artifact_directory/ios-build.log"
else
  begin_phase generic_simulator_build
  YUJIAN_SOURCE_SHA="$source_sha" xcodebuild \
    -workspace "$repo_root/YujianApp.xcworkspace" \
    -scheme YujianApp \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$derived_data_directory" \
    YUJIAN_SOURCE_SHA="$source_sha" \
    CODE_SIGNING_ALLOWED=NO \
    build | tee "$artifact_directory/ios-build.log"
  finish_phase
fi

resolve_test_binary() {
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

find_unit_test_bundle() {
  local products_directory="$derived_data_directory/Build/Products/Debug-iphonesimulator"
  local app_hosted_bundle="$products_directory/YujianApp.app/PlugIns/YujianAppTests.xctest"

  if [[ -d "$app_hosted_bundle" || -L "$app_hosted_bundle" ]]; then
    printf '%s\n' "$app_hosted_bundle"
    return
  fi
  find -L "$products_directory" \( -type d -o -type l \) \
    -name 'YujianAppTests.xctest' -print -quit 2>/dev/null || true
}

wait "$simulator_boot_pid"
simulator_boot_completed_at="$(cat "$artifact_directory/simulator-boot-completed-epoch.txt")"
printf 'simulator_boot\t%s\n' "$((simulator_boot_completed_at - simulator_boot_started_at))" >> "$timing_file"

begin_phase import_licensed_photo_into_simulator_library
xcrun simctl addmedia "$device_id" "$repo_root/Tests/UITests/Resources/yellow_catfish_cc_by_3_0.jpg"
printf 'Imported the licensed CC-BY-3.0 fish photo into the Simulator Photos library for the system PhotosPicker UI flow.\n' \
  | tee "$artifact_directory/photos-picker-fixture-import.log"
finish_phase

rm -rf "$artifact_directory/YujianApp.xcresult"
test_bundle="$derived_data_directory/Build/Products/Debug-iphonesimulator/YujianAppUITests-Runner.app/PlugIns/YujianAppUITests.xctest"
ui_test_binary="$(resolve_test_binary "$test_bundle")"
unit_test_bundle="$(find_unit_test_bundle)"
unit_test_binary="$(resolve_test_binary "$unit_test_bundle")"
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
  if [[ -f "$cached_test_run" && -d "$cached_app_path" \
    && -f "$ui_test_binary" && -f "$unit_test_binary" ]]; then
    use_cached_test_products=1
    cache_status="HIT_TEST_WITHOUT_BUILD"
    cache_reason="Exact-source cache key and Simulator app, unit/UI test bundles, and xctestrun products validated."
  else
    cache_status="HIT_PRODUCTS_INCOMPLETE_REBUILD_TEST_PRODUCTS"
    cache_reason="The exact-source cache matched, but one or more required Simulator app/unit/UI test products were missing; build-for-testing will regenerate them."
  fi
fi
python3 - "$artifact_directory/simulator-build-cache-status.json" "$source_sha" \
  "$cache_status" "$cache_reason" "$cache_key_prefix" "$cache_matched_key" \
  "$cached_test_run" "$unit_test_binary" "$ui_test_binary" <<'PY'
import json
import sys

path, source_sha, status, reason, expected_prefix, matched_key, xctestrun, unit_test_binary, ui_test_binary = sys.argv[1:]
payload = {
    "source_sha": source_sha,
    "status": status,
    "reason": reason,
    "exact_source_key_match": bool(expected_prefix and matched_key.startswith(expected_prefix)),
    "matched_key": matched_key or None,
    "xctestrun": xctestrun or None,
    "unit_test_executable": unit_test_binary or None,
    "ui_test_executable": ui_test_binary or None,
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
  begin_phase "xcodebuild_${operation}"
  local exit_code=0
  if YUJIAN_SOURCE_SHA="$source_sha" xcodebuild \
    "${test_arguments[@]}" \
    "$operation" | tee "$artifact_directory/ios-ui-tests.log"; then
    exit_code=0
  else
    exit_code=$?
  fi
  finish_phase
  return "$exit_code"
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
  unit_test_bundle="$(find_unit_test_bundle)"
  ui_test_binary="$(resolve_test_binary "$test_bundle")"
  unit_test_binary="$(resolve_test_binary "$unit_test_bundle")"
  cached_app_path=""
  for candidate_app in "$derived_data_directory/Build/Products/Debug-iphonesimulator"/*.app; do
    [[ -d "$candidate_app" ]] || continue
    candidate_bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$candidate_app/Info.plist" 2>/dev/null || true)"
    if [[ "$candidate_bundle_id" == "com.yujian.ai.ios" ]]; then
      cached_app_path="$candidate_app"
      break
    fi
  done
  if [[ -z "$cached_test_run" || ! -d "$cached_app_path" \
    || ! -f "$ui_test_binary" || ! -f "$unit_test_binary" ]]; then
    printf 'Reusable Simulator product check: xctestrun=%s app=%s unit_test_bundle=%s unit_test_binary=%s ui_test_bundle=%s ui_test_binary=%s\n' \
      "${cached_test_run:-missing}" "${cached_app_path:-missing}" \
      "$unit_test_bundle" "${unit_test_binary:-missing}" \
      "$test_bundle" "${ui_test_binary:-missing}" >&2
    find "$derived_data_directory" -type f -name '*.xctestrun' -print >&2 2>/dev/null || true
    printf 'build-for-testing did not produce a complete reusable Simulator app, unit/UI test bundle, and xctestrun file.\n' >&2
    exit 6
  fi
  if [[ "$cache_status_before_build" == "MISS_BUILD_TEST_PRODUCTS" ]]; then
    cache_status_after_build="BUILT_TEST_PRODUCTS_CACHE_PRIME"
    cache_reason_after_build="Cache miss; build-for-testing generated the Simulator app, unit/UI test bundles, and xctestrun for exact-source cache reuse."
  else
    cache_status_after_build="REBUILT_TEST_PRODUCTS_FROM_INCOMPLETE_CACHE"
    cache_reason_after_build="The restored cache was incomplete; build-for-testing regenerated the Simulator app, unit/UI test bundles, and xctestrun."
  fi
  python3 - "$artifact_directory/simulator-build-cache-status.json" \
    "$cache_status_after_build" "$cache_reason_after_build" \
    "$cached_test_run" "$cached_app_path" "$unit_test_binary" "$ui_test_binary" <<'PY'
import json
import sys

path, status, reason, xctestrun, app, unit_test_binary, ui_test_binary = sys.argv[1:]
with open(path, encoding="utf-8") as source:
    payload = json.load(source)
payload.update({
    "status": status,
    "reason": reason,
    "xctestrun": xctestrun,
    "simulator_app": app,
    "unit_test_executable": unit_test_binary,
    "ui_test_executable": ui_test_binary,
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

begin_phase xcresult_attachment_export
if ! xcrun xcresulttool export attachments \
  --path "$artifact_directory/YujianApp.xcresult" \
  --output-path "$artifact_directory/screenshots" \
  > "$artifact_directory/xcresult-attachment-export.log" 2>&1
then
  printf 'xcresulttool could not export screenshots separately; the .xcresult still contains UI attachments.\n' \
    | tee -a "$artifact_directory/xcresult-attachment-export.log"
fi
finish_phase

begin_phase copy_vision_evidence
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
finish_phase
if [[ "$ui_test_exit_code" != "0" ]]; then
  exit "$ui_test_exit_code"
fi
if [[ "$vision_poc_validation_exit_code" != "0" ]]; then
  exit "$vision_poc_validation_exit_code"
fi

evidence_directory="$app_container/Documents/RecognitionEvidence"
begin_phase evidence_copy_validation_and_preprocessing_experiments
evidence_file="$(find "$evidence_directory/Confirmed" -maxdepth 1 -type f -name 'recognition-evidence-*.zip' -print -quit 2>/dev/null || true)"
if [[ -z "$evidence_file" ]]; then
  printf 'The PhotosPicker recognition flow did not persist a confirmed same-attempt Evidence ZIP in the Simulator app container.\n' >&2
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
image_attempt_directory="$app_container/Documents/RecognitionEvidence/ValidationImages/$attempt_id"
mkdir -p "$artifact_directory/model-reference-images"
cp -R "$image_attempt_directory"/. "$artifact_directory/model-reference-images/"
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
python3 scripts/run_preprocessing_experiments.py \
  --photo Tests/UITests/Resources/yellow_catfish_cc_by_3_0.jpg \
  --ios-evidence "$artifact_directory/evidence/recognition-evidence.zip" \
  --ios-tensors "$artifact_directory/model-reference-tensors" \
  --ios-images "$artifact_directory/model-reference-images" \
  --model-reference-parity "$artifact_directory/model-reference-parity.json" \
  --detector-model Models/Detector/fish_detector_yolox_nano_v0_1.onnx \
  --classifier-model Models/Classifier/fish_classifier_v0_2.tflite \
  --output "$artifact_directory/preprocessing-experiments.json" \
  | tee "$artifact_directory/preprocessing-experiments-console.json"
finish_phase

begin_phase simulator_app_artifact_copy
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
finish_phase
