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
