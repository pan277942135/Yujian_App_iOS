#!/usr/bin/env python3
"""Validate the runtime evidence emitted by the optional iOS 27 SeedBox POC."""

from __future__ import annotations

import argparse
import json
import math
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
    for field in (
        "vision_asset_status_before",
        "vision_asset_status_after_download",
        "vision_asset_status_after_ready_wait",
    ):
        if not isinstance(report.get(field), str) or not report[field]:
            raise ValueError(f"POC report {field} is missing")
    download_status = report.get("vision_asset_download_status")
    if download_status not in {
        "NOT_REQUIRED_ALREADY_READY",
        "DOWNLOAD_COMPLETED",
        "DOWNLOAD_FAILED",
        "ASSET_STATUS_QUERY_TIMEOUT",
        "ASSET_STATUS_QUERY_CANCELLED",
    }:
        raise ValueError("POC report asset download status is missing or invalid")
    download_duration = report.get("vision_asset_download_duration_ms")
    if not isinstance(download_duration, (int, float)) or isinstance(download_duration, bool) or not math.isfinite(download_duration) or download_duration < 0:
        raise ValueError("POC report asset download duration is missing or invalid")
    if report.get("download_time_included_in_quality_request_duration") is not False:
        raise ValueError("asset download time must be reported separately from quality request durations")
    download_failure = report.get("vision_asset_download_failure_code")
    if download_status in {"DOWNLOAD_FAILED", "ASSET_STATUS_QUERY_TIMEOUT", "ASSET_STATUS_QUERY_CANCELLED"} and not isinstance(download_failure, str):
        raise ValueError("failed asset download is missing its failure code")
    ready_wait_duration = report.get("vision_asset_ready_wait_duration_ms")
    if not isinstance(ready_wait_duration, (int, float)) or isinstance(ready_wait_duration, bool) or not math.isfinite(ready_wait_duration) or ready_wait_duration < 0:
        raise ValueError("POC report asset ready wait duration is missing or invalid")
    ready_wait_max = report.get("vision_asset_ready_wait_max_ms", 5_000)
    if not isinstance(ready_wait_max, int) or isinstance(ready_wait_max, bool) or ready_wait_max <= 0:
        raise ValueError("POC report asset ready wait maximum is invalid")
    if ready_wait_duration > ready_wait_max + 250:
        raise ValueError("asset ready wait exceeded its finite timeout")
    status_query_max = report.get("vision_asset_status_query_max_ms")
    if not isinstance(status_query_max, int) or isinstance(status_query_max, bool) or status_query_max <= 0:
        raise ValueError("POC report asset status query maximum is invalid")
    ready_wait_outcome = report.get("vision_asset_ready_wait_outcome")
    if ready_wait_outcome not in {
        "ALREADY_READY",
        "READY_AFTER_DOWNLOAD_OR_POLL",
        "ASSET_ERROR",
        "WAIT_CANCELLED",
        "ASSET_STATUS_QUERY_TIMEOUT",
        "ASSET_NOT_READY_TIMEOUT",
        "NOT_RUN",
    }:
        raise ValueError("POC report asset ready wait outcome is missing or invalid")
    if report.get("vision_asset_status_after_ready_wait") == "ready" and ready_wait_outcome not in {
        "ALREADY_READY",
        "READY_AFTER_DOWNLOAD_OR_POLL",
        "WAIT_CANCELLED",
    }:
        raise ValueError("ready asset status does not match the wait outcome")
    status_timeline = report.get("vision_asset_status_timeline")
    if not isinstance(status_timeline, list) or not status_timeline:
        raise ValueError("POC report asset status timeline is missing")
    last_elapsed = -1.0
    for entry in status_timeline:
        if not isinstance(entry, dict) or not isinstance(entry.get("phase"), str) or not isinstance(entry.get("status"), str):
            raise ValueError("asset status timeline contains an invalid entry")
        if entry.get("query_outcome") not in {"RETURNED", "TIMED_OUT", "CANCELLED"}:
            raise ValueError("asset status timeline query outcome is invalid")
        if entry["query_outcome"] in {"TIMED_OUT", "CANCELLED"} and entry["status"] != "unknown":
            raise ValueError("incomplete asset status query must report an unknown status")
        query_started = entry.get("query_started")
        if not isinstance(query_started, bool):
            raise ValueError("asset status timeline query_started flag is invalid")
        query_duration = entry.get("query_duration_ms")
        if query_started:
            if not isinstance(query_duration, (int, float)) or isinstance(query_duration, bool) or not math.isfinite(query_duration) or query_duration < 0:
                raise ValueError("asset status query duration is missing or invalid")
            if query_duration > status_query_max + 250:
                raise ValueError("asset status query exceeded its per-query deadline")
        elif query_duration is not None:
            raise ValueError("asset status timeline reports a duration for a query that did not start")
        elapsed = entry.get("elapsed_ms")
        if not isinstance(elapsed, (int, float)) or isinstance(elapsed, bool) or not math.isfinite(elapsed) or elapsed < last_elapsed:
            raise ValueError("asset status timeline elapsed time is invalid")
        last_elapsed = elapsed
    if ready_wait_outcome == "ASSET_STATUS_QUERY_TIMEOUT" and not any(
        entry.get("query_outcome") == "TIMED_OUT" for entry in status_timeline
    ):
        raise ValueError("asset status query timeout is missing timed out query evidence")
    vision_failures = report.get("vision_failures")
    if not isinstance(vision_failures, list) or any(not isinstance(item, dict) for item in vision_failures):
        raise ValueError("POC report Vision failure details are invalid")

    modes = report.get("quality_modes")
    if not isinstance(modes, list):
        raise ValueError("POC report quality modes must be a list")
    by_quality = {mode.get("quality_level"): mode for mode in modes if isinstance(mode, dict)}
    if set(by_quality) != EXPECTED_QUALITIES:
        raise ValueError(f"POC report must contain Fast/Balanced/Accurate; found {sorted(by_quality)}")

    returned_mask_count = 0
    quality_request_count = 0
    for quality, mode in by_quality.items():
        duration = mode.get("duration_ms")
        if not isinstance(duration, (int, float)) or isinstance(duration, bool) or not math.isfinite(duration) or duration < 0:
            raise ValueError(f"{quality} request duration is missing or invalid")
        status = mode.get("status")
        if not isinstance(status, str) or not status:
            raise ValueError(f"{quality} request status is missing")
        if not status.startswith("SKIPPED_") and status != "ASSET_DOWNLOAD_FAILED":
            quality_request_count += 1
        elif duration != 0:
            raise ValueError(f"{quality} skipped request must have zero duration")
        if status.startswith("MASK_OUTPUT"):
            returned_mask_count += 1
            _validate_mask_artifacts(report_path.parent, mode, quality)

    foreground = report.get("foreground_instance_mask")
    foreground_mask_count = 0
    foreground_status = "NOT_RUN"
    if not isinstance(foreground, dict):
        raise ValueError("foreground instance mask evidence is missing")
    if foreground.get("provider_id") != "VNGenerateForegroundInstanceMaskRequest":
        raise ValueError("foreground instance mask provider identity is invalid")
    foreground_status = foreground.get("status")
    if not isinstance(foreground_status, str) or not foreground_status:
        raise ValueError("foreground instance mask status is missing")
    if not isinstance(foreground.get("api_revision"), int) or isinstance(foreground.get("api_revision"), bool):
        raise ValueError("foreground instance mask API revision is invalid")
    instance_count = foreground.get("instance_count")
    if not isinstance(instance_count, int) or isinstance(instance_count, bool) or instance_count < 0:
        raise ValueError("foreground instance count is invalid")
    if foreground_status.startswith("MASK_OUTPUT"):
        foreground_mask_count = 1
        if instance_count < 1:
            raise ValueError("foreground mask was returned without an instance")
        overlap = foreground.get("detector_bbox_overlap_iou")
        if not isinstance(overlap, (int, float)) or isinstance(overlap, bool) or not math.isfinite(overlap) or overlap <= 0:
            raise ValueError("foreground mask was not positively associated with the detector box")
        _validate_mask_artifacts(report_path.parent, foreground, "foreground instance")
    if foreground.get("production_mask_admitted") is not False:
        raise ValueError("diagnostic foreground mask must not be admitted into production")

    cancelled = (
        ready_wait_outcome == "WAIT_CANCELLED"
        or download_status == "ASSET_STATUS_QUERY_CANCELLED"
        or any(entry.get("query_outcome") == "CANCELLED" for entry in status_timeline)
        or foreground_status == "CANCELLED"
        or any(mode.get("status") == "SKIPPED_CANCELLED" for mode in by_quality.values())
    )
    if not foreground_mask_count and not returned_mask_count:
        if cancelled and report.get("status") != "SEEDBOX_CANCELLED":
            raise ValueError("cancelled Vision POC must identify cancellation in its report status")
        if not cancelled and report.get("status") == "SEEDBOX_CANCELLED":
            raise ValueError("Vision POC reports cancellation without cancellation evidence")

    if download_status != "DOWNLOAD_FAILED" and report.get("vision_asset_status_after_ready_wait") != "ready":
        attempted_qualities = [
            quality for quality, mode in by_quality.items()
            if mode.get("status") != "ASSET_DOWNLOAD_FAILED" and not str(mode.get("status", "")).startswith("SKIPPED_")
        ]
        if attempted_qualities:
            raise ValueError("quality requests were issued while Vision assets stayed unready")
    if download_status == "DOWNLOAD_FAILED":
        if any(mode.get("status") != "ASSET_DOWNLOAD_FAILED" for mode in by_quality.values()):
            raise ValueError("quality modes must be marked skipped after the asset download failed")
    if foreground_mask_count and report.get("status") != "FOREGROUND_INSTANCE_MASK_RETURNED":
        raise ValueError("report status does not identify the foreground instance mask")
    if not foreground_mask_count and returned_mask_count and report.get("status") != "SEEDBOX_RUNTIME_MASKS_RETURNED":
        raise ValueError("report status does not match the SeedBox mask artifacts")
    if not foreground_mask_count and not returned_mask_count:
        if cancelled:
            if report.get("status") != "SEEDBOX_CANCELLED":
                raise ValueError("cancelled Vision POC status is invalid")
        elif download_status == "DOWNLOAD_FAILED":
            if report.get("status") != "SEEDBOX_ASSET_DOWNLOAD_FAILED":
                raise ValueError("report does not identify the asset download blocker")
        elif report.get("vision_asset_status_after_ready_wait") != "ready":
            expected = "SEEDBOX_ASSET_NOT_READY_ONE_PROBE_FAILED" if quality_request_count else "SEEDBOX_ASSET_NOT_READY"
            if report.get("status") != expected:
                raise ValueError("report does not identify the unready Vision asset state")
        elif quality_request_count != 3 or report.get("status") != "THREE_QUALITY_REQUESTS_RAN_NO_MASK_CONFIRMED":
            raise ValueError("ready assets without a mask must record all three quality requests")

    return {
        "valid": True,
        "status": report["status"],
        "attempt_id": report.get("attempt_id"),
        "photo_sha256": photo_sha,
        "quality_request_count": quality_request_count,
        "mask_return_count": returned_mask_count,
        "foreground_mask_return_count": foreground_mask_count,
        "foreground_instance_mask_status": foreground_status,
        "asset_download_status": download_status,
        "asset_download_duration_ms": download_duration,
        "asset_status_after_wait": report["vision_asset_status_after_ready_wait"],
        "asset_ready_wait_duration_ms": ready_wait_duration,
        "asset_ready_wait_outcome": ready_wait_outcome,
        "vision_failure_count": len(vision_failures),
        "simulator_runtime": simulator_runtime,
        "report_path": report_path.relative_to(directory).as_posix(),
    }


def _validate_mask_artifacts(directory: Path, mode: dict, name: str) -> None:
    for image_field, dimension_fields in (
        ("raw_mask_file", ("mask_width", "mask_height")),
        ("restored_mask_file", ("restored_width", "restored_height")),
        ("overlay_file", ("restored_width", "restored_height")),
    ):
        filename = mode.get(image_field)
        if not isinstance(filename, str) or Path(filename).name != filename:
            raise ValueError(f"{name} mask output has an unsafe or missing filename")
        artifact_path = directory / filename
        if not artifact_path.is_file() or artifact_path.stat().st_size == 0:
            raise ValueError(f"{name} mask artifact is missing: {filename}")
        expected_dimensions = tuple(mode.get(field) for field in dimension_fields)
        if png_size(artifact_path) != expected_dimensions:
            raise ValueError(f"{name} mask dimensions do not match the report: {filename}")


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
