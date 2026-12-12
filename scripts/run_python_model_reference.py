#!/usr/bin/env python3
"""Run the pinned ONNX/TFLite models as a Python reference, not Android parity."""

from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import math
from pathlib import Path
from importlib.metadata import version

import numpy as np
import onnxruntime as ort
from PIL import Image, ImageOps
from ai_edge_litert.interpreter import Interpreter


REPOSITORY = Path(__file__).resolve().parents[1]
DETECTOR_PATH = REPOSITORY / "Models/Detector/fish_detector_yolox_nano_v0_1.onnx"
CLASSIFIER_PATH = REPOSITORY / "Models/Classifier/fish_classifier_v0_2.tflite"
CLASS_MAP_PATH = REPOSITORY / "Models/Manifests/class_map.json"
DETECTOR_SHA256 = "98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1"
CLASSIFIER_SHA256 = "29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18"
ANDROID_SOURCE = {
    "repository": "pan277942135/Yujian_App_Aistudio",
    "branch": "main",
    "commit": "ff46dd97464e03e78b6930fdc8c2dcbd2c32fb2d",
}


def sha256(contents: bytes) -> str:
    return hashlib.sha256(contents).hexdigest()


def write_tensor_artifact(
    directory: Path,
    report_directory: Path,
    name: str,
    tensor: np.ndarray,
) -> str:
    destination = directory / f"{name}.f32le.gz"
    destination.parent.mkdir(parents=True, exist_ok=True)
    little_endian = np.asarray(tensor, dtype=np.dtype("<f4"), order="C")
    with destination.open("wb") as output:
        output.write(gzip.compress(little_endian.tobytes(order="C"), mtime=0))
    return destination.resolve().relative_to(report_directory.resolve()).as_posix()


def assess_fish(detections: list[dict]) -> tuple[str, dict | None, list[dict]]:
    strong = [item for item in detections if item["confidence"] >= 0.35]
    weak = [item for item in detections if 0.20 <= item["confidence"] < 0.35]
    ranked = sorted(strong, key=lambda item: item["confidence"] * math.sqrt(item["area_ratio"]), reverse=True)
    if not ranked:
        return ("uncertain", weak[0] if weak else None, weak) if weak else ("no_fish", None, [])
    primary = ranked[0]
    if len(ranked) != 1:
        return "multiple_fish", primary, ranked
    x1, y1, x2, y2 = primary["bbox_xyxy_normalized_top_left"]
    if min(x1, y1) <= 0.015 or max(x2, y2) >= 0.985:
        return "incomplete_fish", primary, ranked
    if primary["area_ratio"] < 0.08:
        return "fish_too_small", primary, ranked
    return "ready", primary, ranked


def nms(rows: np.ndarray, scale: float, source_width: int, source_height: int) -> list[dict]:
    detections: list[dict] = []
    for row_index, row in enumerate(rows):
        if len(row) < 6 or not np.isfinite(row[:6]).all():
            continue
        confidence = float(row[4] * row[5])
        if confidence < 0.20:
            continue
        center_x, center_y, width, height = (float(value) for value in row[:4])
        box = [
            max(0.0, min(1.0, (center_x - width / 2) / scale / source_width)),
            max(0.0, min(1.0, (center_y - height / 2) / scale / source_height)),
            max(0.0, min(1.0, (center_x + width / 2) / scale / source_width)),
            max(0.0, min(1.0, (center_y + height / 2) / scale / source_height)),
        ]
        area = max(0.0, box[2] - box[0]) * max(0.0, box[3] - box[1])
        if area == 0:
            continue
        detections.append({"row": row_index, "confidence": confidence, "bbox_xyxy_normalized_top_left": box, "area_ratio": area})

    detections.sort(key=lambda item: (-item["confidence"], item["row"]))
    kept: list[dict] = []
    for candidate in detections:
        x1, y1, x2, y2 = candidate["bbox_xyxy_normalized_top_left"]
        suppressed = False
        for current in kept:
            cx1, cy1, cx2, cy2 = current["bbox_xyxy_normalized_top_left"]
            overlap = max(0.0, min(x2, cx2) - max(x1, cx1)) * max(0.0, min(y2, cy2) - max(y1, cy1))
            union = candidate["area_ratio"] + current["area_ratio"] - overlap
            if union > 0 and overlap / union > 0.45:
                suppressed = True
                break
        if not suppressed:
            kept.append(candidate)
    return kept


