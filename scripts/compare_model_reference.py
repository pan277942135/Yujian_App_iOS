#!/usr/bin/env python3
"""Compare iOS Simulator inference evidence with the pinned Python reference."""

from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import math
from pathlib import Path
import struct
import sys
import zipfile


THRESHOLDS = {
    "detector_input_tensor": {"max_absolute_difference": 1.0, "mean_absolute_difference": 0.1, "cosine_similarity_min": 0.99999},
    "classifier_input_tensor": {"max_absolute_difference": 0.02, "mean_absolute_difference": 0.005, "cosine_similarity_min": 0.999},
    "detector_output": {"max_absolute_difference": 0.005, "mean_absolute_difference": 0.0001, "cosine_similarity_min": 0.9999},
    "classifier_output": {"max_absolute_difference": 0.01, "mean_absolute_difference": 0.001, "cosine_similarity_min": 0.9999},
    "bbox_iou_min": 0.99,
    "top_k_probability_tie_margin_max": 0.001,
}


def _safe_reference_tensor(reference_path: Path, relative_path: str) -> Path:
    root = reference_path.resolve().parent
    candidate = (root / relative_path).resolve()
    if not candidate.is_relative_to(root):
        raise ValueError("reference tensor path escapes the report directory")
    if not candidate.is_file():
        raise ValueError(f"reference tensor artifact is missing: {relative_path}")
    return candidate


def _tensor_values(path: Path):
    contents = path.read_bytes()
    if path.suffix == ".gz":
        contents = gzip.decompress(contents)
    if len(contents) % 4:
        raise ValueError(f"Float32 tensor byte count is invalid: {path.name}")
    return contents, (item[0] for item in struct.iter_unpack("<f", contents))


def _metrics(reference_values, observed_values) -> dict[str, float | int]:
    count = 0
    maximum = 0.0
    absolute_sum = 0.0
    dot = 0.0
    reference_square_sum = 0.0
    observed_square_sum = 0.0
    for reference, observed in zip(reference_values, observed_values, strict=True):
        reference = float(reference)
        observed = float(observed)
        difference = abs(reference - observed)
        maximum = max(maximum, difference)
        absolute_sum += difference
        dot += reference * observed
        reference_square_sum += reference * reference
        observed_square_sum += observed * observed
        count += 1
    if count == 0:
        raise ValueError("Cannot compare an empty tensor")
    denominator = math.sqrt(reference_square_sum * observed_square_sum)
    cosine = dot / denominator if denominator else (1.0 if maximum == 0 else 0.0)
    return {
        "element_count": count,
        "max_absolute_difference": maximum,
        "mean_absolute_difference": absolute_sum / count,
        "cosine_similarity": cosine,
    }


def _shape_count(shape: object, name: str) -> int:
    if not isinstance(shape, list) or not shape or any(not isinstance(value, int) or value <= 0 for value in shape):
        raise ValueError(f"{name} tensor shape is missing or invalid")
    count = math.prod(shape)
    if count > 5_000_000:
        raise ValueError(f"{name} tensor is unexpectedly large")
    return count


def _compare_vectors(reference: list[float], observed: list[float], shape_matches: bool, threshold: dict) -> dict:
    if not isinstance(reference, list) or not isinstance(observed, list) or len(reference) != len(observed):
        return {"pass": False, "reason": "output_vector_length_mismatch"}
    metrics = _metrics(reference, observed)
    metrics["shape_matches"] = shape_matches
    metrics["pass"] = bool(
        shape_matches
        and metrics["max_absolute_difference"] <= threshold["max_absolute_difference"]
        and metrics["mean_absolute_difference"] <= threshold["mean_absolute_difference"]
        and metrics["cosine_similarity"] >= threshold["cosine_similarity_min"]
    )
    return metrics


