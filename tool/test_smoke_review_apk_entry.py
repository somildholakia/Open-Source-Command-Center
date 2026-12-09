"""Regression tests for the guarded exact-artifact process smoke."""

import struct
import unittest
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import call, patch

import smoke_review_apk_entry as entry


def login_tree(package: str = entry.APP_ID, action: str = "Preview app (local demo)") -> str:
    return (
        f'<hierarchy><node package="{package}" text="Login to Terminal" />'
        f'<node package="{package}" content-desc="{action}" /></hierarchy>'
    )


def control(
    label: str,
    *,
    package: str = entry.APP_ID,
    clickable: str = "true",
    enabled: str = "true",
    bounds: str = "[400,500][800,560]",
) -> str:
    return (
        f'<node package="{package}" content-desc="{label}" '
        f'clickable="{clickable}" enabled="{enabled}" bounds="{bounds}" />'
    )


def tree(*nodes: str) -> str:
    return "<hierarchy>" + "".join(nodes) + "</hierarchy>"


def pixels(rgb: bytes, pixel_format=1, color_space=1) -> bytearray:
    header = struct.pack(
        "<4I", entry.DISPLAY_WIDTH, entry.DISPLAY_HEIGHT, pixel_format, color_space
    )
    return bytearray(header + (rgb + b"\xff") * (entry.DISPLAY_WIDTH * entry.DISPLAY_HEIGHT))


