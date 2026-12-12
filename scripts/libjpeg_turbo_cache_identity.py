#!/usr/bin/env python3
"""Build a cache identity for the pinned iOS libjpeg-turbo XCFramework."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import subprocess


ROOT = Path(__file__).resolve().parents[1]
BUILD_SCRIPT = ROOT / "scripts" / "prepare_libjpeg_turbo_ios.sh"
IDENTITY_SCRIPT = Path(__file__).resolve()
SOURCE_SHA256 = "c27ad72a68da151177929aa969ae773a2da5ac2af9ce946079314fdac8cece7f"


def command(*arguments: str) -> str:
    return subprocess.check_output(arguments, text=True).strip()


def file_sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    identity = {
        "source": "libjpeg-turbo-3.2.1",
        "source_sha256": SOURCE_SHA256,
        "cmake_version": "3.31.6",
        "xcode_version": command("xcodebuild", "-version"),
        "iphoneos_sdk": command("xcrun", "--sdk", "iphoneos", "--show-sdk-version"),
        "iphonesimulator_sdk": command("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"),
        "device_architectures": ["arm64"],
        "simulator_architectures": ["arm64", "x86_64"],
        "build_script_sha256": file_sha256(BUILD_SCRIPT),
        "identity_script_sha256": file_sha256(IDENTITY_SCRIPT),
    }
    canonical = json.dumps(identity, sort_keys=True, separators=(",", ":")).encode("utf-8")
    identity["fingerprint"] = hashlib.sha256(canonical).hexdigest()
    print(json.dumps(identity, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
