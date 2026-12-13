import hashlib
import json
from pathlib import Path
import sys
import struct
import tempfile
import unittest
import zipfile
import zlib

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from validate_recognition_evidence import REQUIRED_TIMING_STAGES, validate


def png_chunk(kind: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


def synthetic_rgba_png() -> bytes:
    header = struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", header)
        + png_chunk(b"IDAT", zlib.compress(b"\x00\xff\xff\xff\xff"))
        + png_chunk(b"IEND", b"")
    )


class RecognitionEvidenceValidationTests(unittest.TestCase):
    def write_evidence(
        self,
        archive_path: Path,
        *,
        include_photo: bool = False,
        attempt_mismatch: bool = False,
        vision_mask_returned: bool = False,
        foreground_mask_returned: bool = False,
        foreground_attempt_mismatch: bool = False,
        include_visionkit_report: bool = True,
        visionkit_subject_returned: bool = False,
        visionkit_mask_returned: bool = False,
        visionkit_attempt_mismatch: bool = False,
    ) -> None:
        attempt_id = "b2083f94-40aa-4a63-b663-338160b912f0"
        other_attempt_id = "12283f94-40aa-4a63-b663-338160b912f0"
        payloads = {
            "build_identity.json": {"source_sha": "a" * 40},
            "environment.json": {"platform": "iOS Simulator"},
            "model_identity.json": {"detector": {"sha256": "d" * 64}},
            "recognition_timing.jsonl": "".join(
                json.dumps(
                    {"attempt_id": other_attempt_id if attempt_mismatch else attempt_id, "stage": stage}
                )
                + "\n"
                for stage in sorted(REQUIRED_TIMING_STAGES)
            ).encode(),
            "detector_summary.json": {
                "status": "EXECUTED",
                "input_tensor_sha256": "e" * 64,
                "output_tensor_sha256": "f" * 64,
                "detections": [{"class_name": "fish"}],
            },
            "classifier_summary.json": {
                "status": "EXECUTED",
                "output_tensor_shape": [1, 15],
                "output_logits": [0.0] * 15,
            },
            "bbox_contract.json": {"status": "ready"},
            "mask_summary.json": {
                "mask_emitted": vision_mask_returned or visionkit_mask_returned,
                "bbox_used_as_mask": False,
                "production_mask_admitted": False,
                "visionkit_original_mask_candidate_generated": visionkit_mask_returned,
            },
            "vision_seedbox_diagnostics.json": {
                "schema_version": 1,
                "status": "SEEDBOX_RUNTIME_MASKS_RETURNED" if vision_mask_returned else "SEEDBOX_ASSET_NOT_READY",
                "attempt_id": attempt_id,
                "photo_sha256": "c" * 64,
                "production_mask_admitted": False,
                "quality_modes": ([{"quality_level": "fast", "status": "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY"}]
                                  if vision_mask_returned else [{"quality_level": "fast", "status": "ASSET_NOT_READY"}]),
                "foreground_instance_mask": {"status": "NOT_RUN"},
            },
            "vision_foreground_instance_poc.json": {
                "schema_version": 1,
                "provider_id": "VNGenerateForegroundInstanceMaskRequest",
                "status": "DIAGNOSTIC_CANDIDATE_AVAILABLE" if foreground_mask_returned else "NOT_RUN_IN_RECOGNITION_PIPELINE",
                "attempt_id": other_attempt_id if foreground_attempt_mismatch else attempt_id,
                "photo_sha256": "c" * 64,
                "production_mask_admitted": False,
                "mask_pixel_count": 1 if foreground_mask_returned else None,
                "failure_code": None,
                "quality_gate_status": "DIAGNOSTIC_CHECKS_PASSED" if foreground_mask_returned else "NOT_RUN",
                "automatic_association_status": "MATCHED_BY_DETECTOR_BBOX" if foreground_mask_returned else "NOT_RUN",
                "restored_alpha_mask_file": "foreground-instance-restored-alpha-mask.png" if foreground_mask_returned else None,
                "source_image_width": 1 if foreground_mask_returned else None,
                "source_image_height": 1 if foreground_mask_returned else None,
                "artifact_files": [],
                "ground_truth_iou_status": "NOT_RUN_NO_REVIEWED_GROUND_TRUTH",
            },
            "result_summary.json": {
                "save_status": "READBACK_CONFIRMED",
                "saved_catch_readback": {
                    "attempt_id": attempt_id,
                    "saved_species_key": "yellow_catfish",
                },
            },
            "memory_samples.jsonl": (
                json.dumps({"attempt_id": attempt_id, "physical_footprint_bytes": 12345}) + "\n"
            ).encode(),
            "failures.json": {"failure_code": None},
        }
        serialized = {
            name: value if isinstance(value, bytes) else json.dumps(value, sort_keys=True).encode()
            for name, value in payloads.items()
        }
        if foreground_mask_returned:
            png = synthetic_rgba_png()
            artifact_name = "foreground-instance-restored-alpha-mask.png"
            report = json.loads(serialized["vision_foreground_instance_poc.json"])
            report["artifact_files"] = [{
                "name": artifact_name,
                "size_bytes": len(png),
                "sha256": hashlib.sha256(png).hexdigest(),
            }]
            serialized["vision_foreground_instance_poc.json"] = json.dumps(report, sort_keys=True).encode()
            serialized[f"vision_foreground_instance/{artifact_name}"] = png
            mask = json.loads(serialized["mask_summary.json"])
            mask["mask_emitted"] = True
            serialized["mask_summary.json"] = json.dumps(mask, sort_keys=True).encode()
        if include_visionkit_report:
            png = synthetic_rgba_png()
            report = {
                "schema_version": 1,
                "status": "SUBJECT_PNG_READY_DIAGNOSTIC_ONLY" if visionkit_subject_returned else "NOT_RUN_IN_RECOGNITION_PIPELINE",
                "attempt_id": other_attempt_id if visionkit_attempt_mismatch else attempt_id,
                "photo_sha256": "c" * 64,
                "interactive_subject_status": "OUTPUT_READY_PENDING_USER_VISUAL_REVIEW" if visionkit_subject_returned else "NOT_RUN",
                "automatic_subject_association_status": "VISIONKIT_AUTOMATIC_SUBJECT_ASSOCIATION_PENDING",
                "automatic_subject_association": {"production_association_admitted": False},
                "automatic_extraction_status": "NOT_RUN",
                "production_mask_admitted": False,
                "selected_subject_image_file": "subject-selected.png" if visionkit_subject_returned else None,
                "selected_subject_image_sha256": hashlib.sha256(png).hexdigest() if visionkit_subject_returned else None,
                "selected_subject_image_pixel_size": {"width": 1, "height": 1} if visionkit_subject_returned else None,
                "alpha_statistics": {"non_transparent_pixel_count": 1} if visionkit_subject_returned else None,
                "mask_restore_status": "RESTORED_DIAGNOSTIC_ONLY" if visionkit_mask_returned else "COORDINATE_MAPPING_UNVERIFIED",
                "restored_mask_file": "restored-original-alpha-mask.png" if visionkit_mask_returned else None,
                "restored_mask_sha256": hashlib.sha256(png).hexdigest() if visionkit_mask_returned else None,
                "restored_mask_size": {"width": 1, "height": 1} if visionkit_mask_returned else None,
                "restored_mask_pixel_count": 1 if visionkit_mask_returned else None,
            }
            serialized["visionkit_subject_lift_poc.json"] = json.dumps(report, sort_keys=True).encode()
            if visionkit_subject_returned:
                serialized["visionkit_subject_lift/subject-selected.png"] = png
            if visionkit_mask_returned:
                serialized["visionkit_subject_lift/restored-original-alpha-mask.png"] = png
            mask = json.loads(serialized["mask_summary.json"])
            mask["visionkit_original_mask_candidate_generated"] = visionkit_mask_returned
            serialized["mask_summary.json"] = json.dumps(mask, sort_keys=True).encode()
        manifest = {
            "schema_version": 1,
            "attempt_id": attempt_id,
            "photo_sha256": "c" * 64,
            "privacy": {
                "original_photo_included": False,
                "photo_tensor_included": False,
                "vision_mask_images_included": foreground_mask_returned or visionkit_subject_returned or visionkit_mask_returned,
                "visionkit_subject_image_included": visionkit_subject_returned,
                "location_text_included": False,
                "story_text_included": False,
            },
            "files": [
                {
                    "path": name,
                    "size_bytes": len(contents),
                    "sha256": hashlib.sha256(contents).hexdigest(),
                }
                for name, contents in serialized.items()
            ],
        }
        with zipfile.ZipFile(archive_path, "w", compression=zipfile.ZIP_STORED) as archive:
            archive.writestr("manifest.json", json.dumps(manifest).encode())
            for name, contents in serialized.items():
                archive.writestr(name, contents)
            if include_photo:
                archive.writestr("visual/source.jpg", b"private photo")

    def test_validates_complete_attempt_evidence(self):
        with tempfile.TemporaryDirectory() as directory:
            archive_path = Path(directory) / "evidence.zip"
            self.write_evidence(archive_path)
            result = validate(archive_path)
        self.assertTrue(result["valid"])
        self.assertEqual(result["classifier_logit_count"], 15)
        self.assertEqual(result["saved_species_key"], "yellow_catfish")

    def test_keeps_pre_visionkit_evidence_compatible(self):
        with tempfile.TemporaryDirectory() as directory:
            archive_path = Path(directory) / "evidence.zip"
            self.write_evidence(archive_path, include_visionkit_report=False)
            result = validate(archive_path)
        self.assertTrue(result["valid"])

    def test_rejects_original_photo_even_when_other_evidence_is_valid(self):
        with tempfile.TemporaryDirectory() as directory:
            archive_path = Path(directory) / "evidence.zip"
            self.write_evidence(archive_path, include_photo=True)
            with self.assertRaisesRegex(ValueError, "image content"):
                validate(archive_path)

    def test_rejects_timing_from_another_attempt(self):
        with tempfile.TemporaryDirectory() as directory:
            archive_path = Path(directory) / "evidence.zip"
            self.write_evidence(archive_path, attempt_mismatch=True)
            with self.assertRaisesRegex(ValueError, "different attempt"):
                validate(archive_path)

    def test_accepts_real_vision_mask_as_diagnostic_only_evidence(self):
        with tempfile.TemporaryDirectory() as directory:
            archive_path = Path(directory) / "evidence.zip"
            self.write_evidence(archive_path, vision_mask_returned=True)
            result = validate(archive_path)
        self.assertTrue(result["valid"])
        self.assertTrue(result["diagnostic_mask_emitted"])

    def test_accepts_foreground_instance_mask_only_with_matching_attempt_and_alpha_png(self):
        with tempfile.TemporaryDirectory() as directory:
            archive_path = Path(directory) / "evidence.zip"
            self.write_evidence(archive_path, foreground_mask_returned=True)
            result = validate(archive_path)
        self.assertTrue(result["valid"])
        self.assertEqual(result["foreground_instance_png_count"], 1)
        self.assertTrue(result["diagnostic_mask_emitted"])

    def test_rejects_foreground_instance_evidence_from_another_attempt(self):
        with tempfile.TemporaryDirectory() as directory:
            archive_path = Path(directory) / "evidence.zip"
            self.write_evidence(
                archive_path,
                foreground_mask_returned=True,
                foreground_attempt_mismatch=True,
            )
            with self.assertRaisesRegex(ValueError, "different attempt"):
                validate(archive_path)

    def test_validates_visionkit_subject_and_restored_original_mask_evidence(self):
        with tempfile.TemporaryDirectory() as directory:
            archive_path = Path(directory) / "evidence.zip"
            self.write_evidence(
                archive_path,
                visionkit_subject_returned=True,
                visionkit_mask_returned=True,
            )
            result = validate(archive_path)
        self.assertTrue(result["valid"])
        self.assertTrue(result["diagnostic_mask_emitted"])

    def test_rejects_visionkit_evidence_from_another_attempt(self):
        with tempfile.TemporaryDirectory() as directory:
            archive_path = Path(directory) / "evidence.zip"
            self.write_evidence(
                archive_path,
                visionkit_subject_returned=True,
                visionkit_attempt_mismatch=True,
            )
            with self.assertRaisesRegex(ValueError, "different attempt"):
                validate(archive_path)


if __name__ == "__main__":
    unittest.main()
