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
source_url="https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.2.1/libjpeg-turbo-3.2.1.tar.gz"
source_sha256="c27ad72a68da151177929aa969ae773a2da5ac2af9ce946079314fdac8cece7f"

mkdir -p "$artifact_directory" "$runtime_directory" "$framework_root"
rm -rf "$framework_path"

if [[ "$(uname -s)" != "Darwin" ]]; then
  printf 'libjpeg-turbo iOS framework preparation requires macOS and Xcode.\n' >&2
  exit 2
fi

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
  local slice_name="$3"
  local build_directory="$runtime_directory/build-$slice_name"
  local install_directory="$runtime_directory/install-$slice_name"

  "$cmake_binary" -S "$source_directory" -B "$build_directory" \
    -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_SYSROOT="$sdk_path" \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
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
build_slice iphoneos "$iphoneos_sdk" iphoneos-arm64
build_slice iphonesimulator "$iphonesimulator_sdk" iphonesimulator-arm64

xcodebuild -create-xcframework \
  -library "$runtime_directory/install-iphoneos-arm64/lib/libjpeg.a" \
  -headers "$runtime_directory/install-iphoneos-arm64/include" \
  -library "$runtime_directory/install-iphonesimulator-arm64/lib/libjpeg.a" \
  -headers "$runtime_directory/install-iphonesimulator-arm64/include" \
  -output "$framework_path"

rm -rf "$framework_root/include"
cp -R "$runtime_directory/install-iphoneos-arm64/include" "$framework_root/include"

mkdir -p "$repo_root/ThirdPartyNotices/libjpeg-turbo"
cp "$source_directory/LICENSE.md" "$repo_root/ThirdPartyNotices/libjpeg-turbo/LICENSE.md"
cp "$source_directory/README.ijg" "$repo_root/ThirdPartyNotices/libjpeg-turbo/README.ijg"
printf '%s\n' \
  '{' \
  '  "name": "libjpeg-turbo",' \
  '  "version": "3.2.1",' \
  "  \"source_sha256\": \"$source_sha256\"," \
  '  "ios_device_architecture": "arm64",' \
  '  "ios_simulator_architecture": "arm64",' \
  '  "simd": "upstream CMake default",' \
  '  "icc_policy": "profile-bearing JPEGs use the ImageIO/CoreGraphics color-managed fallback"' \
  '}' > "$artifact_directory/libjpeg-turbo-ios-build.json"

printf 'Prepared %s\n' "$framework_path"
