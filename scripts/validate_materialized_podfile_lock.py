#!/usr/bin/env python3
"""Allow only toolchain-derived local ORT checksums in a materialized lock."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import sys


ROOT = Path(__file__).resolve().parents[1]
TOKEN = "__YUJIAN_ORT_PODS_DIR__"
LOCAL_PODS = ("onnxruntime-c", "onnxruntime-objc")


def normalize_lock(text: str, runtime_directory: Path) -> str:
    runtime_path = str(runtime_directory.resolve())
    normalized = text
    for pod_name in LOCAL_PODS:
        normalized = normalized.replace(
            f"`{runtime_path}/{pod_name}`", f"`{TOKEN}/{pod_name}`"
        )
        normalized = normalized.replace(
            f'"{runtime_path}/{pod_name}"', f'"{TOKEN}/{pod_name}"'
        )

        checksum_line = re.compile(
            rf"(?m)^(  {re.escape(pod_name)}: )[0-9a-f]{{40}}$"
        )
        matches = list(checksum_line.finditer(normalized))
        if len(matches) != 1:
            raise ValueError(
                f"expected exactly one SHA-1 checksum for {pod_name}; found {len(matches)}"
            )
        normalized = checksum_line.sub(rf"\g<1>{TOKEN}", normalized)

    return normalized


def validate_lock(template_text: str, lock_text: str, runtime_directory: Path) -> None:
    expected = normalize_lock(template_text, runtime_directory)
    actual = normalize_lock(lock_text, runtime_directory)
    if actual != expected:
        raise ValueError(
            "materialized Podfile.lock differs from the frozen dependency template "
            "outside the two toolchain-derived ONNX Runtime podspec checksums"
        )


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--template", type=Path, default=ROOT / "Podfile.lock.template")
    parser.add_argument("--lockfile", type=Path, default=ROOT / "Podfile.lock")
    parser.add_argument("--runtime-directory", type=Path, required=True)
    args = parser.parse_args()

    try:
        validate_lock(
            args.template.read_text(encoding="utf-8"),
            args.lockfile.read_text(encoding="utf-8"),
            args.runtime_directory,
        )
    except (OSError, ValueError) as error:
        print(json.dumps({"status": "FAIL", "reason": str(error)}, indent=2))
        return 1

    print(
        json.dumps(
            {
                "status": "PASS",
                "dependency_graph": "matches frozen template",
                "toolchain_derived_local_checksums": list(LOCAL_PODS),
            },
            indent=2,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
