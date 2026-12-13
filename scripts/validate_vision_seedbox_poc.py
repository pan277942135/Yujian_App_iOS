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
READY_WAIT_MAX_MS = 120_000


def png_size(path: Path) -> tuple[int, int]:
    width, height, _, _, _, _ = _read_png(path)
    return width, height


def png_foreground_pixel_count(path: Path, threshold: int = 128) -> int:
    width, height, bit_depth, color_type, interlace, compressed = _read_png(path)
    channels_by_color_type = {0: 1, 2: 3, 4: 2, 6: 4}
    channels = channels_by_color_type.get(color_type)
    if bit_depth != 8 or channels is None or interlace != 0:
        raise ValueError(f"mask PNG format cannot be verified at pixel level: {path.name}")

    bytes_per_pixel = channels
    row_bytes = width * bytes_per_pixel
    try:
        pixels = zlib.decompress(compressed)
    except zlib.error as error:
        raise ValueError(f"mask PNG image data cannot be decompressed: {path.name}") from error
    if len(pixels) != height * (row_bytes + 1):
        raise ValueError(f"mask PNG scanline data is incomplete: {path.name}")

    def paeth(a: int, b: int, c: int) -> int:
        estimate = a + b - c
        distance_a = abs(estimate - a)
        distance_b = abs(estimate - b)
        distance_c = abs(estimate - c)
        if distance_a <= distance_b and distance_a <= distance_c:
            return a
        if distance_b <= distance_c:
            return b
        return c

    previous = bytearray(row_bytes)
    foreground_count = 0
    offset = 0
    for _ in range(height):
        filter_type = pixels[offset]
        offset += 1
        filtered = pixels[offset:offset + row_bytes]
        offset += row_bytes
        row = bytearray(row_bytes)
        if filter_type > 4:
            raise ValueError(f"mask PNG uses an unknown scanline filter: {path.name}")
        for index, value in enumerate(filtered):
            left = row[index - bytes_per_pixel] if index >= bytes_per_pixel else 0
            above = previous[index]
            upper_left = previous[index - bytes_per_pixel] if index >= bytes_per_pixel else 0
            if filter_type == 1:
                value += left
            elif filter_type == 2:
                value += above
            elif filter_type == 3:
                value += (left + above) // 2
            elif filter_type == 4:
                value += paeth(left, above, upper_left)
            row[index] = value & 0xFF

        for x in range(width):
            start = x * bytes_per_pixel
            if color_type in {0, 4}:
                luminance = row[start]
            else:
                red, green, blue = row[start:start + 3]
                luminance = (299 * red + 587 * green + 114 * blue + 500) // 1_000
            if luminance >= threshold:
                foreground_count += 1
        previous = row
    return foreground_count


