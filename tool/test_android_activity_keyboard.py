import os
from pathlib import Path
import subprocess
import tempfile
import unittest


DRIVER = Path(__file__).with_name("drive_android_activity_keyboard.sh")
INITIAL = "OSCC Activity keyboard request: initial"
REPLACEMENT = "OSCC Activity keyboard request: replacement"


class AndroidActivityKeyboardDriverTests(unittest.TestCase):
    def run_driver(self, lines, serial="emulator-5554"):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            adb = root / "adb"
            log = root / "commands"
            adb.write_text("#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$COMMAND_LOG\"\n")
            adb.chmod(0o755)
            env = {**os.environ, "PATH": f"{temp}:{os.environ['PATH']}", "COMMAND_LOG": str(log)}
            result = subprocess.run(
                ["bash", str(DRIVER), serial],
                input="\n".join(lines) + "\n",
                check=False,
                text=True,
                capture_output=True,
                env=env,
            )
            return result, log.read_text().splitlines() if log.exists() else []

    def test_only_fixed_android_key_commands_are_sent_in_order(self):
        messages = ["test log", INITIAL, "another line", REPLACEMENT]
        result, commands = self.run_driver(messages)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), messages)
        self.assertEqual(commands, [
            "-s emulator-5554 shell input text elsewhere",
            "-s emulator-5554 shell input text keyboardfixture",
        ])

    def test_unrecognized_or_out_of_order_marker_stops_without_input(self):
        for marker in (REPLACEMENT, INITIAL + " ; echo unexpected"):
            with self.subTest(marker=marker):
                result, commands = self.run_driver([marker])
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(commands, [])

    def test_incomplete_handshake_fails(self):
        result, commands = self.run_driver([INITIAL])
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(len(commands), 1)

    def test_rejects_non_emulator_serial(self):
        result, commands = self.run_driver([INITIAL, REPLACEMENT], serial="physical")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(commands, [])
