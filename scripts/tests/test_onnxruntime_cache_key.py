import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


class RuntimeCacheKeyTests(unittest.TestCase):
    def test_key_binds_checked_in_dependency_lock_and_emits_exact_legacy_identity(self):
        result = subprocess.run(
            [
                sys.executable,
                str(ROOT / "scripts/onnxruntime_cache_key.py"),
                "Xcode 16.4\nBuild version 16F6",
                "18.5",
                "18.5",
            ],
            check=True,
            capture_output=True,
            text=True,
        )
        payload = json.loads(result.stdout)
        lock_sha256 = hashlib.sha256((ROOT / "Podfile.lock.template").read_bytes()).hexdigest()

        self.assertEqual(payload["identity"]["dependency_lock_file"], "Podfile.lock.template")
        self.assertEqual(payload["identity"]["dependency_lock_sha256"], lock_sha256)
        self.assertNotIn("pod_lock_sha256", payload["identity"])
        self.assertEqual(payload["legacy_identity"]["pod_lock_sha256"], "absent")
        self.assertEqual(len(payload["fingerprint"]), 64)
        self.assertEqual(len(payload["legacy_fingerprint"]), 64)

    def test_materialized_pod_lock_has_the_runner_specific_runtime_path(self):
        with tempfile.TemporaryDirectory() as temporary_directory:
            output_path = Path(temporary_directory) / "Podfile.lock"
            runtime_path = Path(temporary_directory) / "runner" / "yujian-onnxruntime-pods-1.29.0"
            subprocess.run(
                [
                    sys.executable,
                    str(ROOT / "scripts/materialize_podfile_lock.py"),
                    str(runtime_path),
                    "--output",
                    str(output_path),
                ],
                check=True,
                capture_output=True,
                text=True,
            )
            materialized = output_path.read_text(encoding="utf-8")

        resolved_runtime_path = str(runtime_path.resolve())
        self.assertIn(f"{resolved_runtime_path}/onnxruntime-c", materialized)
        self.assertIn(f"{resolved_runtime_path}/onnxruntime-objc", materialized)
        self.assertIn("onnxruntime-objc: bb6d98c6caa5d9ab97c2feebbfb2f738a1a733e6", materialized)
        self.assertNotIn("__YUJIAN_ORT_PODS_DIR__", materialized)


if __name__ == "__main__":
    unittest.main()
