#!/usr/bin/env python3
"""Validate a photo-free recognition Evidence ZIP produced by the iOS app."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sys
import zipfile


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


def validate(path: Path) -> dict:
    with zipfile.ZipFile(path) as archive:
        corrupt_member = archive.testzip()
        if corrupt_member is not None:
            raise ValueError(f"CRC check failed for {corrupt_member}")
        names = set(archive.namelist())
        missing = REQUIRED - names
        if missing:
            raise ValueError(f"Evidence is missing required files: {sorted(missing)}")
        forbidden_extensions = {".jpg", ".jpeg", ".png", ".heic", ".tif", ".tiff"}
        if any(Path(name).suffix.lower() in forbidden_extensions for name in names):
            raise ValueError("Original or derived image content must not be included by default")
        extra = names - REQUIRED
        if extra:
            raise ValueError(f"Evidence includes unrecognized files: {sorted(extra)}")

        manifest = read_json(archive, "manifest.json")
        attempt_id = manifest.get("attempt_id")
        if not isinstance(attempt_id, str) or not attempt_id:
            raise ValueError("manifest attempt_id is missing")
        privacy = manifest.get("privacy", {})
        for key in (
            "original_photo_included",
            "photo_tensor_included",
            "vision_mask_images_included",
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
        if set(payload_manifest) != REQUIRED - {"manifest.json"}:
            raise ValueError("manifest file inventory does not match the archive contract")
        for name in REQUIRED - {"manifest.json"}:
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
        photo_sha = manifest.get("photo_sha256")
        if not isinstance(photo_sha, str) or vision.get("photo_sha256") != photo_sha:
            raise ValueError("Vision diagnostics do not belong to the exported photo")
        vision_attempt_id = vision.get("attempt_id")
        if not isinstance(vision_attempt_id, str) or vision_attempt_id.lower() != attempt_id.lower():
            raise ValueError("Vision diagnostics contain a different attempt")
        if vision.get("schema_version") != 1:
            raise ValueError("Vision diagnostics schema version is invalid")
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
        expected_mask_emitted = any(
            isinstance(mode, dict) and mode.get("status") == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY"
            for mode in quality_modes
        ) or (
            isinstance(foreground_mask, dict)
            and foreground_mask.get("status") == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY"
        )
        if mask.get("mask_emitted") is not expected_mask_emitted:
            raise ValueError("mask summary does not match the real Vision diagnostic output")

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
