#!/usr/bin/env python3
"""Derive an ONNX Runtime Apple artifact key from toolchain and source identity."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re
import sys


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/build_onnxruntime_ios.sh"
SETTINGS = ROOT / "scripts/onnxruntime_ios_build_settings.json"
DEPENDENCY_LOCK = ROOT / "Podfile.lock.template"


def digest_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def canonical_fingerprint(identity: dict[str, object]) -> str:
    canonical = json.dumps(identity, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(canonical).hexdigest()


def main() -> int:
    if len(sys.argv) != 4:
        raise SystemExit("usage: onnxruntime_cache_key.py XCODE_VERSION_TEXT SIMULATOR_SDK_VERSION IPHONEOS_SDK_VERSION")
    xcode_version, simulator_sdk, iphoneos_sdk = sys.argv[1:]
    match = re.search(r'ort_commit="([0-9a-f]{40})"', SCRIPT.read_text(encoding="utf-8"))
    if not match:
        raise SystemExit("ONNX Runtime source commit could not be read from the build script")
    base_identity = {
        "onnxruntime_version": "1.29.0",
        "onnxruntime_source_commit": match.group(1),
        "xcode_version_and_build": xcode_version.strip(),
        "simulator_sdk": simulator_sdk.strip(),
        "iphoneos_sdk": iphoneos_sdk.strip(),
        "platform_architectures": json.loads(SETTINGS.read_text(encoding="utf-8"))["build_osx_archs"],
        "build_script_sha256": digest_file(SCRIPT),
        "build_settings_sha256": digest_file(SETTINGS),
        "podfile_sha256": digest_file(ROOT / "Podfile"),
    }
    identity = {
        **base_identity,
        "dependency_lock_file": DEPENDENCY_LOCK.name,
        "dependency_lock_sha256": digest_file(DEPENDENCY_LOCK),
    }
    # This exact legacy identity allows a verified cache from the previous key
    # scheme to be re-keyed once when every build input is unchanged except that
    # the new checked-in dependency lock is now part of the cache identity.
    legacy_identity = {**base_identity, "pod_lock_sha256": "absent"}
    output = {
        "fingerprint": canonical_fingerprint(identity),
        "identity": identity,
        "legacy_fingerprint": canonical_fingerprint(legacy_identity),
        "legacy_identity": legacy_identity,
    }
    print(json.dumps(output, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
