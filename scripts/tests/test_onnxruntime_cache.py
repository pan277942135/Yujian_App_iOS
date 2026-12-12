import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from onnxruntime_cache import promote_manifest, verify_manifest, write_manifest


class RuntimeCacheManifestTests(unittest.TestCase):
    def setUp(self):
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary_directory.name) / "pods"
        for pod_name in ("onnxruntime-objc", "onnxruntime-c"):
            pod_directory = self.root / pod_name
            pod_directory.mkdir(parents=True)
            (pod_directory / f"{pod_name}.podspec").write_text("Pod::Spec.new {}\n", encoding="utf-8")
        framework = self.root / "onnxruntime-objc" / "Frameworks" / "ORT.framework"
        framework.mkdir(parents=True)
        (framework / "ORT").write_bytes(b"verified runtime fixture")

    def tearDown(self):
        self.temporary_directory.cleanup()

    def test_manifest_accepts_unchanged_runtime_files(self):
        write_manifest(self.root, "cache-key-1")

        self.assertEqual(verify_manifest(self.root, "cache-key-1"), (True, "manifest and all cached files verified"))

    def test_manifest_rejects_modified_runtime_files(self):
        write_manifest(self.root, "cache-key-1")
        binary = self.root / "onnxruntime-objc" / "Frameworks" / "ORT.framework" / "ORT"
        binary.write_bytes(b"corrupt runtime fixture")

        valid, reason = verify_manifest(self.root, "cache-key-1")

        self.assertFalse(valid)
        self.assertEqual(reason, "file inventory or checksum mismatch")

    def test_manifest_rejects_cache_key_mismatch(self):
        write_manifest(self.root, "cache-key-1")

        valid, reason = verify_manifest(self.root, "cache-key-2")

        self.assertFalse(valid)
        self.assertEqual(reason, "manifest identity mismatch")

    def test_manifest_promotes_only_a_verified_legacy_cache(self):
        write_manifest(self.root, "legacy-key")

        self.assertEqual(
            verify_manifest(self.root, "current-key", "legacy-key"),
            (True, "legacy cache and all cached files verified; promotion required"),
        )
        promote_manifest(self.root, "current-key", "legacy-key")

        self.assertEqual(verify_manifest(self.root, "current-key"), (True, "manifest and all cached files verified"))

    def test_manifest_does_not_promote_modified_legacy_cache(self):
        write_manifest(self.root, "legacy-key")
        binary = self.root / "onnxruntime-objc" / "Frameworks" / "ORT.framework" / "ORT"
        binary.write_bytes(b"modified legacy fixture")

        with self.assertRaisesRegex(ValueError, "file inventory or checksum mismatch"):
            promote_manifest(self.root, "current-key", "legacy-key")

        self.assertEqual(verify_manifest(self.root, "legacy-key")[1], "file inventory or checksum mismatch")

    def test_manifest_rejects_symlink_outside_runtime_directory(self):
        outside = Path(self.temporary_directory.name) / "outside"
        outside.write_text("not part of the runtime", encoding="utf-8")
        link = self.root / "onnxruntime-c" / "escape"
        link.symlink_to("../../outside")

        with self.assertRaisesRegex(ValueError, "escapes the runtime directory"):
            write_manifest(self.root, "cache-key-1")


if __name__ == "__main__":
    unittest.main()