def _read_png(path: Path) -> tuple[int, int, int, int, int, bytes]:
    data = path.read_bytes()
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError(f"mask artifact is not a PNG: {path.name}")
    offset = 8
    header = None
    compressed_parts = []
    saw_end = False
    saw_image_data = False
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
            if length != 13 or header is not None:
                raise ValueError(f"PNG IHDR is invalid: {path.name}")
            header = struct.unpack(">IIBBBBB", chunk_data)
        elif chunk_type == b"IDAT":
            saw_image_data = True
            compressed_parts.append(chunk_data)
        elif chunk_type == b"IEND":
            saw_end = True
            offset = end + 4
            break
        offset = end + 4
    if not saw_end or offset != len(data) or not saw_image_data or header is None:
        raise ValueError(f"PNG structure is incomplete: {path.name}")
    width, height, bit_depth, color_type, compression, filtering, interlace = header
    if width <= 0 or height <= 0:
        raise ValueError(f"PNG dimensions are invalid: {path.name}")
    if compression != 0 or filtering != 0:
        raise ValueError(f"PNG compression or filter method is invalid: {path.name}")
    return width, height, bit_depth, color_type, interlace, b"".join(compressed_parts)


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
    if report.get("vision_asset_ready_wait_clock") != "ProcessInfo.systemUptime":
        raise ValueError("asset readiness wait must use the monotonic ProcessInfo.systemUptime clock")
    if report.get("vision_asset_status_queries_allow_overlap") is not False:
        raise ValueError("Vision asset status queries must be serialized")
    if report.get("seedbox_quality_policy") != "ONE_FAST_REQUEST":
        raise ValueError("SeedBox validation must run at most one Fast request")
    download_failure = report.get("vision_asset_download_failure_code")
    if download_status in {"DOWNLOAD_FAILED", "ASSET_STATUS_QUERY_TIMEOUT", "ASSET_STATUS_QUERY_CANCELLED"} and not isinstance(download_failure, str):
        raise ValueError("failed asset download is missing its failure code")
    ready_wait_duration = report.get("vision_asset_ready_wait_duration_ms")
    if not isinstance(ready_wait_duration, (int, float)) or isinstance(ready_wait_duration, bool) or not math.isfinite(ready_wait_duration) or ready_wait_duration < 0:
        raise ValueError("POC report asset ready wait duration is missing or invalid")
    ready_wait_max = report.get("vision_asset_ready_wait_max_ms", READY_WAIT_MAX_MS)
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
    status_query_terminal = False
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
        if status_query_terminal:
            raise ValueError("asset status timeline continued after a timeout or cancellation")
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
        if entry["query_outcome"] in {"TIMED_OUT", "CANCELLED"}:
            status_query_terminal = True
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
        if status == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY":
            returned_mask_count += 1
            _validate_mask_artifacts(report_path.parent, mode, quality)
        elif status.startswith("MASK_OUTPUT"):
            raise ValueError(f"{quality} Vision output did not produce a verified mask artifact")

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
    foreground_request_max = report.get("foreground_instance_request_max_ms")
    if not isinstance(foreground_request_max, int) or isinstance(foreground_request_max, bool) or foreground_request_max <= 0:
        raise ValueError("foreground instance request maximum is invalid")
    foreground_request_count = report.get("foreground_instance_request_count")
    if not isinstance(foreground_request_count, int) or isinstance(foreground_request_count, bool) or foreground_request_count not in {0, 1}:
        raise ValueError("foreground instance request count must be zero or one")
    if foreground.get("request_started") is not (foreground_request_count == 1):
        raise ValueError("foreground instance request count does not match its start record")
    foreground_duration = foreground.get("request_duration_ms")
    if foreground_request_count:
        if not isinstance(foreground_duration, (int, float)) or isinstance(foreground_duration, bool) or not math.isfinite(foreground_duration) or foreground_duration < 0:
            raise ValueError("foreground instance request duration is missing or invalid")
        if foreground_duration > foreground_request_max + 250:
            raise ValueError("foreground instance request exceeded its finite timeout")
    instance_count = foreground.get("instance_count")
    if not isinstance(instance_count, int) or isinstance(instance_count, bool) or instance_count < 0:
        raise ValueError("foreground instance count is invalid")
    if foreground_status == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY":
        foreground_mask_count = 1
        if instance_count < 1:
            raise ValueError("foreground mask was returned without an instance")
        overlap = foreground.get("detector_bbox_overlap_iou")
        if not isinstance(overlap, (int, float)) or isinstance(overlap, bool) or not math.isfinite(overlap) or overlap <= 0:
            raise ValueError("foreground mask was not positively associated with the detector box")
        foreground_pixels = foreground.get("foreground_pixel_count")
        if not isinstance(foreground_pixels, int) or isinstance(foreground_pixels, bool) or foreground_pixels <= 0:
            raise ValueError("foreground mask did not contain verified nonzero pixels")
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
        if by_quality["fast"].get("status") != "ASSET_DOWNLOAD_FAILED":
            raise ValueError("the Fast request must identify the asset download blocker")
        if any(not str(by_quality[quality].get("status", "")).startswith("SKIPPED_") for quality in ("balanced", "accurate")):
            raise ValueError("Balanced and Accurate must be skipped after the asset download failed")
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
        elif quality_request_count != 1 or report.get("status") != "FAST_REQUEST_RAN_NO_MASK_CONFIRMED":
            raise ValueError("ready assets without a mask must record exactly one Fast request")

    if quality_request_count > 1:
        raise ValueError("the Vision POC issued more than one SeedBox quality request")
    if report.get("vision_asset_status_after_ready_wait") == "ready" and not cancelled and download_status != "DOWNLOAD_FAILED":
        if quality_request_count != 1:
            raise ValueError("ready assets must issue exactly one Fast request")
    elif quality_request_count:
        raise ValueError("SeedBox quality requests were issued before assets were ready")
    if foreground_status != "PRIOR_REQUEST_UNRESOLVED" and not cancelled and foreground_request_count != 1:
        raise ValueError("the independent foreground instance provider was not run exactly once")

    for quality, mode in by_quality.items():
        if quality != "fast" and not str(mode.get("status", "")).startswith("SKIPPED_"):
            raise ValueError(f"{quality} must be skipped under the single Fast request policy")
    fast_mode = by_quality["fast"]
    if report.get("vision_asset_status_after_ready_wait") == "ready" and not cancelled and fast_mode.get("status", "").startswith("SKIPPED_"):
        raise ValueError("the ready SeedBox asset did not run its single Fast request")

    return {
        "valid": True,
        "status": report["status"],
        "attempt_id": report.get("attempt_id"),
        "photo_sha256": photo_sha,
        "quality_request_count": quality_request_count,
        "mask_return_count": returned_mask_count,
        "foreground_mask_return_count": foreground_mask_count,
        "foreground_instance_mask_status": foreground_status,
        "foreground_instance_request_count": foreground_request_count,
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
    foreground_pixels = mode.get("foreground_pixel_count")
    restored_width = mode.get("restored_width")
    restored_height = mode.get("restored_height")
    if not isinstance(foreground_pixels, int) or isinstance(foreground_pixels, bool) or foreground_pixels <= 0:
        raise ValueError(f"{name} mask has no verified foreground pixels")
    if foreground_pixels > restored_width * restored_height:
        raise ValueError(f"{name} foreground pixel count exceeds the restored image dimensions")
    area_ratio = mode.get("foreground_area_ratio")
    actual_area_ratio = foreground_pixels / (restored_width * restored_height)
    if not isinstance(area_ratio, (int, float)) or isinstance(area_ratio, bool) or not math.isfinite(area_ratio):
        raise ValueError(f"{name} foreground area ratio is missing or invalid")
    if abs(area_ratio - actual_area_ratio) > 1e-9:
        raise ValueError(f"{name} foreground pixel count does not match its reported area ratio")
    actual_foreground_pixels = png_foreground_pixel_count(directory / mode["restored_mask_file"])
    if actual_foreground_pixels != foreground_pixels:
        raise ValueError(f"{name} foreground pixel count does not match the restored Mask PNG pixels")
    if actual_foreground_pixels == restored_width * restored_height:
        raise ValueError(f"{name} restored Mask PNG covers the entire image and has no fish-specific contour")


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
