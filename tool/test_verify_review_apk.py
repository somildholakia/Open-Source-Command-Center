"""Receipt checks that do not require an Android toolchain."""

import hashlib
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from verify_review_apk import verify


class ReviewApkVerifierTest(unittest.TestCase):
    revision = "f" * 40
    version = "1.0.0-rc.2+804"

    def test_receipt_hashes_the_whole_archive(self):
        with TemporaryDirectory() as scratch:
            apk = Path(scratch) / "app-debug.apk"
            with ZipFile(apk, "w") as archive:
                archive.writestr(
                    "assets/flutter_assets/kernel_blob.bin",
                    f"OSCC_REVIEW_V1|{self.revision}|{self.version}|END",
                )
                archive.writestr("other-entry", "also included in the receipt hash")
            self.assertEqual(
                verify(apk, self.revision, self.version),
                f"Source revision: {self.revision}\n"
                f"App version: {self.version}\n"
                f"APK SHA-256: {hashlib.sha256(apk.read_bytes()).hexdigest()}",
            )
            for mismatched in ["e" * 40, self.revision[:8]]:
                with self.subTest(mismatched=mismatched), self.assertRaises(ValueError):
                    verify(apk, mismatched, self.version)
            with self.assertRaises(ValueError):
                verify(apk, self.revision, "1.0.0-rc.2+805")
            with self.assertRaises(ValueError):
                verify(apk, self.revision, "1.0.0-rc.2+80")

    def test_missing_debug_kernel_is_not_reported_as_verified(self):
        with TemporaryDirectory() as scratch:
            apk = Path(scratch) / "resigned.apk"
            with ZipFile(apk, "w") as archive:
                archive.writestr("untrusted-metadata.txt", f"{self.revision} {self.version}")
            with self.assertRaises(KeyError):
                verify(apk, self.revision, self.version)