def _compare_input_tensor(
    reference_path: Path,
    observed_path: Path,
    reference_shape: object,
    observed_shape: object,
    reference_sha: object,
    observed_sha: object,
    threshold: dict,
) -> dict:
    reference_count = _shape_count(reference_shape, "reference")
    observed_count = _shape_count(observed_shape, "iOS")
    reference_bytes, reference_values = _tensor_values(reference_path)
    observed_bytes, observed_values = _tensor_values(observed_path)
    reference_digest = hashlib.sha256(reference_bytes).hexdigest()
    observed_digest = hashlib.sha256(observed_bytes).hexdigest()
    shapes_match = reference_shape == observed_shape and reference_count == observed_count
    hashes_match = reference_digest == reference_sha and observed_digest == observed_sha
    if len(reference_bytes) != reference_count * 4 or len(observed_bytes) != observed_count * 4:
        raise ValueError("input tensor byte count does not match the declared shape")
    metrics = _metrics(reference_values, observed_values)
    metrics.update({
        "shape_matches": shapes_match,
        "reference_hash_matches_payload": reference_digest == reference_sha,
        "ios_hash_matches_payload": observed_digest == observed_sha,
        "sha256_equal": hashes_match,
        "pass": bool(
            shapes_match
            and reference_digest == reference_sha
            and observed_digest == observed_sha
            and metrics["max_absolute_difference"] <= threshold["max_absolute_difference"]
            and metrics["mean_absolute_difference"] <= threshold["mean_absolute_difference"]
            and metrics["cosine_similarity"] >= threshold["cosine_similarity_min"]
        ),
    })
    return metrics


def _iou(first: list[float], second: list[float]) -> float:
    if len(first) != 4 or len(second) != 4:
        raise ValueError("BBOX must contain four normalized coordinates")
    left = max(first[0], second[0])
    top = max(first[1], second[1])
    right = min(first[2], second[2])
    bottom = min(first[3], second[3])
    intersection = max(0.0, right - left) * max(0.0, bottom - top)
    first_area = max(0.0, first[2] - first[0]) * max(0.0, first[3] - first[1])
    second_area = max(0.0, second[2] - second[0]) * max(0.0, second[3] - second[1])
    union = first_area + second_area - intersection
    return intersection / union if union else 0.0


