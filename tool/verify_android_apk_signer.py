"""Verify an APK signer, package ID and debugging policy before distribution."""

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
PACKAGE_ID = re.compile(r"[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z][A-Za-z0-9_]*)+")
BADGING_PACKAGE = re.compile(r"package: name='([^']+)'(?: .*|$)")
BADGING_VERSION_CODE = re.compile(r"(?:^| )versionCode='([^']*)'(?= |$)")
VERSION_CODE = re.compile(r"[1-9][0-9]{0,9}")
MAX_VERSION_CODE = 2_147_483_647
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


def valid_version_code(value: str) -> bool:
    return VERSION_CODE.fullmatch(value) is not None and int(value) <= MAX_VERSION_CODE


def verified_manifest(aapt2: str, read_only_copy: Path) -> tuple[str, bool, str | None]:
    try:
        result = subprocess.run(
            [aapt2, "dump", "badging", str(read_only_copy)],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            check=False,
            timeout=120,
        )
    except (OSError, subprocess.SubprocessError):
        raise SignerCheckError("Android SDK aapt2 could not inspect the APK manifest.") from None
    if result.returncode != 0:
        raise SignerCheckError("Android SDK aapt2 rejected the APK manifest.")

    lines = [line.strip() for line in result.stdout.splitlines()]
    package = [line for line in lines if line.startswith("package:")]
    match = BADGING_PACKAGE.fullmatch(package[0]) if len(package) == 1 else None
    if match is None or not PACKAGE_ID.fullmatch(match[1]):
        raise SignerCheckError("Expected one valid package ID in the signed APK manifest.")
    version = BADGING_VERSION_CODE.findall(package[0])
    first_field = re.match(r"package: name='[^']+' versionCode='([^']*)'(?: |$)", package[0])
    version_code = None
    if first_field is not None and len(version) == 1 and valid_version_code(first_field[1]):
        version_code = first_field[1]
    return match[1], any(line.startswith("application-debuggable") for line in lines), version_code


def verify(
    apk: Path,
    expected_fingerprint: str,
    apksigner: str,
    *,
    expected_package: str,
    aapt2: str,
    allow_debuggable: bool = False,
    expected_apk_sha256: str | None = None,
    expected_version_code: str | None = None,
) -> str:
    if not PACKAGE_ID.fullmatch(expected_package):
        raise SignerCheckError("Supply the expected Android package ID.")
    expected = normalize_expected(expected_fingerprint)
    if expected_apk_sha256 is not None and not SHA256.fullmatch(expected_apk_sha256):
        raise SignerCheckError("Supply the full SHA-256 digest of the expected APK.")
    if expected_version_code is not None and not valid_version_code(expected_version_code):
        raise SignerCheckError("Supply a positive Android versionCode within the supported range.")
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
            actual_digest = digest.hexdigest()
            if expected_apk_sha256 is not None and not hmac.compare_digest(
                    actual_digest, expected_apk_sha256.lower()):
                raise SignerCheckError("The APK SHA-256 differs from the trusted artifact digest.")
            actual = verified_signer(apksigner, staged)
            if not hmac.compare_digest(actual, expected):
                raise SignerCheckError("The verified signer differs from the trusted certificate.")
            package, debuggable, version_code = verified_manifest(aapt2, staged)
            if package != expected_package:
                raise SignerCheckError("The signed APK package ID differs from the expected ID.")
            if expected_version_code is not None and version_code is None:
                raise SignerCheckError("Expected one valid versionCode in the signed APK manifest.")
            if expected_version_code is not None and version_code != expected_version_code:
                raise SignerCheckError("The signed APK versionCode differs from the expected versionCode.")
            if debuggable and not allow_debuggable:
                raise SignerCheckError("The signed APK is debuggable and cannot pass a release check.")
            if (file_identity(before) != file_identity(os.fstat(source.fileno()))
                    or file_identity(before) != file_identity(apk.stat())):
                raise SignerCheckError("The selected APK changed during verification.")
    except OSError:
        raise SignerCheckError("The APK could not be read or staged intact.") from None

    disposition = "debuggable (explicit review allowance)" if debuggable else "not debuggable"
    return (
        "APK signature and expected package ID verified.\n"
        f"Package ID: {package}\n"
        f"Manifest versionCode: {version_code if version_code is not None else 'not available'}\n"
        f"Expected versionCode: {'matched' if expected_version_code is not None else 'not supplied'}\n"
        f"Debug policy: {disposition}\n"
        f"Signer certificate SHA-256: {actual}\n"
        f"APK SHA-256: {actual_digest}\n"
        f"Trusted artifact digest: {'matched' if expected_apk_sha256 is not None else 'not supplied'}\n"
        "Configured-device testing and distribution were not verified."
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apk", type=Path, required=True)
    parser.add_argument("--expected-cert-sha256", required=True)
    parser.add_argument("--expected-package", required=True)
    parser.add_argument("--expected-version-code", help="expected Android manifest versionCode")
    parser.add_argument("--expected-apk-sha256", help="trusted SHA-256 of the exact expected APK bytes")
    parser.add_argument("--apksigner", default="apksigner", help="trusted Android SDK executable")
    parser.add_argument("--aapt2", default="aapt2", help="trusted Android SDK executable")
    parser.add_argument("--allow-debuggable", action="store_true", help="debug review only; not for release")
    args = parser.parse_args()
    try:
        print(verify(
            args.apk, args.expected_cert_sha256, args.apksigner,
            expected_package=args.expected_package, aapt2=args.aapt2,
            allow_debuggable=args.allow_debuggable,
            expected_apk_sha256=args.expected_apk_sha256,
            expected_version_code=args.expected_version_code,
        ))
    except SignerCheckError as exc:
        print(f"Android APK signer check stopped: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
