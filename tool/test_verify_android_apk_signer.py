"""Run the public CLI against isolated apksigner output and exit fixtures."""

import hashlib
import os
import subprocess
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from verify_android_apk_signer import normalize_expected, SignerCheckError


class AndroidSignerVerifierTest(unittest.TestCase):
    trusted = "ab" * 32
    different = "cd" * 32
    package = "com.example.review_fixture"
    badging = f"package: name='{package}' versionCode='1'"

    def setUp(self):
        scratch = TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.apk = self.root / "private-operator-artifact.apk"
        self.apk.write_bytes(b"artifact bytes for a synthetic signer tool")
        self.tool = self.root / "apksigner-fixture"
        self.tool.write_text(
            f"#!{sys.executable}\n"
            "import os, sys\n"
            "from pathlib import Path\n"
            "assert sys.argv[1:3] == ['verify', '--print-certs']\n"
            "staged = Path(sys.argv[3])\n"
            "original = Path(os.environ['TEST_ORIGINAL'])\n"
            "assert staged.name == 'artifact.apk' and staged != original\n"
            "assert staged.read_bytes() == original.read_bytes()\n"
            "if os.environ['TEST_SWAP'] == '1':\n"
            "    replaced = original.with_suffix('.replacement')\n"
            "    replaced.write_bytes(b'different bytes')\n"
            "    replaced.replace(original)\n"
            "print(os.environ['TEST_TOOL_STDOUT'])\n"
            "sys.exit(int(os.environ['TEST_TOOL_EXIT']))\n"
        )
        self.tool.chmod(0o700)
        self.aapt2 = self.root / "aapt2-fixture"
        self.aapt2.write_text(
            f"#!{sys.executable}\n"
            "import os, sys\n"
            "from pathlib import Path\n"
            "assert sys.argv[1:3] == ['dump', 'badging']\n"
            "staged = Path(sys.argv[3])\n"
            "assert staged.name == 'artifact.apk'\n"
            "print(os.environ['TEST_BADGING'])\n"
        )
        self.aapt2.chmod(0o700)
        self.cli = Path(__file__).with_name("verify_android_apk_signer.py")

    def run_cli(self, signer_output, *, expected=None, exit_code=0,
                swap=False, manifest=None, allow_debuggable=False, apk_digest=None,
                version_code=None):
        return subprocess.run(
            [sys.executable, str(self.cli), "--apk", str(self.apk),
             "--apksigner", str(self.tool), "--expected-cert-sha256",
             self.trusted if expected is None else expected,
             "--expected-package", self.package, "--aapt2", str(self.aapt2),
             *(["--allow-debuggable"] if allow_debuggable else []),
             *(["--expected-apk-sha256", apk_digest] if apk_digest is not None else []),
             *(["--expected-version-code", version_code] if version_code is not None else [])],
            env=dict(os.environ, TEST_ORIGINAL=str(self.apk),
                     TEST_TOOL_STDOUT=signer_output, TEST_TOOL_EXIT=str(exit_code),
                     TEST_SWAP="1" if swap else "0",
                     TEST_BADGING=self.badging if manifest is None else manifest),
            text=True, capture_output=True,
        )

    def signer(self, value, index=1):
        return f"Signer #{index} certificate SHA-256 digest: {value}"

    def test_cli_accepts_trusted_match_and_prints_exact_artifact_digest(self):
        output = self.signer(self.trusted)
        result = self.run_cli(
            output, expected=":".join(["AB"] * 32),
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(hashlib.sha256(self.apk.read_bytes()).hexdigest(), result.stdout)
        self.assertIn(self.trusted, result.stdout)
        self.assertNotIn(str(self.apk), result.stdout)
        self.assertIn("Package ID: " + self.package, result.stdout)
        self.assertIn("Debug policy: not debuggable", result.stdout)
        self.assertIn("distribution were not verified", result.stdout)

    def test_cli_refuses_wrong_certificate_tool_failure_and_multiple_signers(self):
        for output, status, reason in [
            (self.signer(self.different), 0, "differs from the trusted"),
            (self.signer(self.trusted) + "\n" + self.signer(self.different, 2), 0, "exactly one"),
            ("Signer #1 certificate DN: private subject", 0, "exactly one"),
            (self.signer(self.trusted) + "\nprivate diagnostic", 1, "rejected"),
        ]:
            with self.subTest(output=output, status=status):
                result = self.run_cli(output, exit_code=status)
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stdout, "")
                self.assertIn(reason, result.stderr)
                self.assertNotIn(str(self.apk), result.stderr)
                self.assertNotIn("private", result.stderr)

    def test_cli_refuses_changed_original_after_verifying_its_snapshot(self):
        result = self.run_cli(self.signer(self.trusted), swap=True)
        self.assertIn("changed during verification", result.stderr)
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout, "")

    def test_fingerprint_normalization_rejects_partial_or_ambiguous_values(self):
        for value in ["ab", "aa:bb", "f" * 65, "not a fingerprint", "FULL " + self.trusted]:
            with self.subTest(value=value), self.assertRaises(SignerCheckError):
                normalize_expected(value)


    def test_signed_foreign_or_ambiguous_package_is_rejected(self):
        for manifest, reason in [
            ("package: name='com.example.different' versionCode='1'", "differs"),
            (self.badging + "\n" + self.badging, "one valid package ID"),
            ("package: name='single' versionCode='1'", "one valid package ID"),
        ]:
            with self.subTest(manifest=manifest):
                result = self.run_cli(self.signer(self.trusted), manifest=manifest)
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stdout, "")
                self.assertIn(reason, result.stderr)

    def test_debuggable_review_must_be_explicit_and_clearly_labeled(self):
        manifest = self.badging + "\napplication-debuggable"
        denied = self.run_cli(self.signer(self.trusted), manifest=manifest)
        self.assertEqual(denied.returncode, 1)
        self.assertIn("debuggable and cannot pass a release check", denied.stderr)
        allowed = self.run_cli(
            self.signer(self.trusted), manifest=manifest, allow_debuggable=True,
        )
        self.assertEqual(allowed.returncode, 0, allowed.stderr)
        self.assertIn("Debug policy: debuggable (explicit review allowance)", allowed.stdout)

    def test_expected_exact_apk_digest_is_optional_and_checks_the_same_copy(self):
        output = self.signer(self.trusted)
        expected = hashlib.sha256(self.apk.read_bytes()).hexdigest()
        omitted = self.run_cli(output)
        self.assertEqual(omitted.returncode, 0, omitted.stderr)
        self.assertIn("Trusted artifact digest: not supplied", omitted.stdout)
        exact = self.run_cli(output, apk_digest=expected.upper())
        self.assertEqual(exact.returncode, 0, exact.stderr)
        self.assertIn("Trusted artifact digest: matched", exact.stdout)
        # Simulate a second artifact with the same valid signing/manifest results.
        self.apk.write_bytes(b"second build signed by the same trusted certificate")
        wrong = self.run_cli(output, apk_digest=expected)
        self.assertEqual(wrong.returncode, 1)
        self.assertEqual(wrong.stdout, "")
        self.assertIn("differs from the trusted artifact digest", wrong.stderr)
        self.assertNotIn(expected, wrong.stderr)

    def test_malformed_digest_cannot_be_treated_as_unspecified(self):
        for value in ["", "abc", "f" * 63, "g" * 64, " " + "f" * 64]:
            with self.subTest(value=value):
                result = self.run_cli(self.signer(self.trusted), apk_digest=value)
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stdout, "")
                self.assertIn("full SHA-256 digest", result.stderr)

    def test_version_code_must_match_when_provided(self):
        output = self.signer(self.trusted)
        omitted = self.run_cli(output)
        self.assertIn("Expected versionCode: not supplied", omitted.stdout)
        exact = self.run_cli(output, version_code="1")
        self.assertEqual(exact.returncode, 0, exact.stderr)
        self.assertIn("Manifest versionCode: 1", exact.stdout)
        self.assertIn("Expected versionCode: matched", exact.stdout)
        wrong = self.run_cli(output, version_code="2")
        self.assertEqual(wrong.returncode, 1)
        self.assertEqual(wrong.stdout, "")
        self.assertIn("versionCode differs from the expected versionCode", wrong.stderr)

    def test_version_code_rejects_malformed_expected_or_signed_value(self):
        output = self.signer(self.trusted)
        for value in ("", "0", "-1", "01", "2147483648", " 1"):
            with self.subTest(expected=value):
                result = self.run_cli(output, version_code=value)
                self.assertEqual(result.returncode, 1)
                self.assertIn("positive Android versionCode", result.stderr)
        for manifest in (self.badging.split(" versionCode=")[0],
                         self.badging + " versionCode='1'",
                         self.badging.replace("'1'", "'01'")):
            with self.subTest(manifest=manifest):
                result = self.run_cli(output, manifest=manifest, version_code="1")
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stdout, "")
                self.assertIn("one valid versionCode", result.stderr)