def compare(reference_path: Path, ios_evidence_path: Path, ios_tensor_directory: Path) -> dict[str, object]:
    reference_path = Path(reference_path)
    with reference_path.open(encoding="utf-8") as handle:
        reference = json.load(handle)
    with zipfile.ZipFile(ios_evidence_path) as archive:
        ios = {
            name: json.loads(archive.read(name))
            for name in (
                "manifest.json",
                "build_identity.json",
                "detector_summary.json",
                "classifier_summary.json",
                "model_identity.json",
                "bbox_contract.json",
            )
        }

    reference_models = reference["models"]
    reference_detector = reference_models["detector"]
    reference_classifier = reference_models["classifier"]
    detector = ios["detector_summary.json"]
    classifier = ios["classifier_summary.json"]
    identities = ios["model_identity.json"]
    bbox = ios["bbox_contract.json"]
    detector_reference_tensor = _safe_reference_tensor(reference_path, reference["tensor_artifacts"]["detector_input"])
    classifier_reference_tensor = _safe_reference_tensor(reference_path, reference["tensor_artifacts"]["classifier_input"])
    detector_ios_tensor = Path(ios_tensor_directory) / "detector-input.f32le"
    classifier_ios_tensor = Path(ios_tensor_directory) / "classifier-input.f32le"

    checks: dict[str, dict] = {}
    for name, ref, ios_summary, identity, reference_tensor, ios_tensor, threshold in (
        ("detector_input_tensor", reference_detector, detector, identities.get("detector", {}), detector_reference_tensor, detector_ios_tensor, THRESHOLDS["detector_input_tensor"]),
        ("classifier_input_tensor", reference_classifier, classifier, identities.get("classifier", {}), classifier_reference_tensor, classifier_ios_tensor, THRESHOLDS["classifier_input_tensor"]),
    ):
        identity_matches = (
            ref.get("model_id") == identity.get("model_id") == ios_summary.get("model_id")
            and ref.get("sha256") == identity.get("sha256") == ios_summary.get("model_sha256")
        )
        metrics = _compare_input_tensor(
            reference_tensor,
            ios_tensor,
            ref.get("input_shape"),
            ios_summary.get("input_tensor_shape"),
            ref.get("input_tensor_sha256"),
            ios_summary.get("input_tensor_sha256"),
            threshold,
        )
        metrics["model_identity_matches"] = identity_matches
        metrics["pass"] = metrics["pass"] and identity_matches
        checks[name] = metrics

    detector_shape_matches = reference_detector.get("output_shape") == detector.get("output_tensor_shape")
    checks["detector_output"] = _compare_vectors(
        reference_detector.get("raw_output_values"),
        detector.get("raw_output_values"),
        detector_shape_matches,
        THRESHOLDS["detector_output"],
    )
    if _shape_count(reference_detector.get("output_shape"), "reference detector output") != len(reference_detector.get("raw_output_values", [])):
        checks["detector_output"]["pass"] = False
        checks["detector_output"]["shape_matches"] = False
    classifier_shape_matches = reference_classifier.get("output_shape") == classifier.get("output_tensor_shape")
    checks["classifier_output"] = _compare_vectors(
        reference_classifier.get("logits"),
        classifier.get("output_logits"),
        classifier_shape_matches,
        THRESHOLDS["classifier_output"],
    )
    if _shape_count(reference_classifier.get("output_shape"), "reference classifier output") != len(reference_classifier.get("logits", [])):
        checks["classifier_output"]["pass"] = False
        checks["classifier_output"]["shape_matches"] = False

    reference_detections = reference_detector.get("detections_after_nms", [])
    ios_detections = detector.get("detections", [])
    reference_primary = reference["single_fish_quality_gate"].get("primary_detection") or {}
    ios_primary = bbox.get("primary_bbox_xyxy_normalized_top_left")
    reference_box = reference_primary.get("bbox_xyxy_normalized_top_left")
    bbox_iou = _iou(reference_box, ios_primary) if reference_box and ios_primary else 0.0
    gate_matches = reference["single_fish_quality_gate"].get("status") == bbox.get("status")
    count_matches = len(reference_detections) == len(ios_detections)
    strong_count_matches = (
        reference["single_fish_quality_gate"].get("strong_detection_count") == bbox.get("strong_detection_count")
    )
    classifier_eligibility_matches = (
        reference["single_fish_quality_gate"].get("classifier_eligible") == bbox.get("classifier_eligible")
    )
    checks["detection_and_gate"] = {
        "reference_detection_count": len(reference_detections),
        "ios_detection_count": len(ios_detections),
        "detection_count_matches": count_matches,
        "reference_gate_status": reference["single_fish_quality_gate"].get("status"),
        "ios_gate_status": bbox.get("status"),
        "gate_status_matches": gate_matches,
        "reference_strong_detection_count": reference["single_fish_quality_gate"].get("strong_detection_count"),
        "ios_strong_detection_count": bbox.get("strong_detection_count"),
        "strong_detection_count_matches": strong_count_matches,
        "classifier_eligibility_matches": classifier_eligibility_matches,
        "bbox_iou": bbox_iou,
        "pass": bool(
            count_matches
            and gate_matches
            and strong_count_matches
            and classifier_eligibility_matches
            and bbox_iou >= THRESHOLDS["bbox_iou_min"]
        ),
    }
    reference_top_k = reference_classifier.get("predictions_top_3", [])
    ios_top_k = classifier.get("predictions_top_k", [])
    reference_classes = [(item.get("class_index"), item.get("species_key")) for item in reference_top_k[:3]]
    ios_classes = [(item.get("class_index"), item.get("species_key")) for item in ios_top_k[:3]]
    exact_top_k_match = reference_classes == ios_classes
    same_top_k_members = set(reference_classes) == set(ios_classes) and len(reference_classes) == 3
    reference_confidence = {item.get("class_index"): item.get("confidence") for item in reference_top_k[:3]}
    ios_confidence = {item.get("class_index"): item.get("confidence") for item in ios_top_k[:3]}
    inversion_pairs_are_near_ties = True
    if same_top_k_members and not exact_top_k_match:
        for first_index, first_class in enumerate(reference_classes):
            for second_class in reference_classes[first_index + 1:]:
                if ios_classes.index(first_class) < ios_classes.index(second_class):
                    continue
                first_reference_confidence = reference_confidence.get(first_class[0])
                second_reference_confidence = reference_confidence.get(second_class[0])
                first_ios_confidence = ios_confidence.get(first_class[0])
                second_ios_confidence = ios_confidence.get(second_class[0])
                if None in (first_reference_confidence, second_reference_confidence, first_ios_confidence, second_ios_confidence):
                    inversion_pairs_are_near_ties = False
                    break
                maximum_margin = THRESHOLDS["top_k_probability_tie_margin_max"]
                if abs(first_reference_confidence - second_reference_confidence) > maximum_margin or abs(first_ios_confidence - second_ios_confidence) > maximum_margin:
                    inversion_pairs_are_near_ties = False
                    break
    near_tie_order_accepted = same_top_k_members and inversion_pairs_are_near_ties and not exact_top_k_match
    checks["top_k"] = {
        "reference_top_3": reference_classes,
        "ios_top_3": ios_classes,
        "top_3_matches": exact_top_k_match,
        "near_tie_order_accepted": near_tie_order_accepted,
        "pass": exact_top_k_match or near_tie_order_accepted,
    }
    photo_matches = reference.get("photo", {}).get("sha256") == ios["manifest.json"].get("photo_sha256")
    checks["photo_identity"] = {"pass": photo_matches, "photo_sha256_matches": photo_matches}

    passed = all(check.get("pass") is True for check in checks.values())
    return {
        "schema_version": 1,
        "evidence_type": "IOS_VS_PYTHON_MODEL_REFERENCE_NOT_ANDROID_RUNTIME_PARITY",
        "status": "MODEL_REFERENCE_PARITY_PASS" if passed else "MODEL_REFERENCE_PARITY_FAIL",
        "android_ios_runtime_parity": "PENDING_ANDROID_RUNTIME_EVIDENCE",
        "photo_sha256": reference.get("photo", {}).get("sha256"),
        "source_identity": {
            "android_source_sha": reference.get("upstream_contract_source", {}).get("commit"),
            "ios_source_sha": ios["build_identity.json"].get("source_sha"),
        },
        "runtime_identity": {
            "python_detector": reference_detector.get("runtime"),
            "python_classifier": reference_classifier.get("runtime"),
            "ios": identities.get("runtime_version"),
        },
        "thresholds": THRESHOLDS,
        "checks": checks,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--reference", type=Path, required=True)
    parser.add_argument("--ios-evidence", type=Path, required=True)
    parser.add_argument("--ios-tensors", type=Path, required=True)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    try:
        report = compare(args.reference, args.ios_evidence, args.ios_tensors)
        output = json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2) + "\n"
        if args.output:
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(output, encoding="utf-8")
        print(output, end="")
        return 0 if report["status"] == "MODEL_REFERENCE_PARITY_PASS" else 1
    except (OSError, KeyError, TypeError, ValueError, zipfile.BadZipFile, json.JSONDecodeError) as error:
        print(json.dumps({"status": "MODEL_REFERENCE_COMPARISON_ERROR", "reason": str(error)}, sort_keys=True), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
