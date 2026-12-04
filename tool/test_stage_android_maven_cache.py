"""Guard the Android dependency cache scope and workflow trust boundary."""

import subprocess
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from stage_android_maven_cache import stage


ROOT = Path(__file__).resolve().parent.parent


class AndroidMavenCacheTest(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        self.home = root / "home"
        self.destination = root / "runner" / "oscc-android-maven"

    def write(self, path: str, value: str = "fixture") -> Path:
        file = self.home / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(value, encoding="utf-8")
        return file

    def test_only_public_dependency_directories_are_staged(self):
        self.write("caches/modules-2/files-2.1/org.example/sample/1.0/hash/sample.pom")
        self.write("caches/modules-2/metadata-2.107/descriptors.bin")
        hidden = self.write("gradle.properties", "synthetic-only")
        for excluded in [
            "init.d/init.gradle", "wrapper/dists/gradle.zip",
            "caches/build-cache-1/task.bin", "caches/modules-2/modules-2.lock",
            "caches/modules-2/gc.properties", "caches/modules-2/metadata-2.notes/ignored",
            "caches/modules-2/metadata-2.107/dependency.lock",
            "caches/modules-2/files-2.1/gc.properties",
        ]:
            self.write(excluded)
        (self.home / "caches/modules-2/files-2.1/local-link").symlink_to(hidden)
        self.assertTrue(stage(self.home, self.destination))
        files = {
            file.relative_to(self.destination).as_posix()
            for file in self.destination.rglob("*") if file.is_file()
        }
        self.assertEqual(files, {
            "modules-2/files-2.1/org.example/sample/1.0/hash/sample.pom",
            "modules-2/metadata-2.107/descriptors.bin",
        })

    def test_no_incomplete_cache_or_existing_restoration_is_replaced(self):
        self.write("caches/modules-2/files-2.1/pom")
        self.assertFalse(stage(self.home, self.destination))
        self.assertFalse(self.destination.exists())
        self.write("caches/modules-2/metadata-2.107/content")
        self.destination.mkdir(parents=True)
        marker = self.destination / "existing"
        marker.write_text("keep", encoding="utf-8")
        self.assertFalse(stage(self.home, self.destination))
        self.assertEqual(marker.read_text(encoding="utf-8"), "keep")

    def test_cli_reports_usable_stage_to_workflow(self):
        self.write("caches/modules-2/files-2.1/pom")
        self.write("caches/modules-2/metadata-2.107/content")
        command = [
            sys.executable, str(ROOT / "tool/stage_android_maven_cache.py"),
            str(self.home), str(self.destination),
        ]
        first = subprocess.run(command, check=True, capture_output=True, text=True, timeout=10)
        second = subprocess.run(command, check=True, capture_output=True, text=True, timeout=10)
        self.assertEqual(first.stdout, "staged=true\n")
        self.assertEqual(second.stdout, "staged=false\n")

    def test_workflow_save_follows_successful_apk_handoff_only_on_push(self):
        workflow = (ROOT / ".github/workflows/flutter-quality.yml").read_text(encoding="utf-8")
        quality, native = workflow.split("\n  android-preview:", 1)
        for portion in [quality, native]:
            self.assertIn("uses: ./.github/actions/restore-android-maven-cache", portion)
        self.assertNotIn("actions/cache/save@", native)
        self.assertIn("permissions:\n  contents: read", workflow)
        self.assertNotIn("pull_request_target:", workflow)
        upload = quality.index("uses: actions/upload-artifact")
        seed = quality.index("tool/stage_android_maven_cache.py")
        save = quality.index("uses: actions/cache/save@")
        self.assertLess(upload, seed)
        self.assertLess(seed, save)
        self.assertEqual(quality.count("github.event_name == 'push'"), 2)
        self.assertEqual(quality.count("github.repository == 'somildholakia/Open-Source-Command-Center'"), 2)
        self.assertIn("steps.maven-seed.outputs.staged == 'true'", quality[seed:save])
        self.assertNotIn("continue-on-error:", quality)
        self.assertNotIn("continue-on-error:", native)

    def test_only_exact_restore_is_enabled_as_read_only_maven_cache(self):
        action = (ROOT / ".github/actions/restore-android-maven-cache/action.yml").read_text(encoding="utf-8")
        self.assertRegex(action, r"actions/cache/restore@[0-9a-f]{40}\b")
        self.assertNotIn("restore-keys:", action)
        guard = action.index("steps.restore.outputs.cache-hit == 'true'")
        self.assertLess(guard, action.index("chmod -R a-w"))
        self.assertLess(guard, action.index("GRADLE_RO_DEP_CACHE="))
        for required in ["pubspec.lock", "gradle-wrapper.properties", "inputs.flutter-version", "verification-metadata.xml"]:
            self.assertIn(required, action)


if __name__ == "__main__":
    unittest.main()
