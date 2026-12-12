#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
artifact_directory="${1:-$repo_root/artifacts}"
runtime_directory="${RUNNER_TEMP:-/tmp}/yujian-libjpeg-turbo-3.2.1"
source_archive="$runtime_directory/libjpeg-turbo-3.2.1.tar.gz"
source_directory="$runtime_directory/libjpeg-turbo-3.2.1"
framework_root="$repo_root/Native"
framework_path="$framework_root/libjpeg-turbo.xcframework"
cmake_package="$runtime_directory/cmake-python"
cmake_binary="$cmake_package/cmake/data/bin/cmake"
identity_file="$artifact_directory/libjpeg-turbo-ios-build-identity.json"
cache_manifest="$framework_root/.yujian-libjpeg-turbo-ios-build.json"
source_url="https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.2.1/libjpeg-turbo-3.2.1.tar.gz"
source_sha256="c27ad72a68da151177929aa969ae773a2da5ac2af9ce946079314fdac8cece7f"

mkdir -p "$artifact_directory" "$runtime_directory" "$framework_root"

if [[ "$(uname -s)" != "Darwin" ]]; then
  printf 'libjpeg-turbo iOS framework preparation requires macOS and Xcode.\n' >&2
  exit 2
fi

python3 "$repo_root/scripts/libjpeg_turbo_cache_identity.py" > "$identity_file"
if [[ -d "$framework_path" && -d "$framework_root/include" && -f "$cache_manifest" ]]; then
  if python3 - "$identity_file" "$cache_manifest" "$framework_path/Info.plist" "$repo_root" <<'PY'
import hashlib
import json
import plistlib
import sys
from pathlib import Path

identity_path, manifest_path, plist_path, repo_root = map(Path, sys.argv[1:])
try:
    expected = json.loads(identity_path.read_text(encoding="utf-8"))
    cached = json.loads(manifest_path.read_text(encoding="utf-8"))
    libraries = plistlib.loads(plist_path.read_bytes())["AvailableLibraries"]
    if not isinstance(expected, dict) or not isinstance(cached, dict) or not isinstance(libraries, list):
        raise ValueError("cached build metadata has an invalid structure")
    if any(not isinstance(library, dict) for library in libraries):
        raise ValueError("cached XCFramework library metadata is invalid")
    if cached.get("fingerprint") != expected.get("fingerprint"):
        raise ValueError("cached build identity does not match the current toolchain")
    device_ok = any(
        library.get("SupportedPlatform") == "ios"
        and not library.get("SupportedPlatformVariant")
        and "arm64" in library.get("SupportedArchitectures", [])
        for library in libraries
    )
    simulator_ok = any(
        library.get("SupportedPlatform") == "ios"
        and library.get("SupportedPlatformVariant") == "simulator"
        and {"arm64", "x86_64"}.issubset(library.get("SupportedArchitectures", []))
        for library in libraries
    )
    outputs = cached.get("outputs_sha256")
    if not isinstance(outputs, dict) or not outputs:
        raise ValueError("cached output hashes are missing")
    actual_files = {
        path.relative_to(repo_root).as_posix(): path
        for directory in (repo_root / "Native" / "libjpeg-turbo.xcframework", repo_root / "Native" / "include")
        for path in directory.rglob("*")
        if path.is_file()
    }
    if set(outputs) != set(actual_files):
        raise ValueError("cached output files do not match the manifest")
    for relative_path, path in actual_files.items():
        if hashlib.sha256(path.read_bytes()).hexdigest() != outputs[relative_path]:
            raise ValueError(f"cached output hash mismatch: {relative_path}")
    if not device_ok or not simulator_ok:
        raise ValueError("cached XCFramework architectures are incomplete")
except Exception:
    raise SystemExit(1)
raise SystemExit(0)
PY
  then
    cp "$cache_manifest" "$artifact_directory/libjpeg-turbo-ios-build.json"
    python3 - "$artifact_directory/libjpeg-turbo-ios-build.json" <<'PY'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
payload = json.loads(path.read_text(encoding="utf-8"))
payload["cache_reused_for_this_run"] = True
path.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY
    printf 'Reused libjpeg-turbo XCFramework after exact toolchain, source, script, and architecture validation.\n'
    exit 0
  fi
fi

rm -rf "$framework_path" "$framework_root/include" "$cache_manifest"

if [[ ! -x "$cmake_binary" ]]; then
  python3 -m pip install --disable-pip-version-check --quiet \
    --target "$cmake_package" cmake==3.31.6
fi
"$cmake_binary" --version | tee "$artifact_directory/libjpeg-cmake-version.txt"
grep -Fxq 'cmake version 3.31.6' "$artifact_directory/libjpeg-cmake-version.txt"

if [[ ! -f "$source_archive" ]]; then
  curl --fail --location --retry 3 --output "$source_archive" "$source_url"
fi
printf '%s  %s\n' "$source_sha256" "$source_archive" | shasum -a 256 --check

