import os
from pathlib import Path
import subprocess
import tempfile
import unittest


_DRIVER = Path(__file__).with_name("drive_android_system_theme.sh").resolve()
_MARKER = "OSCC theme request: "
_STEPS = ["initial-light", "switch-dark", "return-light"]


class AndroidSystemThemeDriverTest(unittest.TestCase):
    def _run(self, lines, *, serial="emulator-5554"):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            adb = root / "adb"
            adb.write_text('#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "$ADB_CALLS"\n')
            adb.chmod(0o755)
            log = root / "calls"
            env = os.environ | {"PATH": f"{root}:{os.environ['PATH']}", "ADB_CALLS": str(log)}
            run = subprocess.run(
                ["bash", _DRIVER, serial],
                input=lines,
                text=True,
                capture_output=True,
                check=False,
                env=env,
            )
            return run, log.read_text().splitlines() if log.exists() else []

    def test_only_the_ordered_emulator_theme_commands_are_sent(self):
        lines = "OSCC rotation request: standard-portrait\n" + "".join(
            _MARKER + step + "\n" for step in _STEPS
        )
        result, commands = self._run(lines)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, lines)
        self.assertEqual(commands, [
            "-s emulator-5554 shell cmd uimode night no",
            "-s emulator-5554 shell cmd uimode night yes",
            "-s emulator-5554 shell cmd uimode night no",
        ])

    def test_missing_out_of_order_unknown_and_physical_requests_fail(self):
        for lines, serial in [
            ("ordinary output\n", "emulator-5554"),
            (_MARKER + "switch-dark\n", "emulator-5554"),
            (_MARKER + "unrelated\n", "emulator-5554"),
            (_MARKER + "initial-light\n", "physical-device"),
        ]:
            with self.subTest(lines=lines, serial=serial):
                result, commands = self._run(lines, serial=serial)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(commands, [])
