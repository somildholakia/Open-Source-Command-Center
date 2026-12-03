"""Regression tests for the guarded exact-artifact process smoke."""

import unittest
from pathlib import Path
from unittest.mock import call, patch

import smoke_review_apk_entry as entry


def login_tree(package: str = entry.APP_ID, action: str = "Preview app (local demo)") -> str:
    return (
        f'<hierarchy><node package="{package}" text="Login to Terminal" />'
        f'<node package="{package}" content-desc="{action}" /></hierarchy>'
    )


class ReviewEntryTest(unittest.TestCase):
    def test_only_the_real_package_with_both_labels_counts_as_login(self):
        self.assertTrue(entry.is_login_tree(login_tree()))
        self.assertFalse(entry.is_login_tree(login_tree("test.other.app")))
        self.assertFalse(entry.is_login_tree(login_tree(action="Preview")))
        self.assertFalse(entry.is_login_tree("<truncated"))
        self.assertFalse(entry.is_login_tree(login_tree().replace("hierarchy", "other")))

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
            patch.object(entry, "value", return_value="Status: ok"),
            patch.object(entry, "current_pid", return_value="123"),
            patch.object(entry, "login_visible") as login,
        ):
            with self.assertRaisesRegex(entry.ReviewError, "previous process"):
                entry.launch_and_check(previous="123")
            login.assert_not_called()
        with (
            patch.object(entry, "value", return_value="Status: ok"),
            patch.object(entry, "current_pid", side_effect=["200", None]),
            patch.object(entry, "login_visible", return_value=True),
        ):
            with self.assertRaisesRegex(entry.ReviewError, "changed during startup"):
                entry.launch_and_check()

    def test_full_smoke_checks_exact_install_then_stops_and_relaunches(self):
        apk = Path("review.apk")
        digest = "a" * 64
        with (
            patch.object(entry, "read_verified_receipt", return_value="sha " + digest),
            patch.object(entry, "require_disposable_android"),
            patch.object(entry, "configure_offline"),
            patch.object(entry, "value", return_value="Success") as value,
            patch.object(entry, "check_installed") as installed,
            patch.object(entry, "current_pid", side_effect=[None, None]) as pid,
            patch.object(entry, "launch_and_check", side_effect=["101", "102"]) as launch,
            patch.object(entry, "adb") as adb,
            patch("builtins.print"),
        ):
            entry.smoke(apk, Path("receipt.txt"), "f" * 40)
            value.assert_called_once_with("install", str(apk))
            installed.assert_called_once_with(entry.SERIAL, digest)
            self.assertEqual(pid.call_count, 2)
            self.assertEqual(launch.call_args_list, [call(), call(previous="101")])
            self.assertEqual(
                adb.call_args_list,
                [
                    call("shell", "am", "force-stop", entry.APP_ID),
                    call("shell", "rm", "-f", entry.UI_DUMP),
                ],
            )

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
