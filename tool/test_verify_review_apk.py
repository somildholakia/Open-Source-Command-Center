"""Receipt checks that do not require an Android toolchain."""

import hashlib
import os
import stat
import warnings
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from zipfile import ZipFile, ZipInfo

from verify_review_apk import KERNEL, verify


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
            with self.assertRaisesRegex(ValueError, "one bounded Flutter debug kernel"):
                verify(apk, self.revision, self.version)

    def test_stamp_crosses_chunk_boundaries_and_the_full_apk_is_hashed(self):
        with TemporaryDirectory() as scratch:
            apk = Path(scratch) / "app-debug.apk"
            stamp = f"OSCC_REVIEW_V1|{self.revision}|{self.version}|END"
            with ZipFile(apk, "w") as archive:
                archive.writestr(KERNEL, "prefix" + stamp + "suffix")
            with patch("verify_review_apk.CHUNK_BYTES", 7):
                receipt = verify(apk, self.revision, self.version)
            self.assertIn(hashlib.sha256(apk.read_bytes()).hexdigest(), receipt)

    def test_duplicate_oversized_or_symlink_kernel_is_not_verified(self):
        with TemporaryDirectory() as scratch:
            apk = Path(scratch) / "app-debug.apk"
            stamp = f"OSCC_REVIEW_V1|{self.revision}|{self.version}|END"
            with ZipFile(apk, "w") as archive, warnings.catch_warnings():
                warnings.simplefilter("ignore", UserWarning)
                archive.writestr(KERNEL, stamp)
                archive.writestr(KERNEL, stamp)
            with self.assertRaisesRegex(ValueError, "bounded Flutter debug kernel"):
                verify(apk, self.revision, self.version)
            with ZipFile(apk, "w") as archive:
                archive.writestr(KERNEL, stamp)
            with patch("verify_review_apk.MAX_KERNEL", 10):
                with self.assertRaisesRegex(ValueError, "bounded Flutter debug kernel"):
                    verify(apk, self.revision, self.version)
            with patch("verify_review_apk.MAX_APK", 10):
                with self.assertRaisesRegex(ValueError, "APK within the size limit"):
                    verify(apk, self.revision, self.version)
            with ZipFile(apk, "w") as archive:
                member = ZipInfo(KERNEL)
                member.create_system = 3
                member.external_attr = (stat.S_IFLNK | 0o777) << 16
                archive.writestr(member, stamp)
            with self.assertRaisesRegex(ValueError, "bounded Flutter debug kernel"):
                verify(apk, self.revision, self.version)

    def test_replacement_after_stamp_read_refuses_to_issue_a_receipt(self):
        with TemporaryDirectory() as scratch:
            apk = Path(scratch) / "app-debug.apk"
            replacement = Path(scratch) / "replacement.apk"
            with ZipFile(apk, "w") as archive:
                archive.writestr(KERNEL, f"OSCC_REVIEW_V1|{self.revision}|{self.version}|END")
            with ZipFile(replacement, "w") as archive:
                archive.writestr(KERNEL, "a different artifact with no valid stamp")

            class ReplacedAfterStampRead(ZipFile):
                def __exit__(self, *args):
                    super().__exit__(*args)
                    os.replace(replacement, apk)

            with patch("verify_review_apk.ZipFile", ReplacedAfterStampRead):
                with self.assertRaisesRegex(ValueError, "changed during verification"):
                    verify(apk, self.revision, self.version)
