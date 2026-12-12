#!/usr/bin/env python3
"""Validate the runtime evidence emitted by the optional iOS 27 SeedBox POC."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import struct
import sys
import zlib
from typing import Optional


EXPECTED_QUALITIES = {"fast", "balanced", "accurate"}
IOS_27_RUNTIME = re.compile(r"iOS-27(?:-|$)")


def png_size(path: Path) -> tuple[int, int]:
    data = path.read_bytes()
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError(f"mask artifact is not a PNG: {path.name}")
    offset = 8
    width = height = None
    saw_image_data = saw_end = False
    while offset + 12 <= len(data):
        length = struct.unpack_from(">I", data, offset)[0]
        offset += 4
        chunk_type = data[offset:offset + 4]
        offset += 4
        end = offset + length
        if end + 4 > len(data):
            raise ValueError(f"PNG chunk is truncated: {path.name}")
        chunk_data = data[offset:end]
        expected_crc = struct.unpack_from(">I", data, end)[0]
        actual_crc = zlib.crc32(chunk_type + chunk_data) & 0xFFFFFFFF
        if actual_crc != expected_crc:
            raise ValueError(f"PNG chunk CRC failed: {path.name}")
        if chunk_type == b"IHDR":
            if length != 13 or width is not None:
                raise ValueError(f"PNG IHDR is invalid: {path.name}")
            width, height = struct.unpack_from(">II", chunk_data)
        elif chunk_type == b"IDAT":
            saw_image_data = True
        elif chunk_type == b"IEND":
            saw_end = True
            offset = end + 4
            break
        offset = end + 4
    if not saw_end or offset != len(data) or not saw_image_data or width is None or height is None:
        raise ValueError(f"PNG structure is incomplete: {path.name}")
    if width <= 0 or height <= 0:
        raise ValueError(f"PNG dimensions are invalid: {path.name}")
    return width, height


def validate(directory: Path, simulator_runtime: Optional[str]) -> dict[str, object]:
    if not simulator_runtime or not IOS_27_RUNTIME.search(simulator_runtime):
        return {
            "valid": True,
            "status": "VISION_DEVICE_RUNTIME_REQUIRED",
            "simulator_runtime": simulator_runtime,
            "reason": "No iOS 27 Simulator was selected; the POC runtime API requires iOS 27.",
        }

    reports = sorted(directory.rglob("vision-seedbox-poc.json")) if directory.is_dir() else []
    if len(reports) != 1:
        raise ValueError(f"expected one POC report from the licensed smoke attempt; found {len(reports)}")
    report_path = reports[0]
    report = json.loads(report_path.read_text(encoding="utf-8"))
    if not isinstance(report, dict) or report.get("schema_version") != 1:
        raise ValueError("POC report schema is invalid")
    if report.get("production_mask_admitted") is not False:
        raise ValueError("the POC must not admit a mask into the production result")
    photo_sha = report.get("photo_sha256")
    if not isinstance(photo_sha, str) or not re.fullmatch(r"[0-9a-f]{64}", photo_sha):
        raise ValueError("POC report photo SHA is missing or invalid")
    source_sha = report.get("source_sha")
    if not isinstance(source_sha, str) or not re.fullmatch(r"[0-9a-f]{40}", source_sha):
        raise ValueError("POC report source SHA is missing or invalid")
    if not isinstance(report.get("vision_api_revision"), str):
        raise ValueError("POC report API revision is missing")
    for field in ("vision_asset_status_before", "vision_asset_status_after_download"):
        if not isinstance(report.get(field), str) or not report[field]:
            raise ValueError(f"POC report {field} is missing")
    download_status = report.get("vision_asset_download_status")
    if download_status not in {"NOT_REQUIRED_ALREADY_READY", "DOWNLOAD_COMPLETED", "DOWNLOAD_FAILED"}:
        raise ValueError("POC report asset download status is missing or invalid")
    download_duration = report.get("vision_asset_download_duration_ms")
    if not isinstance(download_duration, (int, float)) or isinstance(download_duration, bool) or download_duration < 0:
        raise ValueError("POC report asset download duration is missing or invalid")
    if report.get("download_time_included_in_quality_request_duration") is not False:
        raise ValueError("asset download time must be reported separately from quality request durations")
    download_failure = report.get("vision_asset_download_failure_code")
    if download_status == "DOWNLOAD_FAILED" and not isinstance(download_failure, str):
        raise ValueError("failed asset download is missing its failure code")
    modes = report.get("quality_modes")
    if not isinstance(modes, list):
        raise ValueError("POC report quality modes must be a list")
    by_quality = {mode.get("quality_level"): mode for mode in modes if isinstance(mode, dict)}
    if set(by_quality) != EXPECTED_QUALITIES:
        raise ValueError(f"POC report must contain Fast/Balanced/Accurate; found {sorted(by_quality)}")

    returned_mask_count = 0
    for quality, mode in by_quality.items():
        if not isinstance(mode.get("duration_ms"), (int, float)) or mode["duration_ms"] < 0:
            raise ValueError(f"{quality} request duration is missing or invalid")
        if isinstance(mode.get("status"), str) and mode["status"].startswith("MASK_OUTPUT"):
            returned_mask_count += 1
            for image_field, dimension_fields in (
                ("raw_mask_file", ("mask_width", "mask_height")),
                ("restored_mask_file", ("restored_width", "restored_height")),
                ("overlay_file", ("restored_width", "restored_height")),
            ):
                filename = mode.get(image_field)
                if not isinstance(filename, str) or Path(filename).name != filename:
                    raise ValueError(f"{quality} mask output has an unsafe or missing filename")
                artifact_path = report_path.parent / filename
                if not artifact_path.is_file() or artifact_path.stat().st_size == 0:
                    raise ValueError(f"{quality} mask artifact is missing: {filename}")
                expected_dimensions = tuple(mode.get(field) for field in dimension_fields)
                if png_size(artifact_path) != expected_dimensions:
                    raise ValueError(f"{quality} mask dimensions do not match the report: {filename}")
    if returned_mask_count and report.get("status") != "SEEDBOX_RUNTIME_MASKS_RETURNED":
        raise ValueError("report status does not match the returned mask artifacts")
    if download_status == "DOWNLOAD_FAILED":
        if report.get("status") != "SEEDBOX_ASSET_DOWNLOAD_FAILED":
            raise ValueError("report does not identify the asset download blocker")
        if any(mode.get("status") != "ASSET_DOWNLOAD_FAILED" for mode in by_quality.values()):
            raise ValueError("quality modes must be marked skipped after the asset download failed")
    elif not returned_mask_count and report.get("status") != "THREE_QUALITY_REQUESTS_RAN_NO_MASK_CONFIRMED":
        raise ValueError("report does not clearly state that all three requests ran without a mask")

    request_count = sum(mode.get("status") != "ASSET_DOWNLOAD_FAILED" for mode in by_quality.values())

    return {
        "valid": True,
        "status": report["status"],
        "attempt_id": report.get("attempt_id"),
        "photo_sha256": photo_sha,
        "quality_request_count": request_count,
        "mask_return_count": returned_mask_count,
        "asset_download_status": download_status,
        "asset_download_duration_ms": download_duration,
        "simulator_runtime": simulator_runtime,
        "report_path": report_path.relative_to(directory).as_posix(),
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--simulator-runtime-file", type=Path, required=True)
    args = parser.parse_args()
    try:
        runtime = args.simulator_runtime_file.read_text(encoding="utf-8").strip()
        print(json.dumps(validate(args.directory, runtime), sort_keys=True))
        return 0
    except (OSError, json.JSONDecodeError, TypeError, ValueError) as error:
        print(json.dumps({"valid": False, "reason": str(error)}, sort_keys=True), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
