"""Install and cold-launch the stamped app only on a fresh CI API 34 emulator."""

import argparse
import re
import subprocess
import sys
import time
from pathlib import Path
from xml.etree import ElementTree

from prepare_android_qa import APP_ID, ReviewError, check_installed, read_verified_receipt

SERIAL = "emulator-5554"
AVD = "oscc-preview"
ACTIVITY = f"{APP_ID}/.MainActivity"
UI_DUMP = "/sdcard/oscc-review-entry.xml"
LOGIN_LABELS = {"Login to Terminal", "Preview app (local demo)"}


def adb(*args: str, allowed: tuple[int, ...] = (0,)) -> tuple[int, str]:
    try:
        result = subprocess.run(
            ["adb", "-s", SERIAL, *args],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=20,
            check=False,
        )
    except (OSError, UnicodeError, subprocess.SubprocessError):
        raise ReviewError(f"ADB {args[0]} could not finish.") from None
    if result.returncode not in allowed:
        raise ReviewError(f"ADB {args[0]} failed (exit {result.returncode}).")
    return result.returncode, result.stdout.strip()


def value(*args: str) -> str:
    return adb(*args)[1]


def require_disposable_android() -> None:
    if (
        value("emu", "avd", "name").splitlines()[:1] != [AVD]
        or value("shell", "getprop", "ro.kernel.qemu") != "1"
        or value("shell", "getprop", "ro.build.version.sdk") != "34"
    ):
        raise ReviewError("The cold-start smoke requires the disposable CI API 34 AVD.")
    _, package = adb("shell", "pm", "path", APP_ID, allowed=(0, 1))
    if package:
        raise ReviewError("Command Center must not already be installed on this emulator.")


def configure_offline() -> None:
    adb("shell", "input", "keyevent", "82")
    # Let the UIAutomator hierarchy stabilize without waiting for Android's
    # defaults. This sets only the disposable emulator, not an app test mode.
    adb("shell", "wm", "size", "1080x1920")
    adb("shell", "wm", "density", "360")
    for name in (
        "window_animation_scale",
        "transition_animation_scale",
        "animator_duration_scale",
    ):
        adb("shell", "settings", "put", "global", name, "0")
    adb("shell", "cmd", "connectivity", "airplane-mode", "enable")
    adb("shell", "svc", "wifi", "disable")
    adb("shell", "settings", "put", "global", "mobile_data", "0")
    adb("shell", "svc", "data", "disable")
    for name, expected in (("airplane_mode_on", "1"), ("wifi_on", "0"), ("mobile_data", "0")):
        if value("shell", "settings", "get", "global", name) != expected:
            raise ReviewError("Android did not enter the expected airplane-mode state.")


def current_pid() -> str | None:
    code, pid = adb("shell", "pidof", APP_ID, allowed=(0, 1))
    if code == 1 and pid == "":
        return None
    if code == 0 and re.fullmatch(r"[1-9][0-9]*", pid):
        return pid
    raise ReviewError("Could not identify exactly one Command Center process.")


def wait_for(check, description: str, seconds: int = 45):
    deadline = time.monotonic() + seconds
    while True:
        if result := check():
            return result
        if time.monotonic() >= deadline:
            raise ReviewError(f"Timed out waiting for {description}.")
        time.sleep(1)


def is_login_tree(xml: str) -> bool:
    try:
        root = ElementTree.fromstring(xml)
    except ElementTree.ParseError:
        return False
    if root.tag != "hierarchy":
        return False
    labels = {
        label.strip()
        for node in root.iter("node")
        if node.get("package") == APP_ID
        for attribute in ("text", "content-desc")
        for label in node.get(attribute, "").splitlines()
    }
    return LOGIN_LABELS <= labels


def login_visible() -> bool:
    adb("shell", "rm", "-f", UI_DUMP)
    adb("shell", "uiautomator", "dump", UI_DUMP, allowed=(0, 1))
    _, xml = adb("exec-out", "cat", UI_DUMP, allowed=(0, 1))
    return is_login_tree(xml)


def launch_and_check(previous: str | None = None) -> str:
    output = value("shell", "am", "start", "-W", "-n", ACTIVITY)
    if "Status: ok" not in output.splitlines():
        raise ReviewError("Android did not start Command Center's launcher activity.")
    pid = wait_for(current_pid, "the Command Center process")
    if pid == previous:
        raise ReviewError("Android returned the previous process instead of a cold restart.")
    wait_for(login_visible, "the offline Login and local preview controls")
    if pid != current_pid():
        raise ReviewError("The Command Center process changed during startup.")
    return pid


def smoke(apk: Path, receipt: Path, revision: str) -> None:
    verified = read_verified_receipt(apk, receipt, revision)
    require_disposable_android()
    configure_offline()
    if "Success" not in value("install", str(apk)).splitlines():
        raise ReviewError("Android did not install the exact review APK.")
    digest = verified.rsplit(" ", 1)[1]
    check_installed(SERIAL, digest)
    print("Review APK bytes matched installed base APK through ADB.", flush=True)
    if current_pid() is not None:
        raise ReviewError("Command Center started before the first launcher check.")
    try:
        first = launch_and_check()
        print("Cold launch reached the offline Login and local preview controls.", flush=True)
        adb("shell", "am", "force-stop", APP_ID)
        wait_for(lambda: current_pid() is None, "the original process to stop")
        launch_and_check(previous=first)
        print("A different process reached the same offline controls after force-stop.", flush=True)
    finally:
        adb("shell", "rm", "-f", UI_DUMP)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apk", type=Path, required=True)
    parser.add_argument("--receipt", type=Path, required=True)
    parser.add_argument("--revision", required=True)
    args = parser.parse_args()
    try:
        smoke(args.apk, args.receipt, args.revision)
    except ReviewError as exc:
        print(f"Exact Android APK smoke stopped: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
