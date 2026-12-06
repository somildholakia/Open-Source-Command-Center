"""Generate blank manual QA evidence for one exact Command Center debug APK."""

import argparse
import hmac
import re
import subprocess
import sys
from pathlib import Path
from zipfile import BadZipFile
from zlib import error as ZipPayloadError

from verify_review_apk import verify

APP_ID = "com.example.opensource_command_center"
REVISION = re.compile(r"[0-9a-f]{40}")
EXPECTED_APK_DIGEST = re.compile(r"[0-9a-fA-F]{64}")
RECEIPT = re.compile(
    r"Source revision: ([0-9a-f]{40})\n"
    r"App version: ([!-~]{1,64})\n"
    r"APK SHA-256: ([0-9a-f]{64})\n?"
)
# Accept only this app's ordinary single debug APK, never arbitrary shell paths
# or a split installation whose other parts could not be covered by this hash.
INSTALLED_PATH = re.compile(
    rf"/data/app/(?:~~[A-Za-z0-9_+=-]+/)?{re.escape(APP_ID)}"
    r"-[A-Za-z0-9_.~+=-]+/base\.apk"
)
SERIAL = re.compile(r"[A-Za-z0-9_.:-]{1,128}")
ANDROID_USER = re.compile(r"0|[1-9][0-9]{0,8}")


class ReviewError(Exception):
    """Short operator guidance safe to print without local paths or identifiers."""


def read_verified_receipt(apk: Path, receipt: Path, revision: str) -> str:
    if not REVISION.fullmatch(revision):
        raise ReviewError("Use the full expected Git revision from the review.")
    try:
        with receipt.open("rb") as file:
            contents = file.read(2049).decode("ascii").replace("\r\n", "\n")
    except (OSError, UnicodeError):
        raise ReviewError("The build receipt could not be read.") from None
    matched = RECEIPT.fullmatch(contents) if len(contents) <= 2048 else None
    if matched is None:
        raise ReviewError("Use the three-line build-evidence receipt for the APK.")
    if matched[1] != revision:
        raise ReviewError("The receipt describes a different source revision.")
    try:
        actual = verify(apk, revision, matched[2])
    except (OSError, ValueError, KeyError, BadZipFile, RuntimeError, ZipPayloadError):
        raise ReviewError("The APK could not be verified as the stamped debug build.") from None
    if actual.splitlines() != contents.splitlines():
        raise ReviewError("The APK SHA-256 does not match the build receipt.")
    return actual


def adb_read(serial: str, *args: str) -> str:
    try:
        result = subprocess.run(
            ["adb", "-s", serial, "shell", *args],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            check=True,
            timeout=20,
        )
    except (OSError, UnicodeError, subprocess.SubprocessError):
        raise ReviewError(
            "ADB could not read this app. Check device authorization and installation."
        ) from None
    return result.stdout.strip()


def foreground_user(serial: str) -> str:
    user = adb_read(serial, "am", "get-current-user")
    if not ANDROID_USER.fullmatch(user):
        raise ReviewError("ADB could not identify the current Android user.")
    return user


def installed_base(serial: str, user: str) -> str:
    output = adb_read(serial, "pm", "path", "--user", user, APP_ID)
    lines = output.splitlines()
    if len(lines) != 1 or not lines[0].startswith("package:"):
        raise ReviewError(
            "Expected one installed Command Center base APK for the current Android user (no splits)."
        )
    path = lines[0][len("package:"):]
    if not INSTALLED_PATH.fullmatch(path):
        raise ReviewError("The installed package path was not a Command Center base APK.")
    return path


def check_installed(serial: str, apk_digest: str) -> None:
    if not SERIAL.fullmatch(serial) or serial.startswith("-"):
        raise ReviewError("Provide one explicit, valid ADB device serial.")
    user = foreground_user(serial)
    path = installed_base(serial, user)
    output = adb_read(serial, "/system/bin/toybox", "sha256sum", path)
    matched = re.fullmatch(r"([0-9a-f]{64})[ \t]+" + re.escape(path), output)
    if matched is None or matched[1] != apk_digest:
        raise ReviewError("The installed APK does not match the selected review file.")
    if installed_base(serial, user) != path or foreground_user(serial) != user:
        raise ReviewError("The Android user or installed app changed during preflight. Run it again.")


def prepare(
    apk: Path, receipt: Path, revision: str, serial: str | None,
    *, expected_apk_sha256: str | None = None,
) -> str:
    if expected_apk_sha256 is not None and not EXPECTED_APK_DIGEST.fullmatch(expected_apk_sha256):
        raise ReviewError("Use the full SHA-256 digest of the expected APK.")
    verified = read_verified_receipt(apk, receipt, revision)
    actual_digest = verified.rsplit(" ", 1)[1]
    if expected_apk_sha256 is not None and not hmac.compare_digest(
            actual_digest, expected_apk_sha256.lower()):
        raise ReviewError("The APK SHA-256 does not match the independently expected digest.")
    if serial is not None:
        check_installed(serial, actual_digest)
    return render_manual_report(
        verified, installed_checked=serial is not None,
        trusted_digest_checked=expected_apk_sha256 is not None,
    )


def render_manual_report(
    verified: str, installed_checked: bool = False,
    *, trusted_digest_checked: bool = False,
) -> str:
    device_state = (
        "matched for the current Android user on the selected device (ADB)"
        if installed_checked else "NOT CHECKED (no device selected)"
    )
    # Keep the archived blank template compatible with previously issued ZIPs.
    digest_line = (
        "- Independently expected APK digest: matched.\n" if trusted_digest_checked else ""
    )
    return f"""# Command Center: manual Android QA

## Artifact preflight

{verified}

- Selected APK digest and source stamp: verified.
{digest_line}- Installed APK digest: {device_state}.
- Device class (physical / emulator), Android version and display size: **NOT RECORDED**
- Font scaling, orientation and theme: **NOT RECORDED**
- Fingerprint shown in Profile → Settings → About: **NOT RECORDED**

## Manual gates

These are not run by this helper. Mark each PASS, FAIL or BLOCKED only after
performing the corresponding step in docs/MANUAL_TEST_CHECKLIST.md.

| Check | Result | Note or redacted evidence |
| --- | --- | --- |
| Startup, theme changes and sign-out on physical Android | NOT RUN | |
| TalkBack focus, actions and announcements in light/dark and landscape | NOT RUN | |
| Large text and compact layout on physical Android | NOT RUN | |
| Wi-Fi loss, saved data restart and reconnect with real network | NOT RUN | |
| Live Firebase email/password and GitHub Device Flow on configured build | NOT RUN | |
| Live disconnect and second-account isolation | NOT RUN | |
| Release signing and distribution verification | NOT RUN | |

Repeat preflight if you reinstall or switch builds. Use a separate report for
a differently configured APK even at the same Git revision. Omit device serials,
account identifiers, credentials, authorization codes and unredacted screenshots.
"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apk", type=Path, required=True)
    parser.add_argument("--receipt", type=Path, required=True)
    parser.add_argument("--revision", required=True, help="expected full review commit")
    parser.add_argument("--serial", help="optional explicitly selected local ADB device")
    parser.add_argument("--expected-apk-sha256", help="independently trusted raw APK SHA-256")
    args = parser.parse_args()
    try:
        report = prepare(
            args.apk, args.receipt, args.revision, args.serial,
            expected_apk_sha256=args.expected_apk_sha256,
        )
    except ReviewError as exc:
        print(f"Android QA preflight stopped: {exc}", file=sys.stderr)
        return 1
    print(report, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
