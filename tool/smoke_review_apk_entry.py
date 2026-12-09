"""Cold-launch the stamped app and verify its saved theme on a fresh CI emulator."""

import argparse
import re
import struct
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
PREVIEW_LABEL = "Preview app (local demo)"
LOGIN_LABELS = {"Login to Terminal", PREVIEW_LABEL}
DISPLAY_WIDTH, DISPLAY_HEIGHT = 1080, 1920
BOUNDS = re.compile(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]")
# Keep this in sync with AppColors.backgroundDark / backgroundLight.
SCAFFOLD_RGB = {"Dark": bytes.fromhex("0A0E27"), "Light": bytes.fromhex("F2F5FA")}
CHANNEL_TOLERANCE = 4
PALETTE_LABEL = "Settings scaffold RGB (Dark / Light / restarted Light)"
SYSTEM_PALETTE_LABEL = "Settings scaffold RGB (System before restart / restarted System / System toggled live)"
Palette = tuple[bytes, bytes, bytes]
THEME_LABELS = {"Dark", "Light", "System"}


def palette_pattern(label: str) -> re.Pattern[str]:
    return re.compile(
        rf"^- {re.escape(label)}: #([0-9A-F]{{6}}) / #([0-9A-F]{{6}}) / #([0-9A-F]{{6}})\.$",
        re.MULTILINE,
    )


PALETTE_LINE = palette_pattern(PALETTE_LABEL)
SYSTEM_PALETTE_LINE = palette_pattern(SYSTEM_PALETTE_LABEL)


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
    adb("shell", "wm", "size", f"{DISPLAY_WIDTH}x{DISPLAY_HEIGHT}")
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


def app_nodes(xml: str) -> list[ElementTree.Element]:
    try:
        root = ElementTree.fromstring(xml)
    except ElementTree.ParseError:
        return []
    if root.tag != "hierarchy":
        return []
    return [node for node in root.iter("node") if node.get("package") == APP_ID]


def node_labels(node: ElementTree.Element) -> set[str]:
    return {
        label.strip()
        for attribute in ("text", "content-desc")
        for label in node.get(attribute, "").splitlines()
        if label.strip()
    }


def app_labels(xml: str) -> set[str]:
    return {label for node in app_nodes(xml) for label in node_labels(node)}


def is_login_tree(xml: str) -> bool:
    return LOGIN_LABELS <= app_labels(xml)


def ui_tree() -> str:
    adb("shell", "rm", "-f", UI_DUMP)
    adb("shell", "uiautomator", "dump", UI_DUMP, allowed=(0, 1))
    _, xml = adb("exec-out", "cat", UI_DUMP, allowed=(0, 1))
    return xml


def login_visible() -> bool:
    return is_login_tree(ui_tree())


def control_point(
    xml: str, label: str, *, right_half: bool = False
) -> tuple[int, int] | None:
    rectangles = set()
    for node in app_nodes(xml):
        if node.get("clickable") != "true" or node.get("enabled") != "true":
            continue
        if label not in node_labels(node):
            continue
        match = BOUNDS.fullmatch(node.get("bounds", ""))
        if not match:
            continue
        left, top, right, bottom = map(int, match.groups())
        if not (0 <= left < right <= DISPLAY_WIDTH and 0 <= top < bottom <= DISPLAY_HEIGHT):
            continue
        if right_half and left + right < DISPLAY_WIDTH:
            continue
        rectangles.add((left, top, right, bottom))
    if not rectangles:
        return None
    # Flutter and Android may expose nested nodes for a single control, with
    # different bounds. Tap their common area; disjoint targets stay unsafe.
    left = max(rect[0] for rect in rectangles)
    top = max(rect[1] for rect in rectangles)
    right = min(rect[2] for rect in rectangles)
    bottom = min(rect[3] for rect in rectangles)
    if left >= right or top >= bottom:
        raise ReviewError(f"Android reported more than one distinct {label} control.")
    return (left + right) // 2, (top + bottom) // 2


def tap_point(point: tuple[int, int]) -> None:
    adb("shell", "input", "tap", str(point[0]), str(point[1]))


def tap_control(label: str) -> None:
    tap_point(wait_for(lambda: control_point(ui_tree(), label), f"the {label} control"))


def open_theme_settings() -> None:
    tap_control(PREVIEW_LABEL)
    tap_control("Profile")
    wait_for(lambda: "This is your space" in app_labels(ui_tree()), "the Profile page")
    # The real Profile card can be below the fold. Search by label after each
    # swipe; the swipe origin is inside the fixed emulator content viewport.
    for attempt in range(4):
        point = control_point(ui_tree(), "Settings")
        if point is not None:
            tap_point(point)
            break
        if attempt < 3:
            adb("shell", "input", "swipe", "540", "1510", "540", "730", "320")
    else:
        raise ReviewError("The Profile Settings card was not visible after scrolling.")
    wait_for(lambda: "Theme" in app_labels(ui_tree()), "the actual Settings Theme row")


