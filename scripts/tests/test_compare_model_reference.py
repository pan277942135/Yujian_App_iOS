import gzip
import hashlib
import json
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from compare_model_reference import compare


class ModelReferenceParityTests(unittest.TestCase):
    def setUp(self):
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary_directory.name)
        self.reference_path = self.root / "reference.json"
        self.ios_evidence_path = self.root / "ios-evidence.zip"
        self.ios_tensor_directory = self.root / "ios-tensors"
        self.ios_tensor_directory.mkdir()
        self.reference_tensor_directory = self.root / "reference-tensors"
        self.reference_tensor_directory.mkdir()
        detector_ios_path = self.ios_tensor_directory / "detector-input.f32le"
        classifier_ios_path = self.ios_tensor_directory / "classifier-input.f32le"
        self.write_f32(detector_ios_path, [0.0, 1.0, 2.0])
        self.write_f32(classifier_ios_path, [-0.5, 0.25])
        for name, values in (
            ("detector-input.f32le.gz", [0.0, 1.0, 2.0]),
            ("classifier-input.f32le.gz", [-0.5, 0.25]),
        ):
            raw_path = self.reference_tensor_directory / name.removesuffix(".gz")
            self.write_f32(raw_path, values)
            (self.reference_tensor_directory / name).write_bytes(gzip.compress(raw_path.read_bytes()))

        reference = {
            "photo": {"sha256": "a" * 64},
            "models": {
                "detector": {
                    "model_id": "DET_FISH_v0.3",
                    "sha256": "b" * 64,
                    "input_shape": [1, 3],
                    "input_tensor_sha256": hashlib.sha256((self.reference_tensor_directory / "detector-input.f32le").read_bytes()).hexdigest(),
                    "output_shape": [1, 3],
                    "raw_output_values": [0.1, 0.2, 0.3],
                    "detections_after_nms": [{
                        "confidence": 0.8,
                        "bbox_xyxy_normalized_top_left": [0.1, 0.2, 0.8, 0.9],
                    }],
                },
                "classifier": {
                    "model_id": "MODEL_CROP_M1_v0.2",
                    "sha256": "c" * 64,
                    "input_shape": [1, 2],
                    "input_tensor_sha256": hashlib.sha256((self.reference_tensor_directory / "classifier-input.f32le").read_bytes()).hexdigest(),
                    "output_shape": [1, 15],
                    "logits": [2.0, 1.0, 0.0] + [0.0] * 12,
                    "predictions_top_3": [
                        {"class_index": 0, "species_key": "bighead_carp"},
                        {"class_index": 1, "species_key": "black_carp"},
                        {"class_index": 2, "species_key": "blunt_snout_bream"},
                    ],
                },
            },
            "single_fish_quality_gate": {
                "status": "ready",
                "classifier_eligible": True,
                "strong_detection_count": 1,
                "primary_detection": {"bbox_xyxy_normalized_top_left": [0.1, 0.2, 0.8, 0.9]},
            },
            "tensor_artifacts": {
                "detector_input": "reference-tensors/detector-input.f32le.gz",
                "classifier_input": "reference-tensors/classifier-input.f32le.gz",
            },
        }
        self.reference_path.write_text(json.dumps(reference), encoding="utf-8")
        self.detector_ios_sha = hashlib.sha256(detector_ios_path.read_bytes()).hexdigest()
        self.classifier_ios_sha = hashlib.sha256(classifier_ios_path.read_bytes()).hexdigest()
        self.write_ios_evidence()

    def tearDown(self):
        self.temporary_directory.cleanup()

    def write_f32(self, path, values):
        import struct

        path.write_bytes(struct.pack("<" + "f" * len(values), *values))

    def write_ios_evidence(self):
        detector = {
            "status": "EXECUTED",
            "model_id": "DET_FISH_v0.3",
            "model_sha256": "b" * 64,
            "input_tensor_shape": [1, 3],
            "input_tensor_sha256": self.detector_ios_sha,
            "output_tensor_shape": [1, 3],
            "raw_output_values": [0.1, 0.2, 0.3],
            "detections": [{
                "confidence": 0.8,
                "bbox_xyxy_normalized_top_left": [0.1, 0.2, 0.8, 0.9],
            }],
        }
        classifier = {
            "status": "EXECUTED",
            "model_id": "MODEL_CROP_M1_v0.2",
            "model_sha256": "c" * 64,
            "input_tensor_shape": [1, 2],
            "input_tensor_sha256": self.classifier_ios_sha,
            "output_tensor_shape": [1, 15],
            "output_logits": [2.0, 1.0, 0.0] + [0.0] * 12,
            "predictions_top_k": [
                {"rank": 1, "class_index": 0, "species_key": "bighead_carp"},
                {"rank": 2, "class_index": 1, "species_key": "black_carp"},
                {"rank": 3, "class_index": 2, "species_key": "blunt_snout_bream"},
            ],
        }
        payload = {
            "manifest.json": {"photo_sha256": "a" * 64},
            "build_identity.json": {"source_sha": "d" * 40},
            "detector_summary.json": detector,
            "classifier_summary.json": classifier,
            "model_identity.json": {
                "detector": {"model_id": "DET_FISH_v0.3", "sha256": "b" * 64},
                "classifier": {"model_id": "MODEL_CROP_M1_v0.2", "sha256": "c" * 64},
            },
            "bbox_contract.json": {
                "status": "ready",
                "classifier_eligible": True,
                "strong_detection_count": 1,
                "primary_bbox_xyxy_normalized_top_left": [0.1, 0.2, 0.8, 0.9],
            },
        }
        with zipfile.ZipFile(self.ios_evidence_path, "w") as archive:
            for name, value in payload.items():
                archive.writestr(name, json.dumps(value))

    def test_reports_model_reference_parity_when_tensor_outputs_match(self):
        result = compare(self.reference_path, self.ios_evidence_path, self.ios_tensor_directory)

        self.assertEqual(result["status"], "MODEL_REFERENCE_PARITY_PASS")
        self.assertTrue(result["checks"]["classifier_input_tensor"]["pass"])
        self.assertEqual(result["checks"]["detector_output"]["max_absolute_difference"], 0.0)

    def test_fails_model_reference_parity_when_input_tensor_differs(self):
        changed_path = self.ios_tensor_directory / "classifier-input.f32le"
        self.write_f32(changed_path, [-0.5, 0.5])
        self.classifier_ios_sha = hashlib.sha256(changed_path.read_bytes()).hexdigest()
        self.write_ios_evidence()

        result = compare(self.reference_path, self.ios_evidence_path, self.ios_tensor_directory)

        self.assertEqual(result["status"], "MODEL_REFERENCE_PARITY_FAIL")
        self.assertFalse(result["checks"]["classifier_input_tensor"]["pass"])


if __name__ == "__main__":
    unittest.main()
