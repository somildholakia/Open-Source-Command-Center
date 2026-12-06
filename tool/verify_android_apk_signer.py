"""Verify a single APK signature against an independently trusted certificate."""

import argparse
import hashlib
import hmac
import os
import re
import stat
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

from verify_review_apk import CHUNK_BYTES, MIB, file_identity

MAX_SIGNED_APK = 512 * MIB
SHA256 = re.compile(r"[0-9a-fA-F]{64}")
COLON_SHA256 = re.compile(r"(?:[0-9a-fA-F]{2}:){31}[0-9a-fA-F]{2}")
SIGNER = re.compile(r"Signer #([1-9][0-9]*) certificate SHA-256 digest: ([0-9a-fA-F]{64})")


class SignerCheckError(Exception):
    """Operator-safe errors without tool output, certificates' subjects or paths."""


def normalize_expected(value: str) -> str:
    value = value.strip()
    if not (SHA256.fullmatch(value) or COLON_SHA256.fullmatch(value)):
        raise SignerCheckError("Supply a trusted SHA-256 signing certificate fingerprint.")
    return value.replace(":", "").lower()


def verified_signer(apksigner: str, read_only_copy: Path) -> str:
    try:
        result = subprocess.run(
            [apksigner, "verify", "--print-certs", str(read_only_copy)],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            check=False,
            timeout=120,
        )
    except (OSError, subprocess.SubprocessError):
        raise SignerCheckError("Android SDK apksigner could not complete verification.") from None
    if result.returncode != 0:
        raise SignerCheckError("Android SDK apksigner rejected the APK signature.")

    fingerprints = []
    for line in result.stdout.splitlines():
        matched = SIGNER.fullmatch(line.strip())
        if matched is not None:
            fingerprints.append((matched[1], matched[2].lower()))
    if len(fingerprints) != 1 or fingerprints[0][0] != "1":
        raise SignerCheckError("Expected exactly one verified APK signer.")
    return fingerprints[0][1]


def verify(apk: Path, expected_fingerprint: str, apksigner: str) -> str:
    expected = normalize_expected(expected_fingerprint)
    digest = hashlib.sha256()
    try:
        with apk.open("rb") as source, TemporaryDirectory(prefix="oscc-apk-signer-") as tmp:
            before = os.fstat(source.fileno())
            if not stat.S_ISREG(before.st_mode) or not 0 < before.st_size <= MAX_SIGNED_APK:
                raise SignerCheckError("Select one regular APK within the supported size limit.")
            # Check/record one private copy. The external verifier cannot
            # accidentally open a different file at the original pathname.
            staged = Path(tmp) / "artifact.apk"
            copied = 0
            with staged.open("xb") as output:
                for chunk in iter(lambda: source.read(CHUNK_BYTES), b""):
                    copied += len(chunk)
                    if copied > before.st_size:
                        raise SignerCheckError("The selected APK changed during verification.")
                    output.write(chunk)
                    digest.update(chunk)
            if copied != before.st_size:
                raise SignerCheckError("The selected APK changed during verification.")
            actual = verified_signer(apksigner, staged)
            if (file_identity(before) != file_identity(os.fstat(source.fileno()))
                    or file_identity(before) != file_identity(apk.stat())):
                raise SignerCheckError("The selected APK changed during verification.")
    except OSError:
        raise SignerCheckError("The APK could not be read or staged intact.") from None

    if not hmac.compare_digest(actual, expected):
        raise SignerCheckError("The verified signer differs from the trusted certificate.")
    return (
        "APK signature verified and signer matches the supplied trusted fingerprint.\n"
        f"Signer certificate SHA-256: {actual}\n"
        f"APK SHA-256: {digest.hexdigest()}\n"
        "Package identity, configured-device testing and distribution were not verified."
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apk", type=Path, required=True)
    parser.add_argument("--expected-cert-sha256", required=True)
    parser.add_argument("--apksigner", default="apksigner", help="trusted Android SDK executable")
    args = parser.parse_args()
    try:
        print(verify(args.apk, args.expected_cert_sha256, args.apksigner))
    except SignerCheckError as exc:
        print(f"Android APK signer check stopped: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
