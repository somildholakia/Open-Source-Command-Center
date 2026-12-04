"""Generate blank manual QA evidence for one exact Command Center debug APK."""

import argparse
import re
import subprocess
import sys
from pathlib import Path
from zipfile import BadZipFile

from verify_review_apk import verify

APP_ID = "com.example.opensource_command_center"
REVISION = re.compile(r"[0-9a-f]{40}")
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
    except (OSError, ValueError, KeyError, BadZipFile, RuntimeError):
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


def check_installed(serial: str, apk_digest: str) -> None:
    if not SERIAL.fullmatch(serial) or serial.startswith("-"):
        raise ReviewError("Provide one explicit, valid ADB device serial.")
    output = adb_read(serial, "pm", "path", APP_ID)
    lines = output.splitlines()
    if len(lines) != 1 or not lines[0].startswith("package:"):
        raise ReviewError("Expected one installed base APK for Command Center (no splits).")
    path = lines[0][len("package:"):]
    if not INSTALLED_PATH.fullmatch(path):
        raise ReviewError("The installed package path was not a Command Center base APK.")
    output = adb_read(serial, "/system/bin/toybox", "sha256sum", path)
    matched = re.fullmatch(r"([0-9a-f]{64})[ \t]+" + re.escape(path), output)
    if matched is None or matched[1] != apk_digest:
        raise ReviewError("The installed APK does not match the selected review file.")


def prepare(apk: Path, receipt: Path, revision: str, serial: str | None) -> str:
    verified = read_verified_receipt(apk, receipt, revision)
    if serial is not None:
        check_installed(serial, verified.rsplit(" ", 1)[1])
    return render_manual_report(verified, installed_checked=serial is not None)


def render_manual_report(verified: str, installed_checked: bool = False) -> str:
    device_state = (
        "matched on selected device (ADB)"
        if installed_checked else "NOT CHECKED (no device selected)"
    )
    return f"""# Command Center: manual Android QA

## Artifact preflight

{verified}

- Selected APK digest and source stamp: verified.
- Installed APK digest: {device_state}.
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
    args = parser.parse_args()
    try:
        report = prepare(args.apk, args.receipt, args.revision, args.serial)
    except ReviewError as exc:
        print(f"Android QA preflight stopped: {exc}", file=sys.stderr)
        return 1
    print(report, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
