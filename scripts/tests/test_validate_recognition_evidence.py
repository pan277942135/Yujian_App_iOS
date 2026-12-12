import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from validate_recognition_evidence import REQUIRED_TIMING_STAGES, validate


class RecognitionEvidenceValidationTests(unittest.TestCase):
    def write_evidence(
        self,
        archive_path: Path,
        *,
        include_photo: bool = False,
        attempt_mismatch: bool = False,
        vision_mask_returned: bool = False,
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
                "mask_emitted": vision_mask_returned,
                "bbox_used_as_mask": False,
                "production_mask_admitted": False,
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
        manifest = {
            "schema_version": 1,
            "attempt_id": attempt_id,
            "photo_sha256": "c" * 64,
            "privacy": {
                "original_photo_included": False,
                "photo_tensor_included": False,
                "vision_mask_images_included": False,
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


if __name__ == "__main__":
    unittest.main()
