#!/usr/bin/env python3
"""Validate a photo-free recognition Evidence ZIP produced by the iOS app."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import struct
import sys
import zipfile
import zlib


REQUIRED = {
    "manifest.json",
    "build_identity.json",
    "environment.json",
    "model_identity.json",
    "recognition_timing.jsonl",
    "detector_summary.json",
    "classifier_summary.json",
    "bbox_contract.json",
    "mask_summary.json",
    "vision_seedbox_diagnostics.json",
    "result_summary.json",
    "memory_samples.jsonl",
    "failures.json",
}
REQUIRED_TIMING_STAGES = {
    "RECOGNITION_ATTEMPT_START",
    "DETECTOR_INFERENCE",
    "DETECTOR_OUTPUT_READY",
    "CLASSIFIER_INFERENCE",
    "CLASSIFIER_OUTPUT_READY",
    "RESULT_FORM_READY",
    "RESULT_FORM_INTERACTIVE",
    "CATCH_SAVE",
    "CATCH_READBACK",
}


def read_json(archive: zipfile.ZipFile, name: str) -> dict:
    value = json.loads(archive.read(name))
    if not isinstance(value, dict):
        raise ValueError(f"{name} must contain a JSON object")
    return value


def validate_png(data: bytes, name: str, foreground_threshold: int = 128) -> tuple[int, int, int, int]:
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError(f"Foreground Instance artifact is not a PNG: {name}")
    offset = 8
    header = None
    saw_idat = False
    saw_iend = False
    idat_parts = []
    while offset + 12 <= len(data):
        length = struct.unpack_from(">I", data, offset)[0]
        offset += 4
        chunk_type = data[offset:offset + 4]
        offset += 4
        end = offset + length
        if end + 4 > len(data):
            raise ValueError(f"Foreground Instance PNG chunk is truncated: {name}")
        chunk_data = data[offset:end]
        expected_crc = struct.unpack_from(">I", data, end)[0]
        if zlib.crc32(chunk_type + chunk_data) & 0xFFFFFFFF != expected_crc:
            raise ValueError(f"Foreground Instance PNG CRC failed: {name}")
        if chunk_type == b"IHDR":
            if length != 13 or header is not None:
                raise ValueError(f"Foreground Instance PNG IHDR is invalid: {name}")
            header = struct.unpack(">IIBBBBB", chunk_data)
        elif chunk_type == b"IDAT":
            saw_idat = True
            idat_parts.append(chunk_data)
        elif chunk_type == b"IEND":
            if length != 0:
                raise ValueError(f"Foreground Instance PNG IEND is invalid: {name}")
            saw_iend = True
            offset = end + 4
            break
        offset = end + 4
    if not saw_iend or offset != len(data) or not saw_idat or header is None:
        raise ValueError(f"Foreground Instance PNG structure is incomplete: {name}")
    width, height, bit_depth, color_type, compression, filtering, interlace = header
    if width <= 0 or height <= 0 or bit_depth != 8 or color_type not in {0, 2, 4, 6}:
        raise ValueError(f"Foreground Instance PNG dimensions or pixel format are invalid: {name}")
    if compression != 0 or filtering != 0 or interlace != 0:
        raise ValueError(f"Foreground Instance PNG encoding is invalid: {name}")
    channels = {0: 1, 2: 3, 4: 2, 6: 4}[color_type]
    row_bytes = width * channels
    try:
        compressed = zlib.decompress(b"".join(idat_parts))
    except zlib.error as error:
        raise ValueError(f"Foreground Instance PNG pixels cannot be decoded: {name}") from error
    if len(compressed) != (row_bytes + 1) * height:
        raise ValueError(f"Foreground Instance PNG pixel stream length is invalid: {name}")

    prior = bytearray(row_bytes)
    offset = 0
    foreground_count = 0
    for y in range(height):
        filter_type = compressed[offset]
        offset += 1
        encoded = compressed[offset:offset + row_bytes]
        offset += row_bytes
        row = bytearray(row_bytes)
        for x, value in enumerate(encoded):
            left = row[x - channels] if x >= channels else 0
            above = prior[x]
            upper_left = prior[x - channels] if x >= channels else 0
            if filter_type == 0:
                predictor = 0
            elif filter_type == 1:
                predictor = left
            elif filter_type == 2:
                predictor = above
            elif filter_type == 3:
                predictor = (left + above) // 2
            elif filter_type == 4:
                p = left + above - upper_left
                pa = abs(p - left)
                pb = abs(p - above)
                pc = abs(p - upper_left)
                predictor = left if pa <= pb and pa <= pc else (above if pb <= pc else upper_left)
            else:
                raise ValueError(f"Foreground Instance PNG uses an invalid filter: {name}")
            row[x] = (value + predictor) & 0xFF
        for x in range(width):
            pixel = x * channels
            if color_type == 0:
                intensity = row[pixel]
                is_foreground = intensity >= foreground_threshold
            elif color_type == 2:
                intensity = (299 * row[pixel] + 587 * row[pixel + 1] + 114 * row[pixel + 2] + 500) // 1_000
                is_foreground = intensity >= foreground_threshold
            elif color_type == 4:
                is_foreground = row[pixel + 1] >= foreground_threshold
            else:
                is_foreground = row[pixel + 3] >= foreground_threshold
            if is_foreground:
                foreground_count += 1
        prior = row
    return width, height, color_type, foreground_count


def validate(path: Path) -> dict:
    with zipfile.ZipFile(path) as archive:
        corrupt_member = archive.testzip()
        if corrupt_member is not None:
            raise ValueError(f"CRC check failed for {corrupt_member}")
        names = set(archive.namelist())
        missing = REQUIRED - names
        if missing:
            raise ValueError(f"Evidence is missing required files: {sorted(missing)}")
        forbidden_extensions = {".jpg", ".jpeg", ".heic", ".tif", ".tiff"}
        for name in names:
            suffix = Path(name).suffix.lower()
            allowed_diagnostic_png = (
                name.startswith("vision_foreground_instance/")
                or name.startswith("visionkit_subject_lift/")
            ) and suffix == ".png"
            if suffix in forbidden_extensions or (suffix == ".png" and not allowed_diagnostic_png):
                raise ValueError("Original or unrecognized derived image content must not be included")
        extra = names - REQUIRED
        if any(
            name not in {"vision_foreground_instance_poc.json", "visionkit_subject_lift_poc.json"}
            and not (
                (name.startswith("vision_foreground_instance/") or name.startswith("visionkit_subject_lift/"))
                and Path(name).suffix.lower() == ".png"
            )
            for name in extra
        ):
            raise ValueError(f"Evidence includes unrecognized files: {sorted(extra)}")

        manifest = read_json(archive, "manifest.json")
        attempt_id = manifest.get("attempt_id")
        if not isinstance(attempt_id, str) or not attempt_id:
            raise ValueError("manifest attempt_id is missing")
        privacy = manifest.get("privacy", {})
        for key in (
            "original_photo_included",
            "photo_tensor_included",
            "location_text_included",
            "story_text_included",
        ):
            if privacy.get(key) is not False:
                raise ValueError(f"manifest privacy field {key} must be false")

        payload_manifest = {
            entry["path"]: entry
            for entry in manifest.get("files", [])
            if isinstance(entry, dict) and isinstance(entry.get("path"), str)
        }
        if set(payload_manifest) != names - {"manifest.json"}:
            raise ValueError("manifest file inventory does not match the archive contract")
        for name in names - {"manifest.json"}:
            if name not in payload_manifest:
                raise ValueError(f"manifest does not list {name}")
            contents = archive.read(name)
            entry = payload_manifest[name]
            if entry.get("size_bytes") != len(contents):
                raise ValueError(f"manifest size mismatch for {name}")
            if entry.get("sha256") != hashlib.sha256(contents).hexdigest():
                raise ValueError(f"manifest SHA-256 mismatch for {name}")

        timings = [json.loads(line) for line in archive.read("recognition_timing.jsonl").splitlines() if line.strip()]
        if not timings:
            raise ValueError("timing JSONL is empty")
        if any(record.get("attempt_id", "").lower() != attempt_id.lower() for record in timings):
            raise ValueError("timing records contain a different attempt")
        stages = {record.get("stage") for record in timings}
        missing_stages = REQUIRED_TIMING_STAGES - stages
        if missing_stages:
            raise ValueError(f"attempt timing is missing required stages: {sorted(missing_stages)}")

        detector = read_json(archive, "detector_summary.json")
        classifier = read_json(archive, "classifier_summary.json")
        bbox = read_json(archive, "bbox_contract.json")
        result = read_json(archive, "result_summary.json")
        mask = read_json(archive, "mask_summary.json")
        vision = read_json(archive, "vision_seedbox_diagnostics.json")
        foreground = (
            read_json(archive, "vision_foreground_instance_poc.json")
            if "vision_foreground_instance_poc.json" in names
            else {}
        )
        visionkit = (
            read_json(archive, "visionkit_subject_lift_poc.json")
            if "visionkit_subject_lift_poc.json" in names
            else {}
        )
        photo_sha = manifest.get("photo_sha256")
        if not isinstance(photo_sha, str) or vision.get("photo_sha256") != photo_sha:
            raise ValueError("Vision diagnostics do not belong to the exported photo")
        vision_attempt_id = vision.get("attempt_id")
        if not isinstance(vision_attempt_id, str) or vision_attempt_id.lower() != attempt_id.lower():
            raise ValueError("Vision diagnostics contain a different attempt")
        if vision.get("schema_version") != 1:
            raise ValueError("Vision diagnostics schema version is invalid")
        if foreground:
            if foreground.get("schema_version") != 1:
                raise ValueError("Foreground Instance diagnostics schema version is invalid")
            if foreground.get("attempt_id", "").lower() != attempt_id.lower():
                raise ValueError("Foreground Instance diagnostics contain a different attempt")
            if foreground.get("photo_sha256") != photo_sha:
                raise ValueError("Foreground Instance diagnostics do not belong to the exported photo")
            if foreground.get("production_mask_admitted") is not False:
                raise ValueError("Foreground Instance diagnostics must not admit a production mask")
        foreground_artifacts = foreground.get("artifact_files", [])
        if not isinstance(foreground_artifacts, list):
            raise ValueError("Foreground Instance artifact inventory must be a list")
        expected_foreground_pngs = set()
        for artifact in foreground_artifacts:
            if not isinstance(artifact, dict):
                raise ValueError("Foreground Instance artifact metadata is invalid")
            name = artifact.get("name")
            if not isinstance(name, str) or not name.startswith("foreground-instance-") or not name.endswith(".png") or Path(name).name != name:
                raise ValueError("Foreground Instance artifact path is invalid")
            archive_name = f"vision_foreground_instance/{name}"
            if archive_name not in names:
                raise ValueError(f"Foreground Instance artifact is missing from ZIP: {name}")
            contents = archive.read(archive_name)
            if artifact.get("size_bytes") != len(contents):
                raise ValueError(f"Foreground Instance artifact size mismatch: {name}")
            if artifact.get("sha256") != hashlib.sha256(contents).hexdigest():
                raise ValueError(f"Foreground Instance artifact SHA-256 mismatch: {name}")
            png_width, png_height, png_color_type, foreground_pixels = validate_png(contents, name)
            if name == foreground.get("restored_alpha_mask_file"):
                if png_color_type not in {4, 6}:
                    raise ValueError("restored foreground Mask PNG must preserve an alpha channel")
                if (png_width, png_height) != (
                    foreground.get("source_image_width"),
                    foreground.get("source_image_height"),
                ):
                    raise ValueError("restored foreground Mask dimensions do not match the original image")
                if foreground_pixels != foreground.get("mask_pixel_count"):
                    raise ValueError("restored foreground Mask pixels do not match the diagnostic count")
            expected_foreground_pngs.add(archive_name)
        actual_foreground_pngs = {name for name in names if name.startswith("vision_foreground_instance/")}
        if actual_foreground_pngs != expected_foreground_pngs:
            raise ValueError("Foreground Instance PNG inventory does not match its report")

        expected_visionkit_pngs = set()
        if visionkit:
            if visionkit.get("schema_version") != 1:
                raise ValueError("VisionKit Subject Lift diagnostics schema version is invalid")
            if visionkit.get("attempt_id", "").lower() != attempt_id.lower():
                raise ValueError("VisionKit Subject Lift diagnostics contain a different attempt")
            if visionkit.get("photo_sha256") != photo_sha:
                raise ValueError("VisionKit Subject Lift diagnostics do not belong to the exported photo")
            if visionkit.get("production_mask_admitted") is not False:
                raise ValueError("VisionKit Subject Lift diagnostics must not admit a production mask")
            association = visionkit.get("automatic_subject_association")
            if isinstance(association, dict) and association.get("production_association_admitted") is not False:
                raise ValueError("VisionKit subject association must remain diagnostic-only")

            image_specs = (
                (
                    "selected_subject_image_file",
                    "selected_subject_image_sha256",
                    "selected_subject_image_pixel_size",
                    "alpha_statistics",
                    "subject-selected.png",
                    "selected subject PNG",
                ),
                (
                    "restored_mask_file",
                    "restored_mask_sha256",
                    "restored_mask_size",
                    None,
                    "restored-original-alpha-mask.png",
                    "restored original Mask PNG",
                ),
            )
            for file_key, hash_key, size_key, stats_key, expected_name, description in image_specs:
                filename = visionkit.get(file_key)
                expected_sha = visionkit.get(hash_key)
                if filename is None and expected_sha is None:
                    continue
                if filename != expected_name or not isinstance(expected_sha, str):
                    raise ValueError(f"VisionKit {description} metadata is invalid")
                archive_name = f"visionkit_subject_lift/{filename}"
                if archive_name not in names:
                    raise ValueError(f"VisionKit {description} is missing from ZIP")
                contents = archive.read(archive_name)
                if hashlib.sha256(contents).hexdigest() != expected_sha:
                    raise ValueError(f"VisionKit {description} SHA-256 mismatch")
                width, height, color_type, nonzero_alpha_pixels = validate_png(
                    contents,
                    filename,
                    foreground_threshold=1,
                )
                if color_type not in {4, 6}:
                    raise ValueError(f"VisionKit {description} must preserve alpha")
                size = visionkit.get(size_key)
                if not isinstance(size, dict) or (width, height) != (size.get("width"), size.get("height")):
                    raise ValueError(f"VisionKit {description} dimensions do not match the report")
                if stats_key:
                    stats = visionkit.get(stats_key)
                    reported_count = stats.get("non_transparent_pixel_count") if isinstance(stats, dict) else None
                else:
                    reported_count = visionkit.get("restored_mask_pixel_count")
                if nonzero_alpha_pixels != reported_count:
                    raise ValueError(f"VisionKit {description} alpha count does not match the report")
                expected_visionkit_pngs.add(archive_name)

        actual_visionkit_pngs = {name for name in names if name.startswith("visionkit_subject_lift/")}
        if actual_visionkit_pngs != expected_visionkit_pngs:
            raise ValueError("VisionKit Subject Lift PNG inventory does not match its report")
        if privacy.get("vision_mask_images_included") is not bool(actual_foreground_pngs or actual_visionkit_pngs):
            raise ValueError("manifest vision mask image privacy flag does not match the ZIP contents")
        expected_subject_png = "visionkit_subject_lift/subject-selected.png" in expected_visionkit_pngs
        if "visionkit_subject_image_included" in privacy and privacy.get("visionkit_subject_image_included") is not expected_subject_png:
            raise ValueError("manifest VisionKit subject image privacy flag does not match the ZIP contents")
        if vision.get("production_mask_admitted") is not False or mask.get("production_mask_admitted") is not False:
            raise ValueError("Vision QA evidence must not admit a production mask")
        if mask.get("bbox_used_as_mask") is not False:
            raise ValueError("a detector BBOX must not be exported as a mask")
        if detector.get("status") != "EXECUTED" or not detector.get("input_tensor_sha256") or not detector.get("output_tensor_sha256"):
            raise ValueError("ONNX detector evidence is incomplete")
        if classifier.get("status") != "EXECUTED" or classifier.get("output_tensor_shape") != [1, 15]:
            raise ValueError("TFLite classifier evidence is incomplete")
        if len(classifier.get("output_logits", [])) != 15:
            raise ValueError("classifier evidence must contain all 15 logits")
        if bbox.get("status") != "ready":
            raise ValueError(f"the smoke fixture did not pass the single-fish gate: {bbox.get('status')}")
        if result.get("save_status") != "READBACK_CONFIRMED":
            raise ValueError("the catch was not confirmed by local readback")
        catch_readback = result.get("saved_catch_readback")
        if not isinstance(catch_readback, dict) or catch_readback.get("attempt_id", "").lower() != attempt_id.lower():
            raise ValueError("saved catch readback does not belong to the exported attempt")
        quality_modes = vision.get("quality_modes", [])
        foreground_mask = vision.get("foreground_instance_mask", {})
        seedbox_mask_emitted = any(
            isinstance(mode, dict) and mode.get("status") == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY"
            for mode in quality_modes
        ) or (
            isinstance(foreground_mask, dict)
            and foreground_mask.get("status") == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY"
        )
        foreground_candidate_emitted = (
            isinstance(foreground.get("mask_pixel_count"), int)
            and foreground.get("mask_pixel_count", 0) > 0
            and foreground.get("failure_code") is None
            and foreground.get("restored_alpha_mask_file") == "foreground-instance-restored-alpha-mask.png"
            and "vision_foreground_instance/foreground-instance-restored-alpha-mask.png" in expected_foreground_pngs
        )
        visionkit_original_mask_emitted = (
            "visionkit_subject_lift/restored-original-alpha-mask.png" in expected_visionkit_pngs
        )
        expected_mask_emitted = seedbox_mask_emitted or foreground_candidate_emitted or visionkit_original_mask_emitted
        if mask.get("mask_emitted") is not expected_mask_emitted:
            raise ValueError("mask summary does not match the real Vision diagnostic output")
        if visionkit and mask.get("visionkit_original_mask_candidate_generated") is not visionkit_original_mask_emitted:
            raise ValueError("VisionKit original Mask summary does not match the ZIP contents")

        memory_lines = [json.loads(line) for line in archive.read("memory_samples.jsonl").splitlines() if line.strip()]
        if not memory_lines or any(sample.get("attempt_id", "").lower() != attempt_id.lower() for sample in memory_lines):
            raise ValueError("memory diagnostics are missing or include a different attempt")

        return {
            "valid": True,
            "attempt_id": attempt_id,
            "timing_record_count": len(timings),
            "memory_sample_count": len(memory_lines),
            "detector_count": len(detector.get("detections", [])),
            "classifier_logit_count": len(classifier["output_logits"]),
            "saved_species_key": (result.get("saved_catch_readback") or {}).get("saved_species_key"),
            "original_photo_included": False,
            "vision_report_status": vision.get("status"),
            "diagnostic_mask_emitted": expected_mask_emitted,
            "foreground_instance_report_status": foreground.get("status", "NOT_RUN"),
            "foreground_instance_png_count": len(expected_foreground_pngs),
        }


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: validate_recognition_evidence.py recognition-evidence.zip", file=sys.stderr)
        return 2
    try:
        print(json.dumps(validate(Path(sys.argv[1])), sort_keys=True))
        return 0
    except (OSError, zipfile.BadZipFile, KeyError, TypeError, json.JSONDecodeError, ValueError) as error:
        print(json.dumps({"valid": False, "reason": str(error)}, sort_keys=True), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
