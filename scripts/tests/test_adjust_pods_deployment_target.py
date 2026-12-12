import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from adjust_pods_deployment_target import adjust_pods_project, read_app_minimum


ROOT = Path(__file__).resolve().parents[2]


class PodsDeploymentTargetTests(unittest.TestCase):
    def test_reads_the_app_minimum_from_project_yml(self):
        self.assertEqual(read_app_minimum(ROOT / "project.yml"), "17.0")

    def test_raises_only_generated_pod_targets_below_the_app_minimum(self):
        source = """\
        A1 /* Debug */ = {
            buildSettings = {
                IPHONEOS_DEPLOYMENT_TARGET = 12.0;
            };
        };
        A2 /* Release */ = {
            buildSettings = {
                IPHONEOS_DEPLOYMENT_TARGET = 17.0;
            };
        };
        """
        with tempfile.TemporaryDirectory() as temporary_directory:
            project = Path(temporary_directory) / "project.pbxproj"
            project.write_text(source, encoding="utf-8")

            result = adjust_pods_project(project, "17.0")
            updated = project.read_text(encoding="utf-8")

        self.assertEqual(result["deployment_target_settings_found"], 2)
        self.assertEqual(result["lower_pod_targets_adjusted"], 1)
        self.assertEqual(updated.count("IPHONEOS_DEPLOYMENT_TARGET = 17.0;"), 2)

    def test_does_not_write_when_all_pods_meet_the_app_minimum(self):
        source = "IPHONEOS_DEPLOYMENT_TARGET = 17.0;\n"
        with tempfile.TemporaryDirectory() as temporary_directory:
            project = Path(temporary_directory) / "project.pbxproj"
            project.write_text(source, encoding="utf-8")

            result = adjust_pods_project(project, "17.0")
            persisted = project.read_text(encoding="utf-8")

        self.assertEqual(result["lower_pod_targets_adjusted"], 0)
        self.assertEqual(persisted, source)


if __name__ == "__main__":
    unittest.main()
