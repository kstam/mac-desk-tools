"""Test launchd timing and uninstall recovery without touching the login session."""

import errno
import io
from pathlib import Path
import plistlib
import runpy
import shlex
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock


class LifecycleTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="ChordRunner test's ")
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        dest = root / "Application Support/ChordRunner"
        app = dest / "ChordRunnerHelper.app"
        cli = Path(__file__).resolve().parents[1] / "bin/chordrunner"
        self.c = c = runpy.run_path(str(cli))["uninstall"].__globals__
        self.out = io.BytesIO()
        c.update(DEST=dest, APP=app, RUNNER=dest / "ChordRunnerAgent",
                 HELPER=app / "Contents/MacOS/ChordRunnerHelper",
                 SYSTEM=root / "helper.plist", USER=root / "agent.plist",
                 WINDOW=root / "ChordRunner.app", STATUS=root / "status",
                 loaded=Mock(return_value=False), admin=Mock(),
                 subprocess=Mock(PIPE=subprocess.PIPE),
                 time=Mock(monotonic=Mock(return_value=0)))
        c["sys"] = SimpleNamespace(stdin=SimpleNamespace(buffer=io.BytesIO()),
                                   stdout=io.TextIOWrapper(self.out), stderr=io.StringIO(),
                                   exit=sys.exit)
        c["USER"].write_bytes(plistlib.dumps({
            "Label": c["AGENT"], "ProgramArguments": [str(c["RUNNER"]), "run"]}))
        c["SYSTEM"].write_bytes(plistlib.dumps({
            "Label": c["SERVICE"], "ProgramArguments": [str(c["HELPER"]), str(c["UID"])]}))
        for relative in c["HELPER_FILES"]:
            file = dest / relative
            file.parent.mkdir(parents=True, exist_ok=True)
            file.touch()
        self.info = c["WINDOW"] / "Contents/Info.plist"
        self.info.parent.mkdir(parents=True)
        self.info.write_bytes(plistlib.dumps({"CFBundleIdentifier": c["SETTINGS_ID"]}))
        c["STATUS"].write_text("Listening")

    def simulate_approval(self, script, prompt):
        # Run the generated filesystem commands only in the test directory.
        # Replace the launchctl boundary, including its asuser invocation.
        for line in script.splitlines():
            if "/bin/launchctl" in line:
                continue
            for word in shlex.split(line):
                if word.startswith("/") and word not in ("/bin/rm", "/bin/rmdir"):
                    self.assertIn(self.c["SYSTEM"].parent, Path(word).parents)
        subprocess.run(["/bin/sh", "-eu", "-c", script.replace("/bin/launchctl", "/usr/bin/true")],
                       check=True, capture_output=True)

    def test_cancel_before_any_mutation(self):
        c = self.c
        c["loaded"].return_value = True
        c["admin"].side_effect = subprocess.CalledProcessError(1, "osascript")
        with self.assertRaises(subprocess.CalledProcessError):
            c["uninstall"]()
        c["subprocess"].run.assert_not_called()
        self.assertTrue(all(c[key].exists() for key in ("USER", "SYSTEM", "STATUS", "WINDOW", "HELPER")))
        script = c["admin"].call_args.args[0]
        self.assertLess(script.index("bootout " + c["JOB"]), script.index("tccutil"))
        self.assertLess(script.index("bootout system/"), script.index("tccutil"))
        self.assertLess(script.index("tccutil"), script.index("/bin/rm "))

    def test_finder_metadata_and_missing_app_info(self):
        c = self.c
        c["admin"].side_effect = self.simulate_approval
        (c["DEST"] / ".DS_Store").touch()
        (c["APP"] / "Contents/.DS_Store").touch()
        self.info.unlink()
        c["uninstall"]()
        self.assertFalse(any(c[key].exists() for key in ("DEST", "USER", "SYSTEM", "STATUS")))
        self.assertTrue(c["WINDOW"].exists())
        self.assertIn("Move it aside", c["sys"].stderr.getvalue())

    def test_interrupted_removal_can_be_retried(self):
        c = self.c
        def interrupt(script, prompt):
            (c["DEST"] / "unexpected").touch()
            with self.assertRaises(subprocess.CalledProcessError):
                self.simulate_approval(script, prompt)
            raise OSError("interrupted removal")
        c["admin"].side_effect = interrupt
        with self.assertRaisesRegex(OSError, "interrupted"):
            c["uninstall"]()
        self.assertTrue(c["SYSTEM"].is_file())
        self.assertFalse(c["HELPER"].exists())
        c["admin"].side_effect = self.simulate_approval
        with self.assertRaisesRegex(SystemExit, "Unexpected file"):
            c["uninstall"]()
        (c["DEST"] / "unexpected").unlink()
        c["uninstall"]()
        self.assertFalse(any(c[key].exists() for key in ("DEST", "USER", "SYSTEM", "STATUS", "WINDOW")))

    def test_recover_after_system_plist_removed(self):
        c = self.c
        c["SYSTEM"].unlink()
        with self.assertRaises(SystemExit):
            c["uninstall"]()
        c["admin"].assert_not_called()
        for relative in c["HELPER_FILES"]:
            (c["DEST"] / relative).unlink()
        (c["DEST"] / ".DS_Store").touch()
        c["admin"].side_effect = self.simulate_approval
        c["uninstall"]()
        self.assertFalse(any(c[key].exists() for key in ("DEST", "USER", "STATUS", "WINDOW")))

    def test_wrong_owner_and_redirected_folder_fail_before_admin(self):
        c = self.c
        c["UID"] += 1
        with self.assertRaises(SystemExit):
            c["uninstall"]()
        c["UID"] -= 1
        c["APP"].rename(c["DEST"].parent / "redirected")
        c["APP"].symlink_to(c["DEST"].parent / "redirected")
        with self.assertRaises(SystemExit):
            c["uninstall"]()
        c["admin"].assert_not_called()
        c["subprocess"].run.assert_not_called()

    def test_delayed_bootout_then_immediate_eof_and_transient_bootstrap_error(self):
        c = self.c
        calls = []
        def sleep(seconds):
            if calls == ["bootout"]:
                self.assertEqual(self.out.getvalue(), b"")
            calls.append("wait")

        def launchctl(args, **kwargs):
            calls.append(args[1])
            if args[1] == "bootstrap":
                self.assertEqual(self.out.getvalue(), b"\x01")
                return subprocess.CompletedProcess(args, errno.EIO if calls.count("bootstrap") == 1 else 0)
        c["loaded"].side_effect = [True, True, False, False, False, False]
        c["time"].sleep.side_effect = sleep
        c["subprocess"].run.side_effect = launchctl
        c["pause_for_recording"]()
        self.assertEqual(calls, ["bootout", "wait", "bootstrap", "wait", "bootstrap"])

    def test_inactive_listener_stays_inactive(self):
        self.c["pause_for_recording"]()
        self.assertEqual(self.out.getvalue(), b"\x01")
        self.c["subprocess"].run.assert_not_called()

    def test_permanent_bootstrap_failure_is_reported(self):
        c = self.c
        c["loaded"].side_effect = [True, False, False, False]
        c["subprocess"].run.side_effect = [None, subprocess.CompletedProcess([], 1, stderr="denied")]
        with self.assertRaisesRegex(SystemExit, "denied"):
            c["pause_for_recording"]()
        self.assertEqual(c["subprocess"].run.call_count, 2)

    def test_retry_has_a_deadline(self):
        c = self.c
        c["time"].monotonic.side_effect = [0, 0, 2]
        c["subprocess"].run.return_value = subprocess.CompletedProcess([], errno.EIO, stderr="busy")
        with self.assertRaisesRegex(SystemExit, "busy"):
            c["resume_after_recording"]()
        self.assertEqual(c["subprocess"].run.call_count, 2)

    def test_late_teardown_after_pause_timeout_resumes_without_ready_signal(self):
        c = self.c
        c["time"].monotonic.side_effect = [0, 5, 5, 5]
        c["loaded"].side_effect = [True, True, True, False]
        c["subprocess"].run.return_value = subprocess.CompletedProcess([], 0)
        with self.assertRaisesRegex(SystemExit, "Timed out"):
            c["pause_for_recording"]()
        self.assertEqual(self.out.getvalue(), b"")
        self.assertEqual(c["subprocess"].run.call_args.args[0][1], "bootstrap")
