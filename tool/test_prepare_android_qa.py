"""Regression tests for offline artifact and opt-in installed-APK preflight."""

import os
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
    android_user = "4918372"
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
        self.assertNotIn("Independently expected APK digest", report)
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
            path = f"package:{self.installed_path}\n"
            run.side_effect = [
                subprocess.CompletedProcess([], 0, output, "")
                for output in (
                    self.android_user + "\n",
                    path,
                    f"{self.digest}  {self.installed_path}\n",
                    path,
                    self.android_user + "\n",
                )
            ]
            report = prepare(
                self.apk, self.receipt, self.revision, self.serial,
                expected_apk_sha256=self.digest.upper(),
            )
        self.assertIn("Independently expected APK digest: matched", report)
        shell = ["adb", "-s", self.serial, "shell"]
        user_query = [*shell, "am", "get-current-user"]
        scoped_app = [*shell, "pm", "path", "--user", self.android_user, APP_ID]
        self.assertEqual([call.args[0] for call in run.call_args_list], [
            user_query, scoped_app,
            [*shell, "/system/bin/toybox", "sha256sum", self.installed_path],
            scoped_app, user_query,
        ])
        self.assertIn(
            "Installed APK digest: matched for the current Android user on the selected device (ADB).",
            report,
        )
        self.assertNotIn(self.serial, report)
        self.assertNotIn(self.android_user, report)
        self.assertNotIn(self.installed_path, report)
        self.assertEqual(report.count("| NOT RUN |"), 7)

    def test_cli_does_not_fall_back_to_the_primary_user_installation(self):
        adb = self.apk.with_name("adb")
        adb.write_text(
            f"#!{sys.executable}\n"
            "import os, sys\n"
            "assert sys.argv[1:4] == ['-s', os.environ['QA_DEVICE'], 'shell']\n"
            "args = sys.argv[4:]\n"
            "user = os.environ['QA_USER']\n"
            "package = os.environ['QA_PACKAGE']\n"
            "path = os.environ['QA_PATH']\n"
            "if args == ['am', 'get-current-user']:\n"
            "    print(user)\n"
            "elif args == ['pm', 'path', '--user', user, package]:\n"
            "    if os.environ['QA_INSTALLED'] == '1': print('package:' + path)\n"
            "elif args in (['pm', 'path', package], ['pm', 'path', '--user', '0', package]):\n"
            "    print('package:' + path)\n"
            "elif args == ['/system/bin/toybox', 'sha256sum', path]:\n"
            "    print(os.environ['QA_DIGEST'] + '  ' + path)\n"
            "else:\n"
            "    sys.exit(1)\n"
        )
        adb.chmod(0o700)
        env = dict(
            os.environ,
            PATH=os.pathsep.join([str(adb.parent), os.environ.get("PATH", "")]),
            QA_DEVICE=self.serial,
            QA_USER=self.android_user,
            QA_PACKAGE=APP_ID,
            QA_PATH=self.installed_path,
            QA_DIGEST=self.digest,
        )
        cli = [
            sys.executable, str(self.cli), "--apk", str(self.apk),
            "--receipt", str(self.receipt), "--revision", self.revision,
            "--serial", self.serial,
        ]
        result = subprocess.run(
            cli, env=dict(env, QA_INSTALLED="0"), capture_output=True, text=True,
        )
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("for the current Android user", result.stderr)
        self.assertEqual(result.stdout, "")
        accepted = subprocess.run(
            cli, env=dict(env, QA_INSTALLED="1"), capture_output=True, text=True,
            check=True,
        )
        self.assertIn("matched for the current Android user", accepted.stdout)
        for output in [result.stderr, accepted.stdout]:
            for secret in [self.serial, self.android_user, self.installed_path]:
                self.assertNotIn(secret, output)

    def test_unexpected_paths_splits_and_mismatched_installs_stop(self):
        unsafe = [
            f"package:{self.installed_path}; echo secret",
            "package:/data/app/other.application-hash/base.apk",
            f"package:/data/app/../{APP_ID}-hash/base.apk",
            f"package:{self.installed_path}\npackage:/data/app/split.apk",
            "",
        ]
        for response in unsafe:
            with self.subTest(response=response), patch(
                "prepare_android_qa.adb_read", side_effect=[self.android_user, response]
            ) as adb:
                with self.assertRaises(ReviewError):
                    check_installed(self.serial, self.digest)
                self.assertEqual(adb.call_count, 2)
        with patch("prepare_android_qa.adb_read", side_effect=[
            self.android_user,
            f"package:{self.installed_path}",
            f"{'e' * 64}  {self.installed_path}",
        ]):
            with self.assertRaisesRegex(ReviewError, "does not match"):
                check_installed(self.serial, self.digest)
        with patch("prepare_android_qa.adb_read") as adb:
            with self.assertRaises(ReviewError):
                check_installed("-x", self.digest)
            adb.assert_not_called()

    def test_unexpected_or_unavailable_current_user_stops_before_package_query(self):
        for user in ["", "-1", "User 10", "02", "0;echo data",
                     "10\n11", "１２", "999999999999"]:
            with self.subTest(user=user), patch("prepare_android_qa.adb_read", return_value=user) as adb:
                with self.assertRaisesRegex(ReviewError, "could not identify"):
                    check_installed(self.serial, self.digest)
                adb.assert_called_once_with(self.serial, "am", "get-current-user")

    def test_user_switch_and_reinstallation_refuse_to_attest(self):
        before = [
            self.android_user,
            f"package:{self.installed_path}",
            f"{self.digest}  {self.installed_path}",
        ]
        new_path = f"package:/data/app/{APP_ID}-new-install/base.apk"
        for response in ([new_path], [f"package:{self.installed_path}", "10"]):
            with self.subTest(response=response), patch(
                "prepare_android_qa.adb_read", side_effect=[*before, *response]
            ):
                with self.assertRaisesRegex(ReviewError, "changed during preflight") as error:
                    check_installed(self.serial, self.digest)
                self.assertNotIn(self.android_user, str(error.exception))
                self.assertNotIn(self.serial, str(error.exception))
                self.assertNotIn(self.installed_path, str(error.exception))

    def test_adb_errors_are_reported_without_identifying_details(self):
        failure = subprocess.CalledProcessError(
            1, ["adb", "-s", self.serial], stderr=f"{self.serial} denied"
        )
        with patch("prepare_android_qa.subprocess.run", side_effect=failure):
            with self.assertRaises(ReviewError) as error:
                check_installed(self.serial, self.digest)
        self.assertNotIn(self.serial, str(error.exception))

    def test_cli_binds_the_no_device_report_to_the_expected_raw_apk(self):
        cli = [sys.executable, str(self.cli), "--apk", str(self.apk), "--receipt",
               str(self.receipt), "--revision", self.revision,
               "--expected-apk-sha256", self.digest.upper()]
        exact = subprocess.run(cli, capture_output=True, text=True, check=True)
        self.assertIn("Independently expected APK digest: matched", exact.stdout)
        self.assertIn("Installed APK digest: NOT CHECKED", exact.stdout)
        with ZipFile(self.apk, "a") as archive:
            archive.writestr("different-build", "different bytes, same stamp")
        self.receipt.write_text(verify(self.apk, self.revision, self.version) + "\n")
        second = subprocess.run(cli, capture_output=True, text=True)
        self.assertEqual(second.returncode, 1)
        self.assertEqual(second.stdout, "")
        self.assertIn("does not match the independently expected digest", second.stderr)

    def test_untrusted_or_malformed_digest_does_not_touch_adb(self):
        for candidate, reason in [("b" * 64, "independently expected"),
                                  ("", "full SHA-256"), ("0" * 63, "full SHA-256")]:
            with self.subTest(candidate=candidate), patch("prepare_android_qa.adb_read") as adb:
                with self.assertRaisesRegex(ReviewError, reason):
                    prepare(self.apk, self.receipt, self.revision, self.serial,
                            expected_apk_sha256=candidate)
                adb.assert_not_called()
