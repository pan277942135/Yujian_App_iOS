#!/usr/bin/env python3
"""Validate copied model bytes against the source release contracts."""

from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "Models"
MANIFESTS = MODELS / "Manifests"
PACKAGE_CLASS_MAP = (
    ROOT
    / "Packages/YujianDomain/Sources/YujianDomain/Resources/class_map.json"
)


def read_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def main() -> int:
    classifier_contract = read_json(MANIFESTS / "model_release_contract.json")
    tensor_contract = read_json(MANIFESTS / "tensor_contract.json")
    preprocess_contract = read_json(MANIFESTS / "preprocess_contract_v1.json")
    detector_contract = read_json(MANIFESTS / "detector_release_contract.json")
    pipeline = read_json(MANIFESTS / "recognition_pipeline_v1.json")
    classes = read_json(MANIFESTS / "class_map.json")

    classifier_path = ROOT / "Models/Classifier/fish_classifier_v0_2.tflite"
    detector_path = ROOT / "Models/Detector/fish_detector_yolox_nano_v0_1.onnx"
    metadata_path = MANIFESTS / "fish_classifier_v0_2.metadata.json"
    class_map_path = MANIFESTS / "class_map.json"
    tensor_path = MANIFESTS / "tensor_contract.json"

    require(sha256(classifier_path) == classifier_contract["sha256"], "classifier SHA-256 mismatch")
    require(classifier_path.stat().st_size == classifier_contract["bytes"], "classifier byte count mismatch")
    require(sha256(metadata_path) == classifier_contract["metadata_sha256"], "classifier metadata SHA-256 mismatch")
    require(sha256(class_map_path) == classifier_contract["class_map_sha256"], "class map SHA-256 mismatch")
    require(sha256(tensor_path) == classifier_contract["tensor_contract_sha256"], "tensor contract SHA-256 mismatch")
    require(PACKAGE_CLASS_MAP.read_bytes() == class_map_path.read_bytes(), "Swift package class map differs from the source manifest")

    ordered_classes = sorted(classes["classes"], key=lambda item: item["class_index"])
    require(len(ordered_classes) == classifier_contract["class_count"], "classifier class count mismatch")
    require([item["class_index"] for item in ordered_classes] == list(range(len(ordered_classes))), "class indexes are not contiguous")
    require([item["species_key"] for item in ordered_classes] == classifier_contract["class_order"], "classifier species order mismatch")
    require(tensor_contract["inputs"][0]["shape"] == classifier_contract["input_shape"], "classifier input tensor shape mismatch")
    require(tensor_contract["outputs"][0]["shape"] == classifier_contract["output_shape"], "classifier output tensor shape mismatch")
    require(tensor_contract["inputs"][0]["layout"] == "NCHW", "classifier input layout changed")
    require(preprocess_contract["input_size"] == 224, "classifier input size changed")
    require(preprocess_contract["resize"] == "letterbox", "classifier resize contract changed")
    require(preprocess_contract["crop_expand_ratio"] == 0.15, "classifier crop expansion changed")
    require(preprocess_contract["normalize"]["color_order"] == "RGB", "classifier color order changed")

    detector_file = detector_contract["file"]
    require(sha256(detector_path) == detector_file["sha256"], "detector SHA-256 mismatch")
    require(detector_path.stat().st_size == detector_file["bytes"], "detector byte count mismatch")
    require(detector_contract["model_id"] == "DET_FISH_v0.3", "detector model version mismatch")
    require(pipeline["detector"]["model_family"] == detector_contract["model_family"], "detector family mismatch")
    require(pipeline["detector"]["input_size"] == detector_contract["input_size"], "detector input size mismatch")
    require(pipeline["detector"]["strong_confidence"] == 0.35, "strong detector threshold changed")
    require(pipeline["detector"]["weak_confidence"] == 0.20, "weak detector threshold changed")
    require(pipeline["detector"]["nms_iou"] == 0.45, "detector NMS threshold changed")
    require(pipeline["quality_gate"]["min_primary_area_ratio"] == 0.08, "minimum fish area changed")
    require(pipeline["quality_gate"]["incomplete_edge_margin_ratio"] == 0.015, "edge margin changed")

    print("PASS: classifier bytes, release metadata, tensor contract, preprocessing, and class order")
    print("PASS: detector bytes and recognition pipeline thresholds")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, KeyError, ValueError, json.JSONDecodeError) as error:
        print(f"FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
