import json
import struct
import sys
import tempfile
import unittest
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from validate_vision_seedbox_poc import validate


IOS_27_RUNTIME = "com.apple.CoreSimulator.SimRuntime.iOS-27-0 · iPhone 17"


def write_png(path: Path, width: int, height: int) -> None:
    def chunk(name, content):
        body = name + content
        return struct.pack(">I", len(content)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    scanlines = b"".join(b"\x00" + bytes(width) for _ in range(height))
    payload = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(scanlines)) + chunk(b"IEND", b"")
    path.write_bytes(payload)


class VisionSeedBoxPOCValidationTests(unittest.TestCase):
    def setUp(self):
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary_directory.name) / "vision-seedbox-poc"
        self.attempt_directory = self.root / "attempt-1"
        self.attempt_directory.mkdir(parents=True)

    def tearDown(self):
        self.temporary_directory.cleanup()

    def write_report(self, mode_status="MASK_OUTPUT_READY_DIAGNOSTIC_ONLY"):
        qualities = []
        for quality in ("fast", "balanced", "accurate"):
            mode = {
                "quality_level": quality,
                "status": mode_status,
                "duration_ms": 12.5,
                "mask_width": 20,
                "mask_height": 10,
                "restored_width": 30,
                "restored_height": 15,
            }
            if mode_status == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY":
                for name, width, height in (
                    (f"raw-{quality}.png", 20, 10),
                    (f"restored-{quality}.png", 30, 15),
                    (f"overlay-{quality}.png", 30, 15),
                ):
                    write_png(self.attempt_directory / name, width, height)
                mode.update({
                    "raw_mask_file": f"raw-{quality}.png",
                    "restored_mask_file": f"restored-{quality}.png",
                    "overlay_file": f"overlay-{quality}.png",
                })
            qualities.append(mode)

        report = {
            "schema_version": 1,
            "status": "SEEDBOX_RUNTIME_MASKS_RETURNED" if mode_status == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY" else "THREE_QUALITY_REQUESTS_RAN_NO_MASK_CONFIRMED",
            "attempt_id": "attempt-1",
            "photo_sha256": "a" * 64,
            "source_sha": "b" * 40,
            "production_mask_admitted": False,
            "vision_api_revision": "revision-1",
            "vision_asset_status_before": "notReady",
            "vision_asset_download_status": "DOWNLOAD_COMPLETED",
            "vision_asset_download_duration_ms": 320.0,
            "vision_asset_status_after_download": "ready",
            "vision_asset_status_after_ready_wait": "ready",
            "vision_asset_ready_wait_outcome": "READY_AFTER_DOWNLOAD_OR_POLL",
            "vision_asset_ready_wait_duration_ms": 0.1,
            "vision_asset_ready_wait_max_ms": 8000,
            "vision_asset_status_query_max_ms": 2000,
            "vision_asset_status_timeline": [
                {"phase": "before_download", "status": "notReady", "query_outcome": "RETURNED", "query_started": True, "query_duration_ms": 0.1, "elapsed_ms": 0.1, "error": None},
                {"phase": "immediately_after_download", "status": "ready", "query_outcome": "RETURNED", "query_started": True, "query_duration_ms": 0.9, "elapsed_ms": 1.0, "error": None},
            ],
            "vision_failures": [],
            "foreground_instance_mask": {
                "provider_id": "VNGenerateForegroundInstanceMaskRequest",
                "api_revision": 1,
                "status": "NO_INSTANCE_MASK_OBSERVATION",
                "instance_count": 0,
                "production_mask_admitted": False,
            },
            "download_time_included_in_quality_request_duration": False,
            "quality_modes": qualities,
        }
        (self.attempt_directory / "vision-seedbox-poc.json").write_text(
            json.dumps(report),
            encoding="utf-8",
        )

    def test_accepts_three_quality_masks_with_matching_artifacts(self):
        self.write_report()

        result = validate(self.root, IOS_27_RUNTIME)

        self.assertEqual(result["status"], "SEEDBOX_RUNTIME_MASKS_RETURNED")
        self.assertEqual(result["quality_request_count"], 3)
        self.assertEqual(result["mask_return_count"], 3)

    def test_accepts_precise_simulator_runtime_blocker(self):
        result = validate(self.root, "com.apple.CoreSimulator.SimRuntime.iOS-18-5 · iPhone 16")

        self.assertEqual(result["status"], "VISION_DEVICE_RUNTIME_REQUIRED")

    def test_accepts_three_requests_that_return_no_mask(self):
        self.write_report(mode_status="REQUEST_FAILED")

        result = validate(self.root, IOS_27_RUNTIME)

        self.assertEqual(result["status"], "THREE_QUALITY_REQUESTS_RAN_NO_MASK_CONFIRMED")
        self.assertEqual(result["mask_return_count"], 0)

    def test_reports_asset_download_failure_without_claiming_quality_requests_ran(self):
        self.write_report(mode_status="ASSET_DOWNLOAD_FAILED")
        report_path = self.attempt_directory / "vision-seedbox-poc.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        report["status"] = "SEEDBOX_ASSET_DOWNLOAD_FAILED"
        report["vision_asset_download_status"] = "DOWNLOAD_FAILED"
        report["vision_asset_download_failure_code"] = "URLError"
        for mode in report["quality_modes"]:
            mode["duration_ms"] = 0
        report_path.write_text(json.dumps(report), encoding="utf-8")

        result = validate(self.root, IOS_27_RUNTIME)

        self.assertEqual(result["status"], "SEEDBOX_ASSET_DOWNLOAD_FAILED")
        self.assertEqual(result["quality_request_count"], 0)

    def test_skips_seedbox_quality_requests_when_assets_remain_unready(self):
        self.write_report(mode_status="SKIPPED_ASSET_NOT_READY")
        report_path = self.attempt_directory / "vision-seedbox-poc.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        report["status"] = "SEEDBOX_ASSET_NOT_READY"
        report["vision_asset_status_after_download"] = "notReady"
        report["vision_asset_status_after_ready_wait"] = "notReady"
        report["vision_asset_ready_wait_outcome"] = "ASSET_NOT_READY_TIMEOUT"
        report["vision_asset_ready_wait_duration_ms"] = 7_999.0
        report["vision_asset_ready_wait_max_ms"] = 8_000
        report["vision_asset_status_timeline"].append({
            "phase": "ready_poll_16",
            "status": "notReady",
            "query_outcome": "RETURNED",
            "query_started": True,
            "query_duration_ms": 100.0,
            "elapsed_ms": 7_999.0,
            "error": None,
        })
        for mode in report["quality_modes"]:
            mode["duration_ms"] = 0
        report_path.write_text(json.dumps(report), encoding="utf-8")

        result = validate(self.root, IOS_27_RUNTIME)

        self.assertEqual(result["quality_request_count"], 0)
        self.assertEqual(result["asset_status_after_wait"], "notReady")

    def test_accepts_bounded_status_query_timeout_without_seedbox_requests(self):
        self.write_report(mode_status="SKIPPED_ASSET_NOT_READY")
        report_path = self.attempt_directory / "vision-seedbox-poc.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        report["status"] = "SEEDBOX_ASSET_NOT_READY"
        report["vision_asset_status_after_download"] = "unknown"
        report["vision_asset_status_after_ready_wait"] = "unknown"
        report["vision_asset_ready_wait_outcome"] = "ASSET_STATUS_QUERY_TIMEOUT"
        report["vision_asset_ready_wait_duration_ms"] = 8_000
        report["vision_asset_status_timeline"].append({
            "phase": "immediately_after_download",
            "status": "unknown",
            "query_outcome": "TIMED_OUT",
            "query_started": True,
            "query_duration_ms": 2_000,
            "elapsed_ms": 8_000,
            "error": {"domain": "Yujian.VisionAssetStatusQuery", "code": 1},
        })
        for mode in report["quality_modes"]:
            mode["duration_ms"] = 0
        report_path.write_text(json.dumps(report), encoding="utf-8")

        result = validate(self.root, IOS_27_RUNTIME)

        self.assertEqual(result["quality_request_count"], 0)
        self.assertEqual(result["asset_ready_wait_outcome"], "ASSET_STATUS_QUERY_TIMEOUT")

    def test_rejects_status_query_duration_over_its_deadline(self):
        self.write_report()
        report_path = self.attempt_directory / "vision-seedbox-poc.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        report["vision_asset_status_timeline"][0]["query_duration_ms"] = 2_251
        report_path.write_text(json.dumps(report), encoding="utf-8")

        with self.assertRaisesRegex(ValueError, "per-query deadline"):
            validate(self.root, IOS_27_RUNTIME)

    def test_accepts_cancelled_vision_query_without_starting_quality_requests(self):
        self.write_report(mode_status="SKIPPED_CANCELLED")
        report_path = self.attempt_directory / "vision-seedbox-poc.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        report["status"] = "SEEDBOX_CANCELLED"
        report["vision_asset_status_after_ready_wait"] = "unknown"
        report["vision_asset_ready_wait_outcome"] = "WAIT_CANCELLED"
        report["vision_asset_status_timeline"].append({
            "phase": "ready_poll_1",
            "status": "unknown",
            "query_outcome": "CANCELLED",
            "query_started": True,
            "query_duration_ms": 10.0,
            "elapsed_ms": 10.0,
            "error": None,
        })
        report["foreground_instance_mask"]["status"] = "CANCELLED"
        for mode in report["quality_modes"]:
            mode["duration_ms"] = 0
        report_path.write_text(json.dumps(report), encoding="utf-8")

        result = validate(self.root, IOS_27_RUNTIME)

        self.assertEqual(result["status"], "SEEDBOX_CANCELLED")
        self.assertEqual(result["quality_request_count"], 0)

    def test_accepts_preflight_status_timeout_without_downloading_or_probing(self):
        self.write_report(mode_status="SKIPPED_ASSET_NOT_READY")
        report_path = self.attempt_directory / "vision-seedbox-poc.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        report["status"] = "SEEDBOX_ASSET_NOT_READY"
        report["vision_asset_status_before"] = "unknown"
        report["vision_asset_download_status"] = "ASSET_STATUS_QUERY_TIMEOUT"
        report["vision_asset_download_duration_ms"] = 0
        report["vision_asset_download_failure_code"] = "STATUS_QUERY_TIMED_OUT_BEFORE_DOWNLOAD"
        report["vision_asset_status_after_download"] = "unknown"
        report["vision_asset_status_after_ready_wait"] = "unknown"
        report["vision_asset_ready_wait_outcome"] = "ASSET_STATUS_QUERY_TIMEOUT"
        report["vision_asset_ready_wait_duration_ms"] = 0
        report["vision_asset_status_timeline"][0].update({"status": "unknown", "query_outcome": "TIMED_OUT", "query_duration_ms": 2_000})
        report["vision_asset_status_timeline"].append({
            "phase": "after_download_not_run_status_query_failed",
            "status": "unknown",
            "query_outcome": "TIMED_OUT",
            "query_started": False,
            "query_duration_ms": None,
            "elapsed_ms": 1.0,
            "error": {"domain": "Yujian.VisionAssetStatusQuery", "code": 1},
        })
        for mode in report["quality_modes"]:
            mode["duration_ms"] = 0
        report_path.write_text(json.dumps(report), encoding="utf-8")

        result = validate(self.root, IOS_27_RUNTIME)

        self.assertEqual(result["asset_download_status"], "ASSET_STATUS_QUERY_TIMEOUT")
        self.assertEqual(result["quality_request_count"], 0)

    def test_rejects_any_quality_request_while_assets_are_unready(self):
        self.write_report(mode_status="REQUEST_FAILED")
        report_path = self.attempt_directory / "vision-seedbox-poc.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        report["status"] = "SEEDBOX_ASSET_NOT_READY_ONE_PROBE_FAILED"
        report["vision_asset_status_after_download"] = "notReady"
        report["vision_asset_status_after_ready_wait"] = "notReady"
        report["vision_asset_ready_wait_outcome"] = "ASSET_NOT_READY_TIMEOUT"
        report["vision_asset_ready_wait_duration_ms"] = 5_000
        report["quality_modes"][1]["status"] = "REQUEST_FAILED"
        report["quality_modes"][2]["status"] = "SKIPPED_ASSET_NOT_READY"
        report["quality_modes"][2]["duration_ms"] = 0
        report_path.write_text(json.dumps(report), encoding="utf-8")

        with self.assertRaisesRegex(ValueError, "quality requests were issued while Vision assets stayed unready"):
            validate(self.root, IOS_27_RUNTIME)

    def test_rejects_asset_readiness_wait_overrun(self):
        self.write_report(mode_status="SKIPPED_ASSET_NOT_READY")
        report_path = self.attempt_directory / "vision-seedbox-poc.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        report["status"] = "SEEDBOX_ASSET_NOT_READY"
        report["vision_asset_status_after_download"] = "notReady"
        report["vision_asset_status_after_ready_wait"] = "notReady"
        report["vision_asset_ready_wait_outcome"] = "ASSET_NOT_READY_TIMEOUT"
        report["vision_asset_ready_wait_duration_ms"] = 9_001
        for mode in report["quality_modes"]:
            mode["duration_ms"] = 0
        report_path.write_text(json.dumps(report), encoding="utf-8")

        with self.assertRaisesRegex(ValueError, "asset ready wait exceeded its finite timeout"):
            validate(self.root, IOS_27_RUNTIME)

    def test_accepts_foreground_instance_mask_with_real_artifacts(self):
        self.write_report(mode_status="REQUEST_FAILED")
        report_path = self.attempt_directory / "vision-seedbox-poc.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        for name, width, height in (
            ("raw-mask-foreground-instance.png", 20, 10),
            ("restored-mask-foreground-instance.png", 30, 15),
            ("overlay-foreground-instance.png", 30, 15),
        ):
            write_png(self.attempt_directory / name, width, height)
        report["status"] = "FOREGROUND_INSTANCE_MASK_RETURNED"
        report["foreground_instance_mask"].update({
            "status": "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY",
            "instance_count": 2,
            "selected_instance_index": 1,
            "detector_bbox_overlap_iou": 0.42,
            "mask_width": 20,
            "mask_height": 10,
            "restored_width": 30,
            "restored_height": 15,
            "raw_mask_file": "raw-mask-foreground-instance.png",
            "restored_mask_file": "restored-mask-foreground-instance.png",
            "overlay_file": "overlay-foreground-instance.png",
        })
        report_path.write_text(json.dumps(report), encoding="utf-8")

        result = validate(self.root, IOS_27_RUNTIME)

        self.assertEqual(result["foreground_mask_return_count"], 1)
        self.assertEqual(result["status"], "FOREGROUND_INSTANCE_MASK_RETURNED")

    def test_rejects_missing_mode(self):
        self.write_report()
        report_path = self.attempt_directory / "vision-seedbox-poc.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        report["quality_modes"].pop()
        report_path.write_text(json.dumps(report), encoding="utf-8")

        with self.assertRaisesRegex(ValueError, "Fast/Balanced/Accurate"):
            validate(self.root, IOS_27_RUNTIME)

    def test_rejects_missing_asset_download_timing(self):
        self.write_report()
        report_path = self.attempt_directory / "vision-seedbox-poc.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        report.pop("vision_asset_download_duration_ms")
        report_path.write_text(json.dumps(report), encoding="utf-8")

        with self.assertRaisesRegex(ValueError, "asset download duration"):
            validate(self.root, IOS_27_RUNTIME)

    def test_rejects_missing_mask_artifact(self):
        self.write_report()
        (self.attempt_directory / "raw-fast.png").unlink()

        with self.assertRaisesRegex(ValueError, "mask artifact is missing"):
            validate(self.root, IOS_27_RUNTIME)


if __name__ == "__main__":
    unittest.main()