if [[ ! -f "$source_directory/CMakeLists.txt" ]]; then
  tar -xzf "$source_archive" -C "$runtime_directory"
fi

build_slice() {
  local sdk_name="$1"
  local sdk_path="$2"
  local architecture="$3"
  local slice_name="$4"
  local build_directory="$runtime_directory/build-$slice_name"
  local install_directory="$runtime_directory/install-$slice_name"

  "$cmake_binary" -S "$source_directory" -B "$build_directory" \
    -DCMAKE_OSX_SYSROOT="$sdk_path" \
    -DCMAKE_OSX_ARCHITECTURES="$architecture" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$install_directory" \
    -DENABLE_SHARED=OFF \
    -DWITH_TURBOJPEG=OFF \
    -DWITH_TOOLS=OFF \
    -DWITH_TESTS=OFF
  "$cmake_binary" --build "$build_directory" --parallel
  "$cmake_binary" --install "$build_directory"
  test -f "$install_directory/lib/libjpeg.a"
  test -f "$install_directory/include/jpeglib.h"
  printf '%s\n' "$sdk_name" > "$runtime_directory/$slice_name-sdk.txt"
}

iphoneos_sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
iphonesimulator_sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
build_slice iphoneos "$iphoneos_sdk" arm64 iphoneos-arm64
build_slice iphonesimulator "$iphonesimulator_sdk" arm64 iphonesimulator-arm64
build_slice iphonesimulator "$iphonesimulator_sdk" x86_64 iphonesimulator-x86_64

simulator_library="$runtime_directory/libjpeg-simulator-universal.a"
lipo -create \
  "$runtime_directory/install-iphonesimulator-arm64/lib/libjpeg.a" \
  "$runtime_directory/install-iphonesimulator-x86_64/lib/libjpeg.a" \
  -output "$simulator_library"
simulator_architectures="$(lipo -archs "$simulator_library")"
[[ " $simulator_architectures " == *" arm64 "* && " $simulator_architectures " == *" x86_64 "* ]]

xcodebuild -create-xcframework \
  -library "$runtime_directory/install-iphoneos-arm64/lib/libjpeg.a" \
  -headers "$runtime_directory/install-iphoneos-arm64/include" \
  -library "$simulator_library" \
  -headers "$runtime_directory/install-iphonesimulator-arm64/include" \
  -output "$framework_path"

python3 - "$framework_path/Info.plist" <<'PY'
import plistlib
import sys
from pathlib import Path

libraries = plistlib.loads(Path(sys.argv[1]).read_bytes())["AvailableLibraries"]
device_ok = any(
    library.get("SupportedPlatform") == "ios"
    and not library.get("SupportedPlatformVariant")
    and "arm64" in library.get("SupportedArchitectures", [])
    for library in libraries
)
simulator_ok = any(
    library.get("SupportedPlatform") == "ios"
    and library.get("SupportedPlatformVariant") == "simulator"
    and {"arm64", "x86_64"}.issubset(library.get("SupportedArchitectures", []))
    for library in libraries
)
if not device_ok or not simulator_ok:
    raise SystemExit(f"libjpeg-turbo XCFramework slices are incomplete: {libraries}")
PY

rm -rf "$framework_root/include"
cp -R "$runtime_directory/install-iphoneos-arm64/include" "$framework_root/include"

python3 - "$identity_file" "$cache_manifest" "$framework_path/Info.plist" "$artifact_directory/libjpeg-turbo-ios-build.json" "$repo_root" <<'PY'
import hashlib
import json
import plistlib
import sys
from pathlib import Path

identity_path, manifest_path, plist_path, artifact_path, repo_root = map(Path, sys.argv[1:])
identity = json.loads(identity_path.read_text(encoding="utf-8"))
libraries = plistlib.loads(plist_path.read_bytes())["AvailableLibraries"]
outputs = {
    path.relative_to(repo_root).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
    for directory in (repo_root / "Native" / "libjpeg-turbo.xcframework", repo_root / "Native" / "include")
    for path in directory.rglob("*")
    if path.is_file()
}
manifest = {
    **identity,
    "xcframework_architectures": {
        library.get("SupportedPlatformVariant") or "device": library["SupportedArchitectures"]
        for library in libraries
    },
    "outputs_sha256": outputs,
    "cache_reused_for_this_run": False,
    "cache_source": "built_from_pinned_source",
    "icc_policy": "profile-bearing JPEGs use the ImageIO/CoreGraphics color-managed fallback",
}
payload = json.dumps(manifest, indent=2, sort_keys=True) + "\n"
manifest_path.write_text(payload, encoding="utf-8")
artifact_path.write_text(payload, encoding="utf-8")
PY

mkdir -p "$repo_root/ThirdPartyNotices/libjpeg-turbo"
cp "$source_directory/LICENSE.md" "$repo_root/ThirdPartyNotices/libjpeg-turbo/LICENSE.md"
cp "$source_directory/README.ijg" "$repo_root/ThirdPartyNotices/libjpeg-turbo/README.ijg"
printf 'Prepared %s\n' "$framework_path"
