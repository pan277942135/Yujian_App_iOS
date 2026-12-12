import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from validate_materialized_podfile_lock import validate_lock


ROOT = Path(__file__).resolve().parents[2]


class MaterializedPodfileLockTests(unittest.TestCase):
    def test_allows_only_local_ort_checksums_to_change(self):
        template = (ROOT / "Podfile.lock.template").read_text(encoding="utf-8")
        with tempfile.TemporaryDirectory() as temporary_directory:
            runtime_directory = Path(temporary_directory) / "runtime pods"
            materialized = template.replace(
                "__YUJIAN_ORT_PODS_DIR__", str(runtime_directory.resolve())
            )
            materialized = materialized.replace(
                "onnxruntime-c: 8392ac1a8245c44cf390c88afeb70eb7b2d9e9e7",
                "onnxruntime-c: f065d2e554604f556109d8cb043887e17960cc0e",
            ).replace(
                "onnxruntime-objc: bb6d98c6caa5d9ab97c2feebbfb2f738a1a733e6",
                "onnxruntime-objc: f74b7d73faa40ba0a3dd6809df861f1aa6a76d4a",
            )

            validate_lock(template, materialized, runtime_directory)

    def test_rejects_unrelated_dependency_drift(self):
        template = (ROOT / "Podfile.lock.template").read_text(encoding="utf-8")
        with tempfile.TemporaryDirectory() as temporary_directory:
            runtime_directory = Path(temporary_directory) / "runtime pods"
            materialized = template.replace(
                "__YUJIAN_ORT_PODS_DIR__", str(runtime_directory.resolve())
            )
            materialized = materialized.replace("TensorFlowLiteC (2.17.0)", "TensorFlowLiteC (2.18.0)")

            with self.assertRaisesRegex(ValueError, "differs from the frozen dependency template"):
                validate_lock(template, materialized, runtime_directory)


if __name__ == "__main__":
    unittest.main()