def expanded_box(box: list[float], ratio: float = 0.15) -> list[float]:
    x1, y1, x2, y2 = box
    dx, dy = (x2 - x1) * ratio, (y2 - y1) * ratio
    return [max(0.0, x1 - dx), max(0.0, y1 - dy), min(1.0, x2 + dx), min(1.0, y2 + dy)]


def crop_classifier_input(image: Image.Image, crop_box: list[float]) -> np.ndarray:
    width, height = image.size
    x1, y1, x2, y2 = crop_box
    left = max(0, min(width - 1, math.floor(x1 * width)))
    top = max(0, min(height - 1, math.floor(y1 * height)))
    right = max(left + 1, min(width, math.ceil(x2 * width)))
    bottom = max(top + 1, min(height, math.ceil(y2 * height)))
    crop = image.crop((left, top, right, bottom))
    scale = min(224 / crop.width, 224 / crop.height)
    resized_width = max(1, int(crop.width * scale))
    resized_height = max(1, int(crop.height * scale))
    resized = crop.resize((resized_width, resized_height), Image.Resampling.BILINEAR)
    canvas = Image.new("RGB", (224, 224), (124, 116, 104))
    canvas.paste(resized, ((224 - resized_width) // 2, (224 - resized_height) // 2))
    values = np.asarray(canvas, dtype=np.float32) / 255.0
    values = (values - np.asarray([0.485, 0.456, 0.406], dtype=np.float32)) / np.asarray(
        [0.229, 0.224, 0.225], dtype=np.float32
    )
    return values.transpose(2, 0, 1)[None, ...].astype(np.float32, copy=False)


def run(photo_path: Path, tensor_artifacts_directory: Path | None = None, report_directory: Path | None = None) -> dict:
    photo_bytes = photo_path.read_bytes()
    detector_bytes = DETECTOR_PATH.read_bytes()
    classifier_bytes = CLASSIFIER_PATH.read_bytes()
    if sha256(detector_bytes) != DETECTOR_SHA256 or sha256(classifier_bytes) != CLASSIFIER_SHA256:
        raise ValueError("model SHA-256 does not match the frozen Android source assets")

    image = ImageOps.exif_transpose(Image.open(photo_path)).convert("RGB")
    source_width, source_height = image.size
    input_size = 416
    scale = min(input_size / source_width, input_size / source_height)
    draw_width = max(1, int(source_width * scale))
    draw_height = max(1, int(source_height * scale))
    resized = image.resize((draw_width, draw_height), Image.Resampling.BILINEAR)
    canvas = Image.new("RGB", (input_size, input_size), (114, 114, 114))
    canvas.paste(resized, (0, 0))
    detector_input = np.asarray(canvas, dtype=np.float32)[..., ::-1].transpose(2, 0, 1)[None, ...].copy()

    detector = ort.InferenceSession(str(DETECTOR_PATH), providers=["CPUExecutionProvider"])
    detector_output = detector.run(None, {"images": detector_input})[0]
    detections = nms(detector_output.reshape(-1, 6), scale, source_width, source_height)
    status, primary, strong = assess_fish(detections)

    classifier_result: dict
    classifier_input: np.ndarray | None = None
    if status != "ready" or primary is None:
        classifier_result = {"status": "NOT_RUN_QUALITY_GATE_REJECTED"}
    else:
        crop_box = expanded_box(primary["bbox_xyxy_normalized_top_left"])
        classifier_input = crop_classifier_input(image, crop_box)
        interpreter = Interpreter(model_path=str(CLASSIFIER_PATH), num_threads=1)
        interpreter.allocate_tensors()
        input_details = interpreter.get_input_details()[0]
        output_details = interpreter.get_output_details()[0]
        if input_details["shape"].tolist() != [1, 3, 224, 224] or output_details["shape"].tolist() != [1, 15]:
            raise ValueError("TFLite tensor contract mismatch")
        interpreter.set_tensor(input_details["index"], classifier_input)
        interpreter.invoke()
        logits = interpreter.get_tensor(output_details["index"]).reshape(-1).astype(np.float32)
        if logits.shape != (15,) or not np.isfinite(logits).all():
            raise ValueError("TFLite output is not 15 finite float logits")
        shifted = logits - logits.max()
        probabilities = np.exp(shifted) / np.exp(shifted).sum()
        classes = json.loads(CLASS_MAP_PATH.read_text(encoding="utf-8"))["classes"]
        ranked = sorted(range(15), key=lambda index: (-float(probabilities[index]), index))
        classifier_result = {
            "status": "EXECUTED_REFERENCE_ONLY",
            "runtime": f"ai-edge-litert {version('ai-edge-litert')}",
            "input_shape": list(classifier_input.shape),
            "input_tensor_sha256": sha256(classifier_input.tobytes(order="C")),
            "output_shape": [1, 15],
            "output_tensor_sha256": sha256(logits.tobytes(order="C")),
            "logits": [float(value) for value in logits],
            "predictions_top_3": [
                {
                    "rank": rank + 1,
                    "class_index": index,
                    "species_key": classes[index]["species_key"],
                    "common_name_zh": classes[index]["common_name_zh"],
                    "confidence": float(probabilities[index]),
                }
                for rank, index in enumerate(ranked[:3])
            ],
        }

    return {
        "evidence_type": "MODEL_REFERENCE_ONLY_NOT_ANDROID_IOS_RUNTIME_PARITY",
        "upstream_contract_source": ANDROID_SOURCE,
        "photo": {
            "filename": photo_path.name,
            "sha256": sha256(photo_bytes),
            "width": source_width,
            "height": source_height,
        },
        "models": {
            "detector": {
                "model_id": "DET_FISH_v0.3",
                "sha256": DETECTOR_SHA256,
                "runtime": f"onnxruntime {ort.__version__}",
                "input_shape": list(detector_input.shape),
                "input_tensor_sha256": sha256(detector_input.tobytes(order="C")),
                "output_shape": list(detector_output.shape),
                "output_tensor_sha256": sha256(detector_output.tobytes(order="C")),
                "raw_output_values": [float(value) for value in detector_output.reshape(-1)],
                "orientation": "ORIGINAL",
                "detections_after_nms": detections,
            },
            "classifier": {
                "model_id": "MODEL_CROP_M1_v0.2",
                "sha256": CLASSIFIER_SHA256,
                **classifier_result,
            },
        },
        "tensor_artifacts": (
            {
                "detector_input": write_tensor_artifact(
                    tensor_artifacts_directory,
                    report_directory or REPOSITORY,
                    "detector-input",
                    detector_input,
                ),
                **(
                    {
                        "classifier_input": write_tensor_artifact(
                            tensor_artifacts_directory,
                            report_directory or REPOSITORY,
                            "classifier-input",
                            classifier_input,
                        )
                    }
                    if classifier_input is not None
                    else {}
                ),
            }
            if tensor_artifacts_directory is not None
            else {}
        ),
        "single_fish_quality_gate": {
            "status": status,
            "classifier_eligible": status == "ready",
            "strong_detection_count": len(strong),
            "primary_detection": primary,
        },
        "parity_status": {
            "python_model_reference": "EXECUTED",
            "android_runtime": "NOT_AVAILABLE_IN_THIS_RUN",
            "ios_runtime": "NOT_AVAILABLE_IN_THIS_LINUX_CLOUD_RUN",
            "full_android_ios_runtime_parity": "PENDING",
        },
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--photo", type=Path, default=REPOSITORY / "Tests/UITests/Resources/yellow_catfish_cc_by_3_0.jpg")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--tensor-artifacts-dir", type=Path)
    args = parser.parse_args()
    output_path = args.output.resolve() if args.output else None
    report = run(
        args.photo,
        tensor_artifacts_directory=args.tensor_artifacts_dir,
        report_directory=output_path.parent if output_path else REPOSITORY,
    )
    encoded = json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    if output_path:
        output_path.parent.mkdir(parents=True, exist_ok=True)
        output_path.write_text(encoded, encoding="utf-8")
    else:
        print(encoded, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
