import os
from pathlib import Path
import subprocess
import tempfile
import unittest


_DRIVER = Path(__file__).with_name("drive_android_rotation.sh").resolve()
_MARKER = "OSCC rotation request: "
_STAGES = ["standard-portrait", "standard-landscape", "return-portrait", "restore-compact"]


class AndroidRotationDriverTest(unittest.TestCase):
    def _run(self, lines, *, enabled="true", serial="emulator-5554"):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            fake = root / "adb"
            fake.write_text('#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "$ADB_CALLS"\n')
            fake.chmod(0o755)
            log = root / "calls"
            env = os.environ | {"PATH": f"{root}:{os.environ['PATH']}", "ADB_CALLS": str(log)}
            run = subprocess.run(
                ["bash", _DRIVER, serial, enabled, "720x1280"],
                input=lines, text=True, capture_output=True, env=env, check=False,
            )
            return run, log.read_text().splitlines() if log.exists() else []

    def test_ordered_markers_only_change_the_selected_emulator_display(self):
        lines = "ordinary test output\n" + "".join(_MARKER + stage + "\n" for stage in _STAGES)
        run, calls = self._run(lines)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout, lines)
        self.assertEqual(calls, [
            "-s emulator-5554 shell wm user-rotation lock 0",
            "-s emulator-5554 shell wm size 880x1920",
            "-s emulator-5554 shell wm user-rotation lock 1",
            "-s emulator-5554 shell wm user-rotation lock 0",
            "-s emulator-5554 shell wm size 720x1280",
            "-s emulator-5554 shell wm user-rotation free",
        ])

    def test_missing_out_of_order_disabled_and_non_emulator_requests_fail(self):
        for lines, enabled, serial in [
            ("ordinary output\n", "true", "emulator-5554"),
            (_MARKER + _STAGES[1] + "\n", "true", "emulator-5554"),
            (_MARKER + _STAGES[0] + "\n", "false", "emulator-5554"),
            (_MARKER + _STAGES[0] + "\n", "true", "physical-device"),
        ]:
            with self.subTest(lines=lines, enabled=enabled, serial=serial):
                run, calls = self._run(lines, enabled=enabled, serial=serial)
                self.assertNotEqual(run.returncode, 0)
                self.assertEqual(calls, [])
        run, calls = self._run("tablet test output\n", enabled="false")
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(calls, [])