def theme_button(label: str) -> tuple[int, int] | None:
    xml = ui_tree()
    labels = app_labels(xml)
    # Check the closed row, not an identically named menu choice. Its menu
    # button is to the right of the static Theme heading and value.
    if "Theme" not in labels or THEME_LABELS.intersection(labels) != {label}:
        return None
    return control_point(xml, f"Change theme, current: {label}", right_half=True)


def theme_menu_shows(label: str) -> bool:
    return theme_button(label) is not None


def choose_theme(previous: str, selected: str) -> None:
    tap_point(wait_for(lambda: theme_button(previous), f"the previous {previous} selection"))
    tap_control(selected)
    wait_for(lambda: theme_menu_shows(selected), f"the saved {selected} selection")


def choose_light() -> None:
    choose_theme("Dark", "Light")


def capture_emulator_pixels() -> bytes:
    # exec-out preserves binary stdout. The screenshot stays in memory, and
    # only representative RGB values may be written to the smoke evidence.
    try:
        result = subprocess.run(
            ["adb", "-s", SERIAL, "exec-out", "screencap"],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=15,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        raise ReviewError("ADB could not capture the disposable emulator's screen.") from None
    if result.returncode:
        raise ReviewError("ADB could not capture the disposable emulator's screen.")
    return result.stdout


def sample_settings_gutters(pixels: bytes, theme_y: int) -> tuple[bytes, ...]:
    # Android 14's raw screencap sends four uint32s (width, height, pixel
    # format, color space) followed by tightly packed rows. The exact review
    # gate owns an x86-64 portrait emulator with this display geometry.
    # https://android.googlesource.com/platform/frameworks/base/+/android-platform-14.0.0_r1/cmds/screencap/screencap.cpp
    header_bytes = 16
    if len(pixels) < header_bytes:
        raise ReviewError("The Android screen capture is incomplete.")
    width, height, pixel_format, color_space = struct.unpack_from("<4I", pixels)
    if (
        (width, height) != (DISPLAY_WIDTH, DISPLAY_HEIGHT)
        or pixel_format not in (1, 2)
        or color_space not in (0, 1)
        or len(pixels) != header_bytes + width * height * 4
    ):
        raise ReviewError("The Android screen capture geometry, pixel format, or size was unexpected.")
    if not 200 <= theme_y <= height - 120:
        raise ReviewError("The Settings theme row is outside the expected app body.")

    # The body has a minimum 16dp horizontal padding (~36px at 360 dpi);
    # sample both gutters away from the card, text, status and navigation.
    rows = (theme_y - 12, theme_y, theme_y + 12)
    inset = (9, 16, 23)
    columns = (*inset, *(width - 1 - x for x in inset))
    offsets = (header_bytes + (width * y + x) * 4 for y in rows for x in columns)
    return tuple(pixels[offset : offset + 3] for offset in offsets)


def matches_scaffold_color(sample: bytes, expected: bytes) -> bool:
    return len(sample) == 3 and all(
        abs(actual - reference) <= CHANNEL_TOLERANCE
        for actual, reference in zip(sample, expected)
    )


def expect_painted_theme(label: str, paint: str | None = None) -> bytes:
    expected_paint = paint or label
    expected_rgb = SCAFFOLD_RGB[expected_paint]

    def check():
        point = theme_button(label)
        if point is None:
            return None
        samples = sample_settings_gutters(capture_emulator_pixels(), point[1])
        if all(matches_scaffold_color(sample, expected_rgb) for sample in samples):
            return samples[0]
        return None

    return wait_for(check, f"the painted {expected_paint} Settings scaffold ({label} selection)", seconds=24)


def parse_palette_row(
    report: str, pattern: re.Pattern[str], expected: tuple[str, str, str]
) -> Palette | None:
    rows = pattern.findall(report)
    if len(rows) != 1:
        return None
    first, second, third = rows[0]
    palette = (bytes.fromhex(first), bytes.fromhex(second), bytes.fromhex(third))
    if not all(
        matches_scaffold_color(color, SCAFFOLD_RGB[label])
        for color, label in zip(palette, expected)
    ):
        return None
    return palette


def parse_palette_evidence(report: str) -> Palette | None:
    return parse_palette_row(report, PALETTE_LINE, ("Dark", "Light", "Light"))


def parse_system_evidence(report: str) -> Palette | None:
    return parse_palette_row(report, SYSTEM_PALETTE_LINE, ("Dark", "Light", "Dark"))


def launch_and_check(previous: str | None = None) -> str:
    # Android's optional wait-for-launch report can time out on a busy runner.
    # Start the exact Activity once; the PID and app hierarchy below are the
    # bounded proof that it actually opened.
    adb("shell", "am", "start", "-n", ACTIVITY)
    pid = wait_for(current_pid, "the Command Center process")
    if pid == previous:
        raise ReviewError("Android returned the previous process instead of a cold restart.")
    wait_for(login_visible, "the offline Login and local preview controls")
    if pid != current_pid():
        raise ReviewError("The Command Center process changed during startup.")
    return pid


def set_android_appearance(paint: str) -> None:
    # The caller has already validated this fresh, disposable API 34 AVD.
    # uiMode also reports its saved setting for independent readback.
    night = {"Dark": "yes", "Light": "no"}[paint]
    adb("shell", "cmd", "uimode", "night", night)
    wait_for(
        lambda: value("shell", "cmd", "uimode", "night") == f"Night mode: {night}",
        f"Android's {paint} appearance selection",
        seconds=16,
    )


def verify_system_after_restart(previous: str) -> Palette:
    set_android_appearance("Dark")
    choose_theme("Light", "System")
    dark_before = expect_painted_theme("System", "Dark")
    if current_pid() != previous:
        raise ReviewError("The process changed before the saved System theme restart.")
    adb("shell", "am", "force-stop", APP_ID)
    wait_for(lambda: current_pid() is None, "the saved System process to stop")
    # Deliberately change Android while the app is stopped. Explicit Dark or
    # Light fallback cannot satisfy the claimed System choice and both colors.
    set_android_appearance("Light")
    if current_pid() is not None:
        raise ReviewError("The app started before the offline System restart check.")
    restarted_pid = launch_and_check(previous=previous)
    open_theme_settings()
    light_after = expect_painted_theme("System", "Light")
    if current_pid() != restarted_pid:
        raise ReviewError("The restarted process changed before the System palette check.")
    set_android_appearance("Dark")
    dark_after = expect_painted_theme("System", "Dark")
    if current_pid() != restarted_pid:
        raise ReviewError("The restarted process changed during the live System theme check.")
    return (dark_before, light_after, dark_after)


def smoke(apk: Path, receipt: Path, revision: str) -> str:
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
        open_theme_settings()
        dark = expect_painted_theme("Dark")
        choose_light()
        light = expect_painted_theme("Light")
        print("Android rendered the Dark and Light Settings scaffold before restart.", flush=True)
        adb("shell", "am", "force-stop", APP_ID)
        wait_for(lambda: current_pid() is None, "the original process to stop")
        second = launch_and_check(previous=first)
        print("A different process reached the same offline controls after force-stop.", flush=True)
        open_theme_settings()
        wait_for(lambda: theme_menu_shows("Light"), "the persisted Light selection")
        restarted = expect_painted_theme("Light")
        if current_pid() != second:
            raise ReviewError("The new Android process changed before the saved theme check.")
        print("Settings still shows Light after full process restart, without reselecting it.", flush=True)
        print("Android rendered the Light Settings scaffold in the restarted process.", flush=True)
        system = verify_system_after_restart(second)
        print("System stayed selected in a new process and followed Android without reselecting.", flush=True)
    finally:
        adb("shell", "rm", "-f", UI_DUMP)

    return render_smoke_evidence(verified, (dark, light, restarted), system)


def render_smoke_evidence(
    verified: str, palette: Palette | None = None, system: Palette | None = None
) -> str:
    sample_line = ""
    system_line = ""
    scope = "It checks the saved theme selection, not the painted theme after restart."
    if palette is not None:
        swatches = " / ".join("#" + sample.hex().upper() for sample in palette)
        sample_line = f"- {PALETTE_LABEL}: {swatches}.\n"
        scope = (
            "The palette check samples the Settings scaffold only. "
            "It does not certify the rest of the screen or other routes."
        )
    if system is not None:
        shades = " / ".join("#" + sample.hex().upper() for sample in system)
        system_line = (
            "- Kept System selected across a separate process restart and confirmed a live Android appearance change.\n"
            f"- {SYSTEM_PALETTE_LABEL}: {shades}.\n"
        )
    return f"""# Command Center: exact Android review APK smoke evidence

```text
{verified}
```

Fresh disposable Android API 34 emulator. Airplane mode on; Wi-Fi and mobile data off.

- Matched the installed base APK to the recorded SHA-256 via ADB.
- Confirmed the offline Login and local-preview controls on the first launch.
- Selected Light in Settings, force-stopped the app, and opened the same controls in a different app process.
- Confirmed Light stayed selected after restart without reselecting it.
{sample_line}{system_line}
This is not a physical-device, TalkBack, live-auth, or release-signing check.
{scope}
The integration-APK matrix and manual QA checklist are separate.
"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apk", type=Path, required=True)
    parser.add_argument("--receipt", type=Path, required=True)
    parser.add_argument("--revision", required=True)
    parser.add_argument("--report", type=Path, help="write the evidence only after a successful smoke")
    args = parser.parse_args()
    try:
        evidence = smoke(args.apk, args.receipt, args.revision)
        if args.report is not None:
            try:
                args.report.write_text(evidence, encoding="utf-8")
            except OSError:
                raise ReviewError("The automated evidence report could not be written.") from None
    except ReviewError as exc:
        print(f"Exact Android APK smoke stopped: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
