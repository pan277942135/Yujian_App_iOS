#!/usr/bin/env python3
"""Run the isolated E01-E08 iOS preprocessing/runtime experiments."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
import struct
import zipfile


DETECTOR_THRESHOLDS = {
    "max_absolute_difference": 1.0,
    "mean_absolute_difference": 0.1,
    "cosine_similarity_min": 0.99999,
}
CLASSIFIER_INPUT_THRESHOLDS = {
    "max_absolute_difference": 0.02,
    "mean_absolute_difference": 0.005,
    "cosine_similarity_min": 0.999,
}
DETECTOR_OUTPUT_THRESHOLDS = {
    "max_absolute_difference": 0.005,
    "mean_absolute_difference": 0.0001,
    "cosine_similarity_min": 0.9999,
}
CLASSIFIER_OUTPUT_THRESHOLDS = {
    "max_absolute_difference": 0.01,
    "mean_absolute_difference": 0.001,
    "cosine_similarity_min": 0.9999,
}


def sha256(contents: bytes) -> str:
    return hashlib.sha256(contents).hexdigest()


def byte_metrics(reference: bytes, observed: bytes) -> dict:
    if len(reference) != len(observed):
        raise ValueError("byte arrays must have the same length")
    if len(reference) % 3:
        raise ValueError("RGB8 byte arrays must contain complete pixels")
    deltas = [abs(left - right) for left, right in zip(reference, observed, strict=True)]
    different_pixels = sum(
        any(deltas[offset + channel] for channel in range(3))
        for offset in range(0, len(deltas), 3)
    )
    return {
        "element_count": len(deltas),
        "pixel_count": len(deltas) // 3,
        "different_elements": sum(delta != 0 for delta in deltas),
        "different_pixels": different_pixels,
        "max_absolute_difference": max(deltas, default=0),
        "mean_absolute_difference": math.fsum(deltas) / len(deltas) if deltas else 0.0,
        "reference_sha256": sha256(reference),
        "observed_sha256": sha256(observed),
        "sha256_equal": reference == observed,
    }


def float_metrics(reference: list[float], observed: list[float]) -> dict:
    if len(reference) != len(observed):
        raise ValueError("float arrays must have the same length")
    if not all(math.isfinite(value) for value in reference + observed):
        raise ValueError("float arrays must contain only finite values")
    deltas = [abs(left - right) for left, right in zip(reference, observed, strict=True)]
    reference_norm = math.sqrt(math.fsum(value * value for value in reference))
    observed_norm = math.sqrt(math.fsum(value * value for value in observed))
    if reference_norm == 0 or observed_norm == 0:
        cosine = 1.0 if reference == observed else 0.0
    else:
        cosine = math.fsum(left * right for left, right in zip(reference, observed, strict=True)) / (
            reference_norm * observed_norm
        )
    reference_bytes = struct.pack(f"<{len(reference)}f", *reference) if reference else b""
    observed_bytes = struct.pack(f"<{len(observed)}f", *observed) if observed else b""
    return {
        "element_count": len(deltas),
        "max_absolute_difference": max(deltas, default=0.0),
        "mean_absolute_difference": math.fsum(deltas) / len(deltas) if deltas else 0.0,
        "cosine_similarity": cosine,
        "reference_sha256": sha256(reference_bytes),
        "observed_sha256": sha256(observed_bytes),
        "sha256_equal": reference_bytes == observed_bytes,
    }


def crop_pixels(box: list[float], width: int, height: int) -> list[int]:
    if width <= 0 or height <= 0 or len(box) != 4:
        raise ValueError("crop geometry is invalid")
    x1, y1, x2, y2 = box
    if not all(math.isfinite(value) for value in box) or not (0 <= x1 < x2 <= 1 and 0 <= y1 < y2 <= 1):
        raise ValueError("normalized crop box must be finite and ordered inside the image")
    left = min(max(math.floor(x1 * width), 0), width - 1)
    top = min(max(math.floor(y1 * height), 0), height - 1)
    right = min(max(math.ceil(x2 * width), left + 1), width)
    bottom = min(max(math.ceil(y2 * height), top + 1), height)
    return [left, top, right, bottom]


def crop_rgb8(rgb: bytes, width: int, height: int, bounds: list[int]) -> bytes:
    if len(rgb) != width * height * 3 or len(bounds) != 4:
        raise ValueError("RGB8 source or crop geometry is invalid")
    left, top, right, bottom = bounds
    if not (0 <= left < right <= width and 0 <= top < bottom <= height):
        raise ValueError("pixel crop bounds must be ordered inside the image")
    row_bytes = (right - left) * 3
    output = bytearray(row_bytes * (bottom - top))
    for row in range(top, bottom):
        source_start = (row * width + left) * 3
        target_start = (row - top) * row_bytes
        output[target_start:target_start + row_bytes] = rgb[source_start:source_start + row_bytes]
    return bytes(output)


def passes(metrics: dict, thresholds: dict) -> bool:
    return (
        metrics["max_absolute_difference"] <= thresholds["max_absolute_difference"]
        and metrics["mean_absolute_difference"] <= thresholds["mean_absolute_difference"]
        and metrics["cosine_similarity"] >= thresholds["cosine_similarity_min"]
    )


def _load_float32(data: bytes) -> list[float]:
    if len(data) % 4:
        raise ValueError("float32 tensor size is not divisible by four")
    return [item[0] for item in struct.iter_unpack("<f", data)]


def _load_json_from_zip(path: Path, name: str) -> dict:
    with zipfile.ZipFile(path) as archive:
        return json.loads(archive.read(name))


def _image_metadata(image_directory: Path) -> dict[str, dict]:
    manifest_path = image_directory / "pixel-image-manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    return {item["image_name"]: item for item in manifest["images"]}


def _rgb8_file(directory: Path, metadata: dict) -> bytes:
    payload = (directory / metadata["filename"]).read_bytes()
    if len(payload) != metadata["byte_count"] or sha256(payload) != metadata["sha256"]:
        raise ValueError(f"RGB8 artifact failed its manifest checks: {metadata['filename']}")
    if len(payload) != metadata["width"] * metadata["height"] * 3:
        raise ValueError(f"RGB8 artifact has an invalid shape: {metadata['filename']}")
    return payload


def _tensor_threshold_result(metrics: dict, thresholds: dict) -> dict:
    return {**metrics, "thresholds": thresholds, "pass": passes(metrics, thresholds)}


def _detector_input_from_rgb(rgb: bytes, width: int, height: int) -> bytes:
    import numpy as np
    from PIL import Image

    input_size = 416
    scale = min(input_size / width, input_size / height)
    draw_width = max(1, int(width * scale))
    draw_height = max(1, int(height * scale))
    source = Image.frombytes("RGB", (width, height), rgb)
    resized = source.resize((draw_width, draw_height), Image.Resampling.BILINEAR)
    canvas = Image.new("RGB", (input_size, input_size), (114, 114, 114))
    canvas.paste(resized, (0, 0))
    pixels = np.asarray(canvas, dtype=np.float32)
    tensor = pixels[..., ::-1].transpose(2, 0, 1)[None, ...].copy()
    return tensor.astype("<f4", copy=False).tobytes(order="C")


def _classifier_input_from_rgb(rgb: bytes, width: int, height: int) -> bytes:
    import numpy as np
    from PIL import Image

    input_size = 224
    scale = min(input_size / width, input_size / height)
    draw_width = max(1, int(width * scale))
    draw_height = max(1, int(height * scale))
    source = Image.frombytes("RGB", (width, height), rgb)
    resized = source.resize((draw_width, draw_height), Image.Resampling.BILINEAR)
    canvas = Image.new("RGB", (input_size, input_size), (124, 116, 104))
    canvas.paste(resized, ((input_size - draw_width) // 2, (input_size - draw_height) // 2))
    values = np.asarray(canvas, dtype=np.float32) / np.asarray(255.0, dtype=np.float32)
    values = (values - np.asarray([0.485, 0.456, 0.406], dtype=np.float32)) / np.asarray(
        [0.229, 0.224, 0.225], dtype=np.float32
    )
    return values.transpose(2, 0, 1)[None, ...].astype("<f4", copy=False).tobytes(order="C")


def _nms(rows: list[list[float]], scale: float, width: int, height: int) -> list[dict]:
    detections: list[dict] = []
    for row_index, row in enumerate(rows):
        if len(row) < 6 or not all(math.isfinite(value) for value in row[:6]):
            continue
        confidence = row[4] * row[5]
        if confidence < 0.20:
            continue
        center_x, center_y, box_width, box_height = row[:4]
        box = [
            max(0.0, min(1.0, (center_x - box_width / 2) / scale / width)),
            max(0.0, min(1.0, (center_y - box_height / 2) / scale / height)),
            max(0.0, min(1.0, (center_x + box_width / 2) / scale / width)),
            max(0.0, min(1.0, (center_y + box_height / 2) / scale / height)),
        ]
        area = max(0.0, box[2] - box[0]) * max(0.0, box[3] - box[1])
        if area:
            detections.append({"row": row_index, "confidence": confidence, "box": box, "area": area})

    detections.sort(key=lambda item: (-item["confidence"], item["row"]))
    kept: list[dict] = []
    for candidate in detections:
        x1, y1, x2, y2 = candidate["box"]
        suppressed = False
        for current in kept:
            cx1, cy1, cx2, cy2 = current["box"]
            overlap = max(0.0, min(x2, cx2) - max(x1, cx1)) * max(0.0, min(y2, cy2) - max(y1, cy1))
            union = candidate["area"] + current["area"] - overlap
            if union > 0 and overlap / union > 0.45:
                suppressed = True
                break
        if not suppressed:
            kept.append(candidate)
    return kept


def _bbox_iou(first: list[float], second: list[float]) -> float:
    x1, y1 = max(first[0], second[0]), max(first[1], second[1])
    x2, y2 = min(first[2], second[2]), min(first[3], second[3])
    intersection = max(0.0, x2 - x1) * max(0.0, y2 - y1)
    first_area = max(0.0, first[2] - first[0]) * max(0.0, first[3] - first[1])
    second_area = max(0.0, second[2] - second[0]) * max(0.0, second[3] - second[1])
    union = first_area + second_area - intersection
    return intersection / union if union > 0 else 0.0


def run_experiments(
    *,
    photo: Path,
    ios_evidence: Path,
    ios_tensors: Path,
    ios_images: Path,
    model_reference_parity: Path,
    detector_model: Path,
    classifier_model: Path,
) -> dict:
    manifest = _load_json_from_zip(ios_evidence, "manifest.json")
    detector = _load_json_from_zip(ios_evidence, "detector_summary.json")
    classifier = _load_json_from_zip(ios_evidence, "classifier_summary.json")
    bbox = _load_json_from_zip(ios_evidence, "bbox_contract.json")
    image_metadata = _image_metadata(ios_images)
    canonical_metadata = image_metadata["canonical-rgb"]
    crop_metadata = image_metadata["classifier-crop-rgb"]
    canonical = _rgb8_file(ios_images, canonical_metadata)
    classifier_crop = _rgb8_file(ios_images, crop_metadata)
    canonical_width = canonical_metadata["width"]
    canonical_height = canonical_metadata["height"]
    detector_tensor = (ios_tensors / "detector-input.f32le").read_bytes()
    classifier_tensor = (ios_tensors / "classifier-input.f32le").read_bytes()

    try:
        from PIL import Image, ImageOps
    except ImportError as error:
        Image = None
        ImageOps = None
        pillow_import_error = error
    else:
        pillow_import_error = None

    photo_sha256_matches = sha256(photo.read_bytes()) == manifest["photo_sha256"]
    if pillow_import_error is None:
        original = ImageOps.exif_transpose(Image.open(photo)).convert("RGB")
        original_rgb = original.tobytes()
        e01_metrics = byte_metrics(original_rgb, canonical) if original.size == (canonical_width, canonical_height) else None
        e01_pass = photo_sha256_matches and e01_metrics is not None and e01_metrics["sha256_equal"]
        e01 = {
            "status": "PASS" if e01_pass else "FAIL",
            "decoder_pair": [
                canonical_metadata.get("attributes", {}).get("decoder", "unknown"),
                "Pillow/ImageOps",
            ],
            "ios_canonical": {"width": canonical_width, "height": canonical_height},
            "pillow_canonical": {"width": original.width, "height": original.height},
            "same_dimensions": (canonical_width, canonical_height) == original.size,
            "pixel_metrics": e01_metrics,
            "photo_sha256_matches": photo_sha256_matches,
        }

        pillow_detector_tensor = _detector_input_from_rgb(canonical, canonical_width, canonical_height)
        e02_metrics = float_metrics(_load_float32(pillow_detector_tensor), _load_float32(detector_tensor))
        e02 = {
            "status": "PASS" if passes(e02_metrics, DETECTOR_THRESHOLDS) else "FAIL",
            "fixed_input": "same canonical RGB8 pixels",
            "comparison": "Pillow detector resize/letterbox vs iOS detector tensor",
            "metrics": _tensor_threshold_result(e02_metrics, DETECTOR_THRESHOLDS),
        }
    else:
        e01 = {"status": "BLOCKED_RUNTIME_TOOL", "error_type": type(pillow_import_error).__name__, "detail": str(pillow_import_error)[:300]}
        e02 = {"status": "BLOCKED_RUNTIME_TOOL", "error_type": type(pillow_import_error).__name__, "detail": str(pillow_import_error)[:300]}

    e03: dict
    try:
        import numpy as np
        import onnxruntime as ort
    except ImportError as error:
        e03 = {"status": "BLOCKED_RUNTIME_TOOL", "error_type": type(error).__name__, "detail": str(error)[:300]}
    else:
        try:
            detector_input = np.frombuffer(detector_tensor, dtype="<f4").reshape(1, 3, 416, 416)
            session = ort.InferenceSession(str(detector_model), providers=["CPUExecutionProvider"])
            input_name = session.get_inputs()[0].name
            python_detector_output = session.run(None, {input_name: detector_input})[0].reshape(-1)
            e03_metrics = float_metrics(detector["raw_output_values"], python_detector_output.tolist())
            e03 = {
                "status": "PASS" if passes(e03_metrics, DETECTOR_OUTPUT_THRESHOLDS) else "FAIL",
                "fixed_input": "exact iOS detector tensor bytes",
                "input_sha256": sha256(detector_tensor),
                "model_sha256": sha256(detector_model.read_bytes()),
                "runtime_pair": [detector.get("runtime", "onnxruntime_objc"), f"onnxruntime {ort.__version__}"],
                "execution_providers": session.get_providers(),
                "metrics": _tensor_threshold_result(e03_metrics, DETECTOR_OUTPUT_THRESHOLDS),
            }
        except Exception as error:
            e03 = {"status": "FAIL_RUNTIME_EXECUTION", "error_type": type(error).__name__, "detail": str(error)[:300]}

    raw_values = detector.get("raw_output_values", [])
    source_scale = min(416.0 / canonical_width, 416.0 / canonical_height)
    rows = [raw_values[index:index + 6] for index in range(0, len(raw_values), 6)]
    python_detections = _nms(rows, source_scale, canonical_width, canonical_height)
    ios_detections = detector.get("detections", [])
    first_iou = None
    matched_ious = [
        _bbox_iou(detection["box"], ios_detection["bbox_xyxy_normalized_top_left"])
        for detection, ios_detection in zip(python_detections, ios_detections, strict=False)
    ]
    if matched_ious:
        first_iou = matched_ious[0]
    e04 = {
        "status": "PASS" if len(python_detections) == len(ios_detections) and matched_ious and min(matched_ious) >= 0.99 else "FAIL",
        "fixed_input": "exact iOS detector raw output values",
        "python_detection_count": len(python_detections),
        "ios_detection_count": len(ios_detections),
        "first_bbox_iou": first_iou,
        "matched_bbox_ious": matched_ious,
        "python_first_bbox": python_detections[0]["box"] if python_detections else None,
        "ios_first_bbox": ios_detections[0]["bbox_xyxy_normalized_top_left"] if ios_detections else None,
        "bbox_iou_min": 0.99,
    }

    classifier_box = bbox.get("classifier_crop_bbox_xyxy_normalized_top_left")
    if classifier_box is None:
        e05 = {"status": "SKIPPED_QUALITY_GATE", "reason": "iOS did not emit a classifier crop box"}
        e06 = {"status": "SKIPPED_QUALITY_GATE", "reason": "iOS did not emit a classifier crop box"}
        e07 = {"status": "SKIPPED_QUALITY_GATE", "reason": "iOS did not emit a classifier crop box"}
    else:
        crop_attributes = crop_metadata.get("attributes", {})
        raw_bounds = crop_attributes.get("pixel_bounds_left_top_right_bottom")
        if not isinstance(raw_bounds, list) or len(raw_bounds) != 4 or not all(isinstance(value, int) for value in raw_bounds):
            e05 = {"status": "BLOCKED_EVIDENCE_MISSING_CROP_BOUNDS"}
        else:
            bounds = raw_bounds
            expected_crop = crop_rgb8(canonical, canonical_width, canonical_height, bounds)
            crop_metrics = byte_metrics(expected_crop, classifier_crop)
            expected_size = [bounds[2] - bounds[0], bounds[3] - bounds[1]]
            shape_matches = expected_size == [crop_metadata["width"], crop_metadata["height"]]
            e05 = {
                "status": "PASS" if crop_metrics["sha256_equal"] and shape_matches else "FAIL",
                "fixed_inputs": ["same iOS canonical RGB8 pixels", "same iOS normalized classifier crop box", "iOS emitted half-open floor/ceil pixel bounds"],
                "crop_bounds_left_top_right_bottom": bounds,
                "crop_size": expected_size,
                "shape_matches_manifest": shape_matches,
                "metrics": crop_metrics,
            }

        if pillow_import_error is None:
            try:
                python_classifier_tensor = _classifier_input_from_rgb(
                    classifier_crop,
                    crop_metadata["width"],
                    crop_metadata["height"],
                )
                e06_metrics = float_metrics(_load_float32(python_classifier_tensor), _load_float32(classifier_tensor))
                e06 = {
                    "status": "PASS" if passes(e06_metrics, CLASSIFIER_INPUT_THRESHOLDS) else "FAIL",
                    "fixed_input": "exact iOS classifier crop RGB8 bytes",
                    "comparison": "Pillow classifier resize/letterbox/normalization vs iOS classifier tensor",
                    "metrics": _tensor_threshold_result(e06_metrics, CLASSIFIER_INPUT_THRESHOLDS),
                }
            except Exception as error:
                e06 = {"status": "FAIL_PREPROCESSING_EXECUTION", "error_type": type(error).__name__, "detail": str(error)[:300]}
        else:
            e06 = {"status": "BLOCKED_RUNTIME_TOOL", "error_type": type(pillow_import_error).__name__, "detail": str(pillow_import_error)[:300]}

        try:
            import numpy as np
            from ai_edge_litert.interpreter import Interpreter
            from importlib.metadata import version

            interpreter = Interpreter(model_path=str(classifier_model), num_threads=1)
            interpreter.allocate_tensors()
            input_info = interpreter.get_input_details()[0]
            output_info = interpreter.get_output_details()[0]
            tensor = np.frombuffer(classifier_tensor, dtype="<f4").reshape(1, 3, 224, 224)
            interpreter.set_tensor(input_info["index"], tensor)
            interpreter.invoke()
            python_logits = interpreter.get_tensor(output_info["index"]).reshape(-1).astype(np.float32).tolist()
            e07_metrics = float_metrics(classifier.get("output_logits", []), python_logits)
            e07 = {
                "status": "PASS" if passes(e07_metrics, CLASSIFIER_OUTPUT_THRESHOLDS) else "FAIL",
                "fixed_input": "exact iOS classifier tensor bytes",
                "input_sha256": sha256(classifier_tensor),
                "model_sha256": sha256(classifier_model.read_bytes()),
                "runtime_pair": [classifier.get("runtime", "TensorFlowLiteSwift"), f"ai-edge-litert {version('ai-edge-litert')}"],
                "metrics": _tensor_threshold_result(e07_metrics, CLASSIFIER_OUTPUT_THRESHOLDS),
            }
        except ImportError as error:
            e07 = {"status": "BLOCKED_RUNTIME_TOOL", "error_type": type(error).__name__, "detail": str(error)[:300]}
        except Exception as error:
            e07 = {"status": "FAIL_RUNTIME_EXECUTION", "error_type": type(error).__name__, "detail": str(error)[:300]}

    full_parity = json.loads(model_reference_parity.read_text(encoding="utf-8"))
    e08 = {
        "status": full_parity.get("status", "UNKNOWN"),
        "evidence_type": full_parity.get("evidence_type"),
        "source_identity": full_parity.get("source_identity"),
        "frozen_thresholds_unchanged": full_parity.get("thresholds")
        == {
            "bbox_iou_min": 0.99,
            "classifier_input_tensor": CLASSIFIER_INPUT_THRESHOLDS,
            "classifier_output": CLASSIFIER_OUTPUT_THRESHOLDS,
            "detector_input_tensor": DETECTOR_THRESHOLDS,
            "detector_output": DETECTOR_OUTPUT_THRESHOLDS,
            "top_k_probability_tie_margin_max": 0.001,
        },
        "top_level_pass": full_parity.get("status") == "MODEL_REFERENCE_PARITY_PASS",
    }

    return {
        "schema_version": 1,
        "protocol": "E01-E08_FIXED_INPUT_PREPROCESSING_EXPERIMENTS",
        "product_source_sha": manifest.get("source_sha"),
        "photo_sha256": manifest.get("photo_sha256"),
        "evidence_type": "IOS_VS_PILLOW_REFERENCE; NOT_ANDROID_RUNTIME_PARITY",
        "experiments": {
            "E01_decode_rgb": e01,
            "E02_detector_resize_letterbox": e02,
            "E03_same_detector_tensor_runtime": e03,
            "E04_same_detector_raw_output_postprocess": e04,
            "E05_same_canonical_pixels_and_bbox_crop": e05,
            "E06_same_classifier_crop_resize_normalization": e06,
            "E07_same_classifier_tensor_runtime": e07,
            "E08_independent_full_pipeline": e08,
        },
        "production_admission": "NOT_GRANTED_BY_PYTHON_OR_IOS_VS_PILLOW_EVIDENCE",
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--photo", type=Path, required=True)
    parser.add_argument("--ios-evidence", type=Path, required=True)
    parser.add_argument("--ios-tensors", type=Path, required=True)
    parser.add_argument("--ios-images", type=Path, required=True)
    parser.add_argument("--model-reference-parity", type=Path, required=True)
    parser.add_argument("--detector-model", type=Path, required=True)
    parser.add_argument("--classifier-model", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    report = run_experiments(
        photo=args.photo,
        ios_evidence=args.ios_evidence,
        ios_tensors=args.ios_tensors,
        ios_images=args.ios_images,
        model_reference_parity=args.model_reference_parity,
        detector_model=args.detector_model,
        classifier_model=args.classifier_model,
    )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
