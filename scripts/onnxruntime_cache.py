#!/usr/bin/env python3
"""Create and verify a content manifest for the generated ONNX Runtime Apple pods."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import sys


MANIFEST_NAME = ".yujian-runtime-cache-manifest.json"


def file_sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def inventory(root: Path) -> list[dict[str, str]]:
    resolved_root = root.resolve()

    def symlink_target(path: Path) -> str:
        target = os.readlink(path)
        if Path(target).is_absolute():
            raise ValueError(f"cache symlink uses an absolute target: {path.relative_to(root)}")
        resolved_target = (path.parent / target).resolve(strict=False)
        if resolved_target != resolved_root and resolved_root not in resolved_target.parents:
            raise ValueError(f"cache symlink escapes the runtime directory: {path.relative_to(root)}")
        return target

    entries: list[dict[str, str]] = []
    for current, dirs, files in os.walk(root, followlinks=False):
        current_path = Path(current)
        for name in list(dirs):
            path = current_path / name
            if path.is_symlink():
                dirs.remove(name)
                entries.append({"path": path.relative_to(root).as_posix(), "type": "symlink", "target": symlink_target(path)})
        for name in files:
            path = current_path / name
            if path.name == MANIFEST_NAME:
                continue
            if path.is_symlink():
                entries.append({"path": path.relative_to(root).as_posix(), "type": "symlink", "target": symlink_target(path)})
            elif path.is_file():
                entries.append({"path": path.relative_to(root).as_posix(), "type": "file", "sha256": file_sha256(path)})
    return sorted(entries, key=lambda item: item["path"])


def write_manifest(root: Path, key: str) -> None:
    if not (root / "onnxruntime-objc" / "onnxruntime-objc.podspec").is_file():
        raise ValueError("generated onnxruntime-objc podspec is missing")
    if not (root / "onnxruntime-c" / "onnxruntime-c.podspec").is_file():
        raise ValueError("generated onnxruntime-c podspec is missing")
    payload = {
        "schema_version": 1,
        "cache_key": key,
        "onnxruntime_version": "1.29.0",
        "onnxruntime_source_commit": "2e2543fbe9fae542f921d47a72d21d5a4ef0b710",
        "files": inventory(root),
    }
    destination = root / MANIFEST_NAME
    destination.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def verify_manifest(root: Path, expected_key: str) -> tuple[bool, str]:
    manifest_path = root / MANIFEST_NAME
    if not root.is_dir() or not manifest_path.is_file():
        return False, "manifest missing"
    try:
        payload = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        return False, f"manifest unreadable: {type(error).__name__}"
    if payload.get("schema_version") != 1 or payload.get("cache_key") != expected_key:
        return False, "manifest identity mismatch"
    if payload.get("onnxruntime_version") != "1.29.0" or payload.get("onnxruntime_source_commit") != "2e2543fbe9fae542f921d47a72d21d5a4ef0b710":
        return False, "runtime source identity mismatch"
    expected_files = payload.get("files")
    if not isinstance(expected_files, list) or not expected_files:
        return False, "manifest file list is empty"
    if inventory(root) != expected_files:
        return False, "file inventory or checksum mismatch"
    try:
        write_manifest_checks(root)
    except ValueError as error:
        return False, str(error)
    return True, "manifest and all cached files verified"


def write_manifest_checks(root: Path) -> None:
    for pod_name in ("onnxruntime-objc", "onnxruntime-c"):
        podspec = root / pod_name / f"{pod_name}.podspec"
        if not podspec.is_file():
            raise ValueError(f"{pod_name} podspec is missing")


def main() -> int:
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--write", action="store_true")
    group.add_argument("--verify", action="store_true")
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--key", required=True)
    args = parser.parse_args()

    try:
        if args.write:
            write_manifest(args.directory, args.key)
            print(json.dumps({"valid": True, "mode": "built", "cache_key": args.key}))
            return 0
        valid, reason = verify_manifest(args.directory, args.key)
        print(json.dumps({"valid": valid, "mode": "hit" if valid else "miss", "reason": reason, "cache_key": args.key}))
        return 0 if valid else 1
    except (OSError, ValueError) as error:
        print(json.dumps({"valid": False, "mode": "invalid", "reason": str(error), "cache_key": args.key}))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
