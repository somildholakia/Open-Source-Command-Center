import os
from pathlib import Path
import subprocess
import tempfile
import unittest


_SCRIPT = Path(__file__).with_name("retry_android_maven.sh").resolve()
_RATE_LIMIT = (
    "Could not GET 'https://repo.maven.apache.org/maven2/"
    "org/jetbrains/kotlin/kotlin-gradle-plugins-bom/2.2.20/plugin.pom'. "
    "Received status code 429 from server: Too Many Requests\n"
)
_GRADLE_FAILURE = "Gradle task assembleDebug failed with exit code 1\n"
_PASS = "Built build/app/outputs/flutter-apk/app-debug.apk\nOSCC test output\n"


class RetryAndroidMavenTest(unittest.TestCase):
    def _run(
        self, first, *, status=1, second=_PASS, second_status=0,
        args=None, with_emulator_drivers=False,
    ):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            flutter = root / "flutter"
            flutter.write_text(
                '#!/usr/bin/env bash\n'
                'printf "%s\\n" "$*" >> "$FIXTURE_ARGS"\n'
                'if [[ -e "$FIXTURE_ATTEMPT" ]]; then\n'
                '  cat "$FIXTURE_SECOND"\n'
                '  exit "$FIXTURE_SECOND_STATUS"\n'
                'fi\n'
                'touch "$FIXTURE_ATTEMPT"\n'
                'cat "$FIXTURE_FIRST"\n'
                'exit "$FIXTURE_FIRST_STATUS"\n'
            )
            fake_sleep = root / "sleep"
            fake_sleep.write_text(
                '#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "$FIXTURE_SLEEPS"\n'
            )
            adb = root / "adb"
            adb.write_text(
                '#!/usr/bin/env bash\nprintf "%s\\n" "$*" >> "$FIXTURE_ADB"\n'
            )
            for executable in (flutter, fake_sleep, adb):
                executable.chmod(0o755)
            logs = {"FIRST": first, "SECOND": second}
            for key, value in logs.items():
                (root / key).write_text(value)
            env = os.environ | {
                "PATH": f"{root}:{os.environ['PATH']}",
                **{f"FIXTURE_{name}": str(root / name) for name in (
                    "FIRST", "SECOND", "ARGS", "SLEEPS", "ATTEMPT", "ADB"
                )},
                "FIXTURE_FIRST_STATUS": str(status),
                "FIXTURE_SECOND_STATUS": str(second_status),
            }
            command = ["bash", _SCRIPT, *(args or ("flutter", "test", "-d", "emulator-5554"))]
            if with_emulator_drivers:
                command = [
                    "bash", "-o", "pipefail", "-c",
                    'bash "$1" flutter test -d emulator-5554 '
                    '| bash "$2" emulator-5554 true 720x1280 '
                    '| bash "$3" emulator-5554',
                    "ci-pipeline",
                    _SCRIPT,
                    _SCRIPT.with_name("drive_android_rotation.sh"),
                    _SCRIPT.with_name("drive_android_system_theme.sh"),
                ]
            run = subprocess.run(
                command,
                capture_output=True,
                text=True,
                check=False,
                env=env,
                timeout=5,
            )
            recorded = [
                (root / name).read_text().splitlines() if (root / name).exists() else []
                for name in ("ARGS", "SLEEPS")
            ]
            if with_emulator_drivers:
                recorded.append((root / "ADB").read_text().splitlines())
            return run, *recorded

    def test_retry_preserves_the_live_rotation_and_theme_driver_stream(self):
        markers = "".join(
            f"OSCC rotation request: {phase}\n" for phase in (
                "standard-portrait", "standard-landscape", "return-portrait", "restore-compact"
            )
        ) + "".join(
            f"OSCC theme request: {phase}\n" for phase in (
                "initial-light", "switch-dark", "return-light"
            )
        )
        run, commands, waits, adb = self._run(
            _RATE_LIMIT + _GRADLE_FAILURE,
            second=_PASS + markers,
            with_emulator_drivers=True,
        )
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertTrue(run.stdout.endswith(_PASS + markers))
        self.assertEqual(len(commands), 2)
        self.assertEqual(waits, ["45"])
        self.assertEqual(adb, [
            "-s emulator-5554 shell wm user-rotation lock 0",
            "-s emulator-5554 shell wm size 880x1920",
            "-s emulator-5554 shell wm user-rotation lock 1",
            "-s emulator-5554 shell wm user-rotation lock 0",
            "-s emulator-5554 shell wm size 720x1280",
            "-s emulator-5554 shell wm user-rotation free",
            "-s emulator-5554 shell cmd uimode night no",
            "-s emulator-5554 shell cmd uimode night yes",
            "-s emulator-5554 shell cmd uimode night no",
        ])

    def test_normal_build_is_not_retried(self):
        args = ("flutter", "build", "apk", "--debug")
        run, commands, waits = self._run(_PASS, status=0, args=args)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout, _PASS)
        self.assertEqual(commands, ["build apk --debug"])
        self.assertEqual(waits, [])

    def test_gradle_dependency_429_retries_unchanged_once(self):
        first = _RATE_LIMIT + _GRADLE_FAILURE
        run, commands, waits = self._run(first)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout, first + _PASS)
        self.assertIn("Retrying once after 45 seconds.", run.stderr)
        self.assertEqual(commands, ["test -d emulator-5554"] * 2)
        self.assertEqual(waits, ["45"])

    def test_repeated_throttle_returns_second_exit_status(self):
        failure = _RATE_LIMIT + _GRADLE_FAILURE
        run, commands, waits = self._run(failure, second=failure, second_status=17)
        self.assertEqual(run.returncode, 17, run.stderr)
        self.assertEqual(commands, ["test -d emulator-5554"] * 2)
        self.assertEqual(waits, ["45"])

    def test_second_attempt_application_failure_stays_failed(self):
        run, commands, waits = self._run(
            _RATE_LIMIT + _GRADLE_FAILURE,
            second="EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK\n",
            second_status=1,
        )
        self.assertEqual(run.returncode, 1)
        self.assertEqual(len(commands), 2)
        self.assertEqual(waits, ["45"])

    def test_other_hosts_non_gradle_errors_and_post_build_failures_are_not_retried(self):
        cases = [
            _GRADLE_FAILURE,
            _RATE_LIMIT.replace("429", "403") + _GRADLE_FAILURE,
            _RATE_LIMIT.replace("repo.maven.apache.org", "mirror.example.invalid")
            + _GRADLE_FAILURE,
            _RATE_LIMIT + "00:00 +0 -1: Flutter application test failed\n",
            "Installing build/app-debug.apk…\n" + _RATE_LIMIT + _GRADLE_FAILURE,
            "✓ Built build/app-debug.apk\n" + _RATE_LIMIT + _GRADLE_FAILURE,
            "EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK\n" + _RATE_LIMIT + _GRADLE_FAILURE,
        ]
        for first in cases:
            with self.subTest(first=first):
                run, commands, waits = self._run(first, status=19)
                self.assertEqual(run.returncode, 19, run.stderr)
                self.assertEqual(commands, ["test -d emulator-5554"])
                self.assertEqual(waits, [])

    def test_unrelated_flutter_command_is_rejected(self):
        run, commands, waits = self._run(_PASS, status=0, args=("flutter", "pub", "get"))
        self.assertEqual(run.returncode, 2)
        self.assertEqual(commands, [])
        self.assertEqual(waits, [])
