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

xcodegen generate --spec "$repo_root/project.yml"
pod install --deployment --project-directory="$repo_root" | tee "$artifact_directory/pod-install.log"
(
  cd "$repo_root"
  sha256sum -c Models/SHA256SUMS
  python3 scripts/validate_model_contracts.py
  python3 -m py_compile scripts/validate_recognition_evidence.py
  swift test --package-path Packages/YujianDomain
)

set -o pipefail
YUJIAN_SOURCE_SHA="$source_sha" xcodebuild \
  -workspace "$repo_root/YujianApp.xcworkspace" \
  -scheme YujianApp \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$derived_data_directory" \
  YUJIAN_SOURCE_SHA="$source_sha" \
  CODE_SIGNING_ALLOWED=NO \
  build | tee "$artifact_directory/ios-build.log"

device_id="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; print(next(x["udid"] for group in d.values() for x in group if x["isAvailable"] and x["name"].startswith("iPhone")))')"
printf '%s\n' "$device_id" > "$artifact_directory/simulator-device-id.txt"
xcrun simctl boot "$device_id" 2>/dev/null || true
open -a Simulator --args -CurrentDeviceUDID "$device_id"
xcrun simctl bootstatus "$device_id" -b

rm -rf "$artifact_directory/YujianApp.xcresult"
YUJIAN_SOURCE_SHA="$source_sha" xcodebuild \
  -workspace "$repo_root/YujianApp.xcworkspace" \
  -scheme YujianApp \
  -destination "platform=iOS Simulator,id=${device_id}" \
  -derivedDataPath "$derived_data_directory" \
  -parallel-testing-enabled NO \
  -maximum-concurrent-test-simulator-destinations 1 \
  -resultBundlePath "$artifact_directory/YujianApp.xcresult" \
  YUJIAN_SOURCE_SHA="$source_sha" \
  CODE_SIGNING_ALLOWED=NO \
  test | tee "$artifact_directory/ios-ui-tests.log"

if ! xcrun xcresulttool export attachments \
  --path "$artifact_directory/YujianApp.xcresult" \
  --output-path "$artifact_directory/screenshots" \
  > "$artifact_directory/xcresult-attachment-export.log" 2>&1
then
  printf 'xcresulttool could not export screenshots separately; the .xcresult still contains UI attachments.\n' \
    | tee -a "$artifact_directory/xcresult-attachment-export.log"
fi

app_container="$(xcrun simctl get_app_container "$device_id" com.yujian.ai.ios data)"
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

app_path="$derived_data_directory/Build/Products/Debug-iphonesimulator/YujianApp.app"
if [[ ! -d "$app_path" ]]; then
  printf 'Simulator app product not found: %s\n' "$app_path" >&2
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
