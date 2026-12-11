#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  printf '%s\n' "ONNX Runtime's Apple framework builder requires macOS and Xcode." >&2
  exit 2
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_root="${TMPDIR:-/tmp}"
ort_source="${1:-${work_root%/}/yujian-onnxruntime-1.29.0}"
pod_output="${2:-${work_root%/}/yujian-onnxruntime-pods-1.29.0}"
build_output="${work_root%/}/yujian-onnxruntime-build-1.29.0"
ort_commit="2e2543fbe9fae542f921d47a72d21d5a4ef0b710"

if [[ ! -d "$ort_source/.git" ]]; then
  git clone --depth 1 --branch v1.29.0 \
    https://github.com/microsoft/onnxruntime.git "$ort_source"
fi

actual_commit="$(git -C "$ort_source" rev-parse HEAD)"
if [[ "$actual_commit" != "$ort_commit" ]]; then
  printf 'Unexpected ONNX Runtime source revision: %s\n' "$actual_commit" >&2
  exit 3
fi

git -C "$ort_source" submodule update --init cmake/external/onnx
ort_venv="${work_root%/}/yujian-onnxruntime-venv-1.29.0"
python3 -m venv "$ort_venv"
source "$ort_venv/bin/activate"
python3 -m pip install -r "$ort_source/tools/ci_build/github/apple/ios_packaging/requirements.txt"

python3 "$ort_source/tools/ci_build/github/apple/build_and_assemble_apple_pods.py" \
  --build-dir "$build_output" \
  --staging-dir "$pod_output" \
  --pod-version 1.29.0 \
  --build-settings-file "$repo_root/scripts/onnxruntime_ios_build_settings.json"

for pod_name in onnxruntime-c onnxruntime-objc; do
  if [[ ! -f "$pod_output/$pod_name/$pod_name.podspec" ]]; then
    printf 'Missing generated local pod: %s\n' "$pod_name" >&2
    exit 4
  fi
done

deactivate

if [[ -n "${GITHUB_ENV:-}" ]]; then
  printf 'YUJIAN_ORT_PODS_DIR=%s\n' "$pod_output" >> "$GITHUB_ENV"
fi

printf 'Built ONNX Runtime Apple pods from microsoft/onnxruntime %s\n' "$actual_commit"