class ReviewEntryTest(unittest.TestCase):
    def test_only_the_real_package_with_both_labels_counts_as_login(self):
        self.assertTrue(entry.is_login_tree(login_tree()))
        self.assertFalse(entry.is_login_tree(login_tree("test.other.app")))
        self.assertFalse(entry.is_login_tree(login_tree(action="Preview")))
        self.assertFalse(entry.is_login_tree("<truncated"))
        self.assertFalse(entry.is_login_tree(login_tree().replace("hierarchy", "other")))

    def test_native_target_uses_only_exact_enabled_app_controls_with_valid_bounds(self):
        xml = tree(
            control("Dark", clickable="false"),
            control("Dark", enabled="false"),
            control("Dark", package="another.app"),
            control("Dark", bounds="[1,1][5000,6000]"),
            control("Use Dark"),
            control("Dark&#10;Open menu"),
        )
        self.assertEqual(entry.control_point(xml, "Dark"), (600, 530))
        self.assertIsNone(entry.control_point(xml, "Light"))
        with self.assertRaisesRegex(entry.ReviewError, "more than one distinct"):
            entry.control_point(
                tree(control("Dark"), control("Dark", bounds="[12,34][56,78]")),
                "Dark",
            )

    def test_nested_control_bounds_intersect_but_disjoint_controls_are_rejected(self):
        xml = tree(
            control("Dark", bounds="[520,500][850,610]"),
            control("Dark", bounds="[600,530][800,600]"),
        )
        self.assertEqual(entry.control_point(xml, "Dark"), (700, 565))
        self.assertEqual(
            entry.control_point(
                tree(control("Dark", bounds="[20,500][240,560]"), control("Dark")),
                "Dark",
                right_half=True,
            ),
            (600, 530),
        )

    def test_open_theme_settings_uses_the_app_route_and_scrolls_only_when_needed(self):
        profile = tree(control("This is your space", clickable="false"))
        settings = tree(control("Theme", clickable="false"))
        with (
            patch.object(entry, "tap_control") as buttons,
            patch.object(entry, "tap_point") as tap,
            patch.object(entry, "adb") as adb,
            patch.object(entry, "ui_tree", side_effect=[
                profile, profile, tree(control("Settings")), settings,
            ]),
        ):
            entry.open_theme_settings()
        self.assertEqual(buttons.call_args_list, [call(entry.PREVIEW_LABEL), call("Profile")])
        adb.assert_called_once_with("shell", "input", "swipe", "540", "1510", "540", "730", "320")
        tap.assert_called_once_with((600, 530))

    def test_open_popup_does_not_count_as_a_saved_preference(self):
        label = control("Theme", clickable="false")
        with patch.object(entry, "ui_tree", return_value=tree(label, control("Light", clickable="false"), control("Change theme, current: Light"))):
            self.assertTrue(entry.theme_menu_shows("Light"))
            self.assertFalse(entry.theme_menu_shows("Dark"))
        with patch.object(entry, "ui_tree", return_value=tree(label, control("Light"), control("System"))):
            self.assertFalse(entry.theme_menu_shows("Light"))
        with patch.object(entry, "ui_tree", return_value=tree(label, control("Light"))):
            self.assertFalse(entry.theme_menu_shows("Light"))
        with patch.object(entry, "ui_tree", return_value=tree(label, control("System", clickable="false"), control("Change theme, current: System"))):
            self.assertTrue(entry.theme_menu_shows("System"))
        with patch.object(entry, "ui_tree", return_value=tree(label, control("System"), control("Light"))):
            self.assertFalse(entry.theme_menu_shows("System"))

    def test_rejects_wrong_shape_format_and_non_body_capture(self):
        dark = entry.SCAFFOLD_RGB["Dark"]
        good = pixels(dark)
        self.assertEqual(entry.sample_settings_gutters(good, 550), (dark,) * 18)
        for malformed in (good[:10], good[:-1], pixels(dark, 6), pixels(dark, 1, 2)):
            with self.subTest(capture_size=len(malformed)), self.assertRaises(entry.ReviewError):
                entry.sample_settings_gutters(malformed, 550)
        wrong_size = bytes(4) + good[4:]
        with self.assertRaisesRegex(entry.ReviewError, "geometry"):
            entry.sample_settings_gutters(wrong_size, 550)
        with self.assertRaisesRegex(entry.ReviewError, "outside the expected app body"):
            entry.sample_settings_gutters(good, 10)

    def test_light_label_alone_cannot_pass_and_both_gutters_must_match(self):
        dark = entry.SCAFFOLD_RGB["Dark"]
        light = entry.SCAFFOLD_RGB["Light"]
        light_with_overlay = pixels(light)
        x, y = entry.DISPLAY_WIDTH - 1 - 16, 550 + 12
        offset = 16 + (entry.DISPLAY_WIDTH * y + x) * 4
        light_with_overlay[offset : offset + 3] = dark
        with (
            patch.object(entry, "theme_button", return_value=(600, 550)) as semantic,
            patch.object(entry, "capture_emulator_pixels", side_effect=[
                pixels(dark), light_with_overlay, pixels(light, 2),
            ]) as screenshot,
            patch.object(entry.time, "sleep"),
        ):
            self.assertEqual(entry.expect_painted_theme("Light"), light)
        self.assertEqual(screenshot.call_count, 3)
        self.assertEqual(semantic.call_args_list, [call("Light")] * 3)

    def test_missing_settings_semantics_never_samples_a_different_screen(self):
        with (
            patch.object(entry, "theme_button", return_value=None),
            patch.object(entry, "capture_emulator_pixels") as screenshot,
            patch.object(entry.time, "monotonic", side_effect=[0, 25]),
        ):
            with self.assertRaisesRegex(entry.ReviewError, "painted Light Settings scaffold"):
                entry.expect_painted_theme("Light")
        screenshot.assert_not_called()

    def test_expected_scaffold_matches_the_application_tokens(self):
        root = Path(__file__).resolve().parent.parent
        source = (root / "lib/core/theme/app_colors.dart").read_text(encoding="utf-8")
        for theme, actual in entry.SCAFFOLD_RGB.items():
            self.assertIn(f"background{theme} = Color(0xFF{actual.hex().upper()})", source)

    def test_verified_artifact_precedes_device_actions(self):
        with (
            patch.object(entry, "read_verified_receipt", side_effect=entry.ReviewError("mismatch")),
            patch.object(entry, "adb") as adb,
            patch.object(entry, "require_disposable_android") as device,
        ):
            with self.assertRaisesRegex(entry.ReviewError, "mismatch"):
                entry.smoke(Path("debug.apk"), Path("receipt.txt"), "f" * 40)
            adb.assert_not_called()
            device.assert_not_called()

    def test_refuses_another_device_or_preinstalled_app(self):
        for properties in [
            ["another-avd"],
            [f"{entry.AVD}\nOK", "0"],
            [f"{entry.AVD}\nOK", "1", "35"],
        ]:
            with (
                self.subTest(properties=properties),
                patch.object(entry, "value", side_effect=properties),
                patch.object(entry, "adb") as adb,
            ):
                with self.assertRaisesRegex(entry.ReviewError, "disposable CI"):
                    entry.require_disposable_android()
                adb.assert_not_called()

        with (
            patch.object(entry, "value", side_effect=[f"{entry.AVD}\nOK", "1", "34"]),
            patch.object(entry, "adb", return_value=(0, "package:existing")),
        ):
            with self.assertRaisesRegex(entry.ReviewError, "already be installed"):
                entry.require_disposable_android()

    def test_requires_offline_state_before_install(self):
        apk = Path("review.apk")
        with (
            patch.object(entry, "read_verified_receipt", return_value="sha " + "a" * 64),
            patch.object(entry, "require_disposable_android"),
            patch.object(entry, "adb") as adb,
            patch.object(entry, "value", return_value="1") as checked,
            patch.object(entry, "check_installed") as installed,
        ):
            with self.assertRaisesRegex(entry.ReviewError, "airplane-mode state"):
                entry.smoke(apk, Path("receipt.txt"), "f" * 40)
            self.assertNotIn(call("install", str(apk)), checked.call_args_list)
            installed.assert_not_called()
            self.assertIn(call("shell", "svc", "wifi", "disable"), adb.call_args_list)

    def test_rejects_old_pid_or_process_not_alive_after_the_login_tree(self):
        with (
            patch.object(entry, "adb") as start,
            patch.object(entry, "current_pid", return_value="123"),
            patch.object(entry, "login_visible") as login,
        ):
            with self.assertRaisesRegex(entry.ReviewError, "previous process"):
                entry.launch_and_check(previous="123")
            login.assert_not_called()
            start.assert_called_once_with("shell", "am", "start", "-n", entry.ACTIVITY)
        with (
            patch.object(entry, "adb"),
            patch.object(entry, "current_pid", side_effect=["200", None]),
            patch.object(entry, "login_visible", return_value=True),
        ):
            with self.assertRaisesRegex(entry.ReviewError, "changed during startup"):
                entry.launch_and_check()

    def test_android_appearance_checks_command_readback(self):
        with (
            patch.object(entry, "adb") as command,
            patch.object(entry, "value", return_value="Night mode: yes") as state,
        ):
            entry.set_android_appearance("Dark")
        command.assert_called_once_with("shell", "cmd", "uimode", "night", "yes")
        state.assert_called_once_with("shell", "cmd", "uimode", "night")
        with (
            patch.object(entry, "adb"),
            patch.object(entry, "value", return_value="Night mode: yes"),
            patch.object(entry.time, "monotonic", side_effect=[0, 17]),
        ):
            with self.assertRaisesRegex(entry.ReviewError, "Light appearance"):
                entry.set_android_appearance("Light")

    def test_system_restart_switches_android_while_stopped_and_never_reselects(self):
        dark, light = entry.SCAFFOLD_RGB["Dark"], entry.SCAFFOLD_RGB["Light"]
        events = []
        with (
            patch.object(entry, "set_android_appearance", side_effect=lambda paint: events.append(("os", paint))),
            patch.object(entry, "choose_theme", side_effect=lambda *args: events.append(("choose", *args))),
            patch.object(entry, "expect_painted_theme", side_effect=lambda mode, paint: (
                events.append(("paint", mode, paint)) or entry.SCAFFOLD_RGB[paint]
            )),
            patch.object(entry, "current_pid", side_effect=["101", None, None, "102", "102"]),
            patch.object(entry, "adb", side_effect=lambda *args: events.append(("adb", *args))),
            patch.object(entry, "launch_and_check", side_effect=lambda previous: (
                events.append(("launch", previous)) or "102"
            )),
            patch.object(entry, "open_theme_settings", side_effect=lambda: events.append(("settings",))),
        ):
            self.assertEqual(entry.verify_system_after_restart("101"), (dark, light, dark))
        self.assertEqual(events, [
            ("os", "Dark"),
            ("choose", "Light", "System"),
            ("paint", "System", "Dark"),
            ("adb", "shell", "am", "force-stop", entry.APP_ID),
            ("os", "Light"),
            ("launch", "101"),
            ("settings",),
            ("paint", "System", "Light"),
            ("os", "Dark"),
            ("paint", "System", "Dark"),
        ])

    def test_system_gate_rejects_a_redraw_in_an_unexpected_new_process(self):
        with (
            patch.object(entry, "set_android_appearance"),
            patch.object(entry, "choose_theme"),
            patch.object(entry, "expect_painted_theme"),
            patch.object(entry, "current_pid", side_effect=["101", None, None, "102", "103"]),
            patch.object(entry, "adb"),
            patch.object(entry, "launch_and_check", return_value="102"),
            patch.object(entry, "open_theme_settings"),
        ):
            with self.assertRaisesRegex(entry.ReviewError, "changed during the live System"):
                entry.verify_system_after_restart("101")

    def test_full_smoke_checks_exact_install_then_stops_and_relaunches(self):
        apk = Path("review.apk")
        digest = "a" * 64
        revision = "f" * 40
        metadata = (
            f"Source revision: {revision}\nApp version: 1.0.0+1\nAPK SHA-256: {digest}"
        )
        with (
            patch.object(entry, "read_verified_receipt", return_value=metadata),
            patch.object(entry, "require_disposable_android"),
            patch.object(entry, "configure_offline"),
            patch.object(entry, "value", return_value="Success") as value,
            patch.object(entry, "check_installed") as installed,
            patch.object(entry, "current_pid", side_effect=[None, None, "102"]) as pid,
            patch.object(entry, "launch_and_check", side_effect=["101", "102"]) as launch,
            patch.object(entry, "open_theme_settings") as open_settings,
            patch.object(entry, "choose_light") as choose_light,
            patch.object(entry, "expect_painted_theme", side_effect=[
                entry.SCAFFOLD_RGB["Dark"], entry.SCAFFOLD_RGB["Light"], entry.SCAFFOLD_RGB["Light"],
            ]) as paint,
            patch.object(entry, "theme_menu_shows", return_value=True) as saved,
            patch.object(entry, "verify_system_after_restart", return_value=(
                entry.SCAFFOLD_RGB["Dark"], entry.SCAFFOLD_RGB["Light"], entry.SCAFFOLD_RGB["Dark"],
            )) as system_restart,
            patch.object(entry, "adb") as adb,
            patch("builtins.print"),
        ):
            report = entry.smoke(apk, Path("receipt.txt"), revision)
            self.assertIn(metadata, report)
            self.assertIn("API 34 emulator", report)
            self.assertIn("Matched the installed base APK", report)
            self.assertIn("different app process", report)
            self.assertIn("Light stayed selected", report)
            self.assertIn("System before restart / restarted System / System toggled live", report)
            self.assertIn("Settings scaffold RGB (Dark / Light / restarted Light): #0A0E27 / #F2F5FA / #F2F5FA.", report)
            self.assertIn("not a physical-device, TalkBack, live-auth, or release-signing check", report)
            self.assertNotIn(entry.SERIAL, report)
            self.assertNotIn(str(apk), report)
            self.assertNotIn("101", report)
            self.assertNotIn("102", report)
            value.assert_called_once_with("install", str(apk))
            installed.assert_called_once_with(entry.SERIAL, digest)
            self.assertEqual(pid.call_count, 3)
            self.assertEqual(launch.call_args_list, [call(), call(previous="101")])
            self.assertEqual(open_settings.call_count, 2)
            choose_light.assert_called_once_with()
            saved.assert_called_once_with("Light")
            system_restart.assert_called_once_with("102")
            self.assertEqual(paint.call_args_list, [call("Dark"), call("Light"), call("Light")])
            self.assertEqual(
                adb.call_args_list,
                [
                    call("shell", "am", "force-stop", entry.APP_ID),
                    call("shell", "rm", "-f", entry.UI_DUMP),
                ],
            )

    def test_report_is_created_only_after_the_full_smoke_succeeds(self):
        with TemporaryDirectory() as workdir:
            path = Path(workdir) / "emulator-smoke-evidence.md"
            args = [
                "smoke_review_apk_entry.py",
                "--apk", "review.apk",
                "--receipt", "receipt.txt",
                "--revision", "f" * 40,
                "--report", str(path),
            ]
            with (
                patch.object(entry.sys, "argv", args),
                patch.object(entry.sys, "stderr", new_callable=StringIO) as stderr,
                patch.object(entry, "smoke", side_effect=entry.ReviewError("restart failed")) as failed,
            ):
                self.assertEqual(entry.main(), 1)
                failed.assert_called_once_with(Path("review.apk"), Path("receipt.txt"), "f" * 40)
                self.assertIn("restart failed", stderr.getvalue())
                self.assertFalse(path.exists())

            with (
                patch.object(entry.sys, "argv", args),
                patch.object(entry, "smoke", return_value="# completed smoke\n"),
            ):
                self.assertEqual(entry.main(), 0)
            self.assertEqual(path.read_text(encoding="utf-8"), "# completed smoke\n")

    def test_review_workflow_uploads_the_receipt_after_the_native_gate(self):
        root = Path(__file__).resolve().parent.parent
        workflow = (root / ".github/workflows/flutter-quality.yml").read_text(encoding="utf-8")
        quality = workflow.split("\n  android-preview:", 1)[0]
        smoke = quality.index("python3 tool/smoke_review_apk_entry.py")
        upload = quality.index("uses: actions/upload-artifact")
        archive = quality.index("python3 tool/verify_android_review_archive.py")
        self.assertLess(smoke, archive, "Archive evidence must follow native smoke.")
        self.assertLess(archive, upload, "The review ZIP check must precede sharing the APK.")
        gate = quality.split("      - name: Cold-launch", 1)[1].split(
            "      - name: Upload verified debug APK", 1
        )[0]
        self.assertIn("--report", gate)
        self.assertIn("--require-painted-theme", gate)
        self.assertIn("--require-system-restart", gate)
        self.assertNotIn("continue-on-error:", gate)
        self.assertIn("if: ${{ success() }}", quality[smoke:upload])
        self.assertIn("/emulator-smoke-evidence.md", quality[upload:])

    def test_install_digest_failure_never_launches_package(self):
        with (
            patch.object(entry, "read_verified_receipt", return_value="sha " + "a" * 64),
            patch.object(entry, "require_disposable_android"),
            patch.object(entry, "configure_offline"),
            patch.object(entry, "value", return_value="Success"),
            patch.object(entry, "check_installed", side_effect=entry.ReviewError("digest mismatch")),
            patch.object(entry, "launch_and_check") as launched,
        ):
            with self.assertRaisesRegex(entry.ReviewError, "digest mismatch"):
                entry.smoke(Path("review.apk"), Path("receipt.txt"), "f" * 40)
            launched.assert_not_called()


if __name__ == "__main__":
    unittest.main()
