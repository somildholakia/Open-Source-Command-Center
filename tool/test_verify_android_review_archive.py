"""Exercise the operator's archive-preflight CLI without Android or network."""

import hashlib
import subprocess
import sys
import unittest
import warnings
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

import verify_android_review_archive as preflight
from prepare_android_qa import render_manual_report
from smoke_review_apk_entry import SCAFFOLD_RGB, render_smoke_evidence
from verify_review_apk import verify


REVISION = "a" * 40
VERSION = "1.0.0+1"
CLI = Path(__file__).with_name("verify_android_review_archive.py").resolve()


class ReviewArchiveTest(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        apk = self.make_apk()
        self.receipt = verify(apk, REVISION, VERSION)
        self.members = {
            preflight.APK: apk.read_bytes(),
            preflight.RECEIPT: self.receipt + "\n",
            preflight.SMOKE: render_smoke_evidence(self.receipt),
            preflight.MANUAL: render_manual_report(self.receipt),
        }

    def make_apk(self, label: str = "original") -> Path:
        apk = self.root / f"{label}.apk"
        with ZipFile(apk, "w") as archive:
            archive.writestr(preflight.KERNEL, f"OSCC_REVIEW_V1|{REVISION}|{VERSION}|END")
            archive.writestr("fixture-label.txt", label)
        return apk

    def make_zip(self, members=None) -> Path:
        path = self.root / "command-center.zip"
        if members is None:
            members = self.members.items()
        with ZipFile(path, "w", compression=ZIP_DEFLATED) as archive:
            for name, contents in members:
                archive.writestr(name, contents)
        return path

    def check_cli(self, archive, *, revision=REVISION, digest=None, require_paint=False, require_system=False):
        args = [sys.executable, str(CLI), "--archive", str(archive), "--revision", revision]
        if digest is not None:
            args += ["--archive-sha256", digest]
        if require_paint:
            args += ["--require-painted-theme"]
        if require_system:
            args += ["--require-system-restart"]
        return subprocess.run(args, capture_output=True, text=True, timeout=10, check=False)

    def assert_rejected(self, result, reason):
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertIn(reason, result.stderr)
        self.assertNotIn(str(self.root), result.stderr)

    def test_accepts_exact_archive_and_marks_manual_checks_unrun(self):
        archive = self.make_zip()
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
        for supplied, status in [(None, "recorded only"), ("sha256:" + digest, "matches the published")]:
            with self.subTest(supplied=supplied):
                result = self.check_cli(archive, digest=supplied)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(self.receipt, result.stdout)
                self.assertIn(digest, result.stdout)
                self.assertIn(status, result.stdout)
                self.assertIn("Manual QA remains NOT RUN", result.stdout)
                self.assertIn("No device, TalkBack, live sign-in, or release signing", result.stdout)

    def test_legacy_reports_are_only_accepted_without_the_new_ci_gate(self):
        archive = self.make_zip()
        current = self.check_cli(archive)
        self.assertEqual(current.returncode, 0, current.stderr)
        self.assertIn("only checked the saved theme selection, not its paint", current.stdout)
        self.assert_rejected(
            self.check_cli(archive, require_paint=True), "must include painted Settings theme"
        )

    def test_requires_well_formed_dark_light_light_samples_for_new_artifact(self):
        dark, light = SCAFFOLD_RGB["Dark"], SCAFFOLD_RGB["Light"]
        correctly_sampled = render_smoke_evidence(self.receipt, (dark, light, light))
        self.members[preflight.SMOKE] = correctly_sampled
        result = self.check_cli(self.make_zip(), require_paint=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("match Dark, Light, and restarted Light", result.stdout)
        self.assertIn("Manual QA remains NOT RUN", result.stdout)

        for modified in (
            render_smoke_evidence(self.receipt, (dark, light, dark)),
            correctly_sampled.replace("#F2F5FA", "#FFFFFA", 1),
            correctly_sampled.replace(REVISION, "b" * 40),
        ):
            with self.subTest(modified=modified):
                self.members[preflight.SMOKE] = modified
                self.assert_rejected(
                    self.check_cli(self.make_zip(), require_paint=True),
                    "Emulator evidence does not match",
                )

    def test_system_restart_is_required_for_new_archives_not_explicit_paint_history(self):
        dark, light = SCAFFOLD_RGB["Dark"], SCAFFOLD_RGB["Light"]
        explicit = (dark, light, light)
        system = (dark, light, dark)
        self.members[preflight.SMOKE] = render_smoke_evidence(self.receipt, explicit)
        before = self.make_zip()
        self.assertEqual(self.check_cli(before, require_paint=True).returncode, 0)
        self.assert_rejected(
            self.check_cli(before, require_system=True), "must include System theme restart evidence"
        )

        self.members[preflight.SMOKE] = render_smoke_evidence(self.receipt, explicit, system)
        result = self.check_cli(self.make_zip(), require_paint=True, require_system=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("System preference persisted through process restart and followed Android.\nNo device", result.stdout)
        self.assertIn("Manual QA remains NOT RUN", result.stdout)

        for modified in (
            render_smoke_evidence(self.receipt, explicit, (dark, light, light)),
            render_smoke_evidence(self.receipt, None, system),
            self.members[preflight.SMOKE].replace(REVISION, "b" * 40),
        ):
            with self.subTest(modified=modified):
                self.members[preflight.SMOKE] = modified
                self.assert_rejected(
                    self.check_cli(self.make_zip(), require_system=True),
                    "Emulator evidence does not match",
                )

    def test_rejects_wrong_zip_digest_or_revision(self):
        archive = self.make_zip()
        self.assert_rejected(self.check_cli(archive, digest="b" * 64), "does not match the published")
        self.assert_rejected(self.check_cli(archive, digest="short"), "published SHA-256 of the ZIP")
        self.assert_rejected(self.check_cli(archive, revision="b" * 40), "different source revision")
        self.assert_rejected(self.check_cli(archive, revision="short"), "full expected Git revision")

    def test_rejects_changed_apk_even_when_source_stamp_is_the_same(self):
        self.members[preflight.APK] = self.make_apk("different").read_bytes()
        self.assert_rejected(self.check_cli(self.make_zip()), "APK SHA-256 does not match")

    def test_rejects_mixed_emulator_receipt_or_missing_smoke_conclusion(self):
        correct = self.members[preflight.SMOKE]
        for modified in [
            correct.replace(REVISION, "b" * 40),
            correct.replace("- Confirmed Light stayed selected after restart without reselecting it.\n", ""),
        ]:
            with self.subTest(modified=modified):
                self.members[preflight.SMOKE] = modified
                self.assert_rejected(self.check_cli(self.make_zip()), "Emulator evidence does not match")

    def test_rejects_a_manual_report_with_status_or_device_state_filled(self):
        correct = self.members[preflight.MANUAL]
        for modified in [
            correct.replace("| NOT RUN |", "| PASS |", 1),
            correct.replace("NOT CHECKED (no device selected)", "matched for the current Android user on the selected device (ADB)"),
            correct.replace(REVISION, "b" * 40),
        ]:
            with self.subTest(modified=modified):
                self.members[preflight.MANUAL] = modified
                self.assert_rejected(self.check_cli(self.make_zip()), "manual checklist is not blank or does not match")

    def test_rejects_missing_duplicate_and_unexpected_members(self):
        original = list(self.members.items())
        for members in [original[:-1], original + [original[-1]], original + [("extra.txt", "not expected")]]:
            with self.subTest(members=len(members)), warnings.catch_warnings():
                warnings.simplefilter("ignore", UserWarning)
                result = self.check_cli(self.make_zip(members))
                self.assert_rejected(result, "exactly the four unmodified")

    def test_rejects_truncated_archive_or_oversized_report(self):
        archive = self.make_zip()
        archive.write_bytes(archive.read_bytes()[:50])
        self.assert_rejected(self.check_cli(archive), "could not be read intact")
        self.members[preflight.SMOKE] = "x" * (preflight.LIMITS[preflight.SMOKE] + 1)
        self.assert_rejected(self.check_cli(self.make_zip()), "allowed size")


if __name__ == "__main__":
    unittest.main()
