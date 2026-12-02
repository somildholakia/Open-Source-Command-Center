"""Regression tests for offline artifact and opt-in installed-APK preflight."""

import subprocess
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from zipfile import ZipFile

from prepare_android_qa import APP_ID, ReviewError, check_installed, prepare
from verify_review_apk import verify


class ManualQaTest(unittest.TestCase):
    revision = "b" * 40
    version = "1.2.3+4"
    serial = "sensitive-test-device-9"
    installed_path = f"/data/app/~~fixture/{APP_ID}-sign-hash==/base.apk"

    def setUp(self):
        scratch = TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.apk = Path(scratch.name) / "review.apk"
        with ZipFile(self.apk, "w") as archive:
            archive.writestr(
                "assets/flutter_assets/kernel_blob.bin",
                f"OSCC_REVIEW_V1|{self.revision}|{self.version}|END",
            )
            archive.writestr("other-entry", "receipt covers the entire archive")
        self.receipt = Path(scratch.name) / "build-evidence.txt"
        self.receipt.write_text(verify(self.apk, self.revision, self.version) + "\n")
        self.digest = self.receipt.read_text().splitlines()[-1].rsplit(" ", 1)[1]
        self.cli = Path(__file__).with_name("prepare_android_qa.py")

    def test_exact_report_can_be_generated_without_adb_and_gates_are_not_run(self):
        completed = subprocess.run(
            [sys.executable, str(self.cli), "--apk", str(self.apk),
             "--receipt", str(self.receipt), "--revision", self.revision],
            check=True,
            capture_output=True,
            text=True,
        )
        report = completed.stdout
        self.assertIn(self.revision, report)
        self.assertIn(self.digest, report)
        self.assertIn("Installed APK digest: NOT CHECKED", report)
        self.assertEqual(report.count("| NOT RUN |"), 7)
        self.assertNotIn(str(self.apk), report)

    def test_mismatch_refuses_before_touching_adb(self):
        for revision in ["a" * 40, self.revision[:8]]:
            with self.subTest(revision=revision), patch("prepare_android_qa.adb_read") as adb:
                with self.assertRaises(ReviewError):
                    prepare(self.apk, self.receipt, revision, self.serial)
                adb.assert_not_called()

        with ZipFile(self.apk, "a") as archive:
            archive.writestr("tampered", "extra content changes the digest")
        with self.assertRaisesRegex(ReviewError, "does not match"):
            prepare(self.apk, self.receipt, self.revision, None)

        completed = subprocess.run(
            [sys.executable, str(self.cli), "--apk", str(self.apk), "--receipt",
             str(self.receipt), "--revision", self.revision],
            capture_output=True,
            text=True,
        )
        self.assertEqual(completed.returncode, 1)
        self.assertEqual(completed.stdout, "")
        self.assertNotIn(str(self.apk), completed.stderr)

    def test_serial_is_used_only_for_read_only_adb_calls(self):
        with patch("prepare_android_qa.subprocess.run") as run:
            run.side_effect = [
                subprocess.CompletedProcess([], 0, f"package:{self.installed_path}\n", ""),
                subprocess.CompletedProcess([], 0, f"{self.digest}  {self.installed_path}\n", ""),
            ]
            report = prepare(self.apk, self.receipt, self.revision, self.serial)
        self.assertEqual([call.args[0] for call in run.call_args_list], [
            ["adb", "-s", self.serial, "shell", "pm", "path", APP_ID],
            ["adb", "-s", self.serial, "shell", "/system/bin/toybox", "sha256sum", self.installed_path],
        ])
        self.assertIn("Installed APK digest: matched on selected device (ADB).", report)
        self.assertNotIn(self.serial, report)
        self.assertNotIn(self.installed_path, report)
        self.assertEqual(report.count("| NOT RUN |"), 7)

    def test_unexpected_paths_splits_and_mismatched_installs_stop(self):
        unsafe = [
            f"package:{self.installed_path}; echo secret",
            "package:/data/app/other.application-hash/base.apk",
            f"package:/data/app/../{APP_ID}-hash/base.apk",
            f"package:{self.installed_path}\npackage:/data/app/split.apk",
            "",
        ]
        for response in unsafe:
            with self.subTest(response=response), patch("prepare_android_qa.adb_read", return_value=response) as adb:
                with self.assertRaises(ReviewError):
                    check_installed(self.serial, self.digest)
                self.assertEqual(adb.call_count, 1)
        with patch("prepare_android_qa.adb_read", side_effect=[
            f"package:{self.installed_path}",
            f"{'e' * 64}  {self.installed_path}",
        ]):
            with self.assertRaisesRegex(ReviewError, "does not match"):
                check_installed(self.serial, self.digest)
        with patch("prepare_android_qa.adb_read") as adb:
            with self.assertRaises(ReviewError):
                check_installed("-x", self.digest)
            adb.assert_not_called()

    def test_adb_errors_are_reported_without_identifying_details(self):
        failure = subprocess.CalledProcessError(
            1, ["adb", "-s", self.serial], stderr=f"{self.serial} denied"
        )
        with patch("prepare_android_qa.subprocess.run", side_effect=failure):
            with self.assertRaises(ReviewError) as error:
                check_installed(self.serial, self.digest)
        self.assertNotIn(self.serial, str(error.exception))
