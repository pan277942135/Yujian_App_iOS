#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cache_directory="${1:?usage: prepare_onnxruntime_ios.sh CACHE_DIRECTORY CACHE_KEY}"
cache_key="${2:?usage: prepare_onnxruntime_ios.sh CACHE_DIRECTORY CACHE_KEY}"
artifact_directory="${GITHUB_WORKSPACE:-$repo_root}/artifacts"
expected_cache_parent="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
expected_cache_parent="${expected_cache_parent%/}"
if [[ "$cache_directory" != "$expected_cache_parent/yujian-onnxruntime-pods-1.29.0" ]]; then
  printf 'Refusing to use an unexpected Runtime cache path: %s\n' "$cache_directory" >&2
  exit 2
fi
mkdir -p "$artifact_directory"

if python3 "$repo_root/scripts/onnxruntime_cache.py" --verify \
  --directory "$cache_directory" --key "$cache_key" > "$artifact_directory/runtime-cache-status.json"; then
  printf 'Validated ONNX Runtime cache hit: %s\n' "$cache_key"
  cache_mode="HIT"
else
  printf 'ONNX Runtime cache is missing or invalid; rebuilding from the pinned source.\n'
  rm -rf "$cache_directory"
  work_root="${TMPDIR:-/tmp}"
  source_directory="${work_root%/}/yujian-onnxruntime-1.29.0"
  scripts_directory="$repo_root/scripts"
  "$scripts_directory/build_onnxruntime_ios.sh" "$source_directory" "$cache_directory"
  python3 "$repo_root/scripts/onnxruntime_cache.py" --write \
    --directory "$cache_directory" --key "$cache_key" > "$artifact_directory/runtime-cache-status.json"
  cache_mode="REBUILT"
fi

if [[ -n "${GITHUB_ENV:-}" ]]; then
  printf 'YUJIAN_ORT_PODS_DIR=%s\n' "$cache_directory" >> "$GITHUB_ENV"
fi
printf 'Runtime cache mode: %s\n' "$cache_mode"

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  printf 'ONNX Runtime cache: **%s**\n\n' "$cache_mode" >> "$GITHUB_STEP_SUMMARY"
  cat "$artifact_directory/runtime-cache-status.json" >> "$GITHUB_STEP_SUMMARY"
  printf '\n' >> "$GITHUB_STEP_SUMMARY"
fi
