"""Exercise the Karabiner command and switch script against temporary executables."""

import json
import shlex
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
THUNDERBOLT = "Device Name: U4025QW"
DOCK = "Dell Pro Dock WD25@00150000"
TO_DP = ["BetterDisplay", "set", "-productName=DELL U4025QW", "-ddc", "-vcp=inputSelect", "-value=15"]
TO_TB = ["wd25-ddc", "set", "input", "thunderbolt"]


@unittest.skipUnless(Path("/bin/zsh").exists(), "Requires zsh")
class SwitchTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="test home ")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        local = self.home / ".local/bin"
        local.mkdir(parents=True)

        # Redirect the absolute system paths in a private copy. Never call a live display controller.
        script = (ROOT / "scripts/switch-dell-input").read_text()
        recorder = 'printf "%s\\n" "${0##*/}" "$@" >> "$HOME/calls"'
        for path, body in {
            "/usr/sbin/system_profiler": 'echo "$TB"; exit "$STATUS"',
            "/usr/sbin/ioreg": 'echo "$USB"',
            "/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay": recorder,
            "$HOME/.local/bin/wd25-ddc": recorder,
        }.items():
            fake = local / Path(path).name
            fake.write_text("#!/bin/sh\n" + body + "\n")
            fake.chmod(0o700)
            self.assertIn(path, script)
            if not path.startswith("$HOME"):
                script = script.replace(path, shlex.quote(str(fake)))
        (local / "switch-dell-input").write_text(script)

        config = json.loads((ROOT / "config/karabiner-switch-dell-input.json").read_text())
        (rule,) = config["rules"]
        (manipulator,) = rule["manipulators"]
        self.assertEqual(manipulator["from"]["key_code"], "k")
        self.assertCountEqual(manipulator["from"]["modifiers"]["mandatory"], ["control", "option", "command"])
        (action,) = manipulator["to"]
        self.command = action["shell_command"]
        self.assertEqual(self.command, '/bin/zsh "$HOME/.local/bin/switch-dell-input"')

    def route(self, tb="", usb="", status=0):
        result = subprocess.run(
            ["/bin/sh", "-c", self.command],
            env={"HOME": str(self.home), "TB": tb, "USB": usb, "STATUS": str(status)},
            capture_output=True,
            text=True,
            check=False,
        )
        log = self.home / "calls"
        calls = log.read_text().splitlines() if log.exists() else []
        self.assertEqual(result.returncode, 0 if calls else 1, result.stderr)
        return calls

    def test_direct_dell_takes_precedence_over_usb_dock(self):
        self.assertEqual(self.route(THUNDERBOLT, DOCK), TO_DP)

    def test_direct_dell(self):
        self.assertEqual(self.route(THUNDERBOLT), TO_DP)

    def test_dock(self):
        self.assertEqual(self.route(usb=DOCK), TO_TB)

    def test_unrelated_thunderbolt_device_does_not_override_dock(self):
        self.assertEqual(self.route("Thunderbolt SSD", DOCK), TO_TB)

    def test_unrelated_devices_do_nothing(self):
        self.assertEqual(self.route("Thunderbolt SSD", "USB hub"), [])

    def test_no_devices(self):
        self.assertEqual(self.route(), [])

    def test_failed_thunderbolt_detection_stops_before_dock_fallback(self):
        self.assertEqual(self.route(THUNDERBOLT, DOCK, status=1), [])
