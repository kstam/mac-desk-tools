"""Exercise the service lifecycle without registering jobs on the test Mac."""
from pathlib import Path
import plistlib
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, call


class LifecycleTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="ChordRunner test's ")
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        cli = Path(__file__).resolve().parents[1] / "bin/chordrunner"
        self.c = c = runpy.run_path(str(cli))["uninstall"].__globals__
        for key in ("HELPER", "APP", "RUNNER", "CONTROL", "USER", "SYSTEM", "WINDOW"):
            c[key] = root / "ChordRunner.app" / c[key].relative_to(c["WINDOW"])
        c.update(FOLDER=root, STATUS=root / "status", admin=Mock(), subprocess=Mock(),
                 loaded=Mock(return_value=False), service=Mock(return_value="enabled"),
                 running=Mock(return_value=True), time=Mock())
        for relative in c["FILES"]:
            file = c["WINDOW"] / relative
            file.parent.mkdir(parents=True, exist_ok=True)
            file.touch()
        self.info = c["WINDOW"] / "Contents/Info.plist"
        self.info.write_bytes(plistlib.dumps({"CFBundleIdentifier": c["SETTINGS_ID"]}))
        jobs = runpy.run_path(str(cli.parents[1] / "package.py"))["jobs"](c["UID"])
        for path, data in jobs.items():
            (c["WINDOW"] / "Contents/Library" / path).write_bytes(plistlib.dumps(data))
        c["STATUS"].write_text("Listening")

    def test_cancel_before_any_mutation(self):
        c = self.c
        c["admin"].side_effect = subprocess.CalledProcessError(1, "osascript")
        with self.assertRaises(subprocess.CalledProcessError):
            c["uninstall"]()
        c["service"].assert_not_called()
        self.assertTrue(all(c[key].exists() for key in ("USER", "SYSTEM", "STATUS", "WINDOW", "HELPER")))
        script = c["admin"].call_args.args[0]
        self.assertLess(script.index("agent unregister"), script.index("helper unregister"))
        self.assertLess(script.index("helper unregister"), script.index("tccutil"))
        self.assertLess(script.index("tccutil"), script.index("/bin/rm "))
        subprocess.run(["/bin/sh", "-n", "-c", script], check=True)

    def test_unexpected_files_and_wrong_owner_stop_removal(self):
        c = self.c
        extra = c["APP"] / "unexpected"
        extra.touch()
        with self.assertRaisesRegex(SystemExit, "Unexpected file"):
            c["uninstall"]()
        extra.unlink()
        c["UID"] += 1
        with self.assertRaisesRegex(SystemExit, "account"):
            c["uninstall"]()
        c["admin"].assert_not_called()

    def test_finder_metadata_and_redirected_folder(self):
        c = self.c
        (c["APP"] / ".DS_Store").touch()
        c["verify_installation"]()
        moved = c["APP"].with_suffix(".moved")
        c["APP"].rename(moved)
        c["APP"].symlink_to(moved)
        with self.assertRaisesRegex(SystemExit, "Unexpected"):
            c["uninstall"]()
        c["admin"].assert_not_called()

    def test_unapproved_daemon_never_starts_agent_or_saves(self):
        c = self.c
        for state in ("approval", "missing", "unregistered"):
            c["service"].return_value = state
            with self.assertRaises(SystemExit):
                c["configure"]("ctrl+cmd+j", "/usr/bin/true")
            c["service"].assert_called_with("helper", "register")
            self.assertTrue(c["STATUS"].exists())
            self.assertEqual(c["subprocess"].run.call_args.args[0][0], "/usr/bin/codesign")

    def test_configure_requires_fresh_status_and_restarts_only_existing_job(self):
        c = self.c
        for running in (False, True):
            c["loaded"].return_value = running
            c["time"].sleep.side_effect = lambda _: c["STATUS"].write_text("Listening")
            c["configure"]("ctrl+cmd+j", "/usr/bin/true")
            self.assertEqual(c["service"].call_args_list[-2:],
                             [call("helper", "register"), call("agent", "register")])
            self.assertEqual(c["subprocess"].run.call_args.args[0][1],
                             "kickstart" if running else "configure")
        c["time"].sleep.side_effect = None
        with self.assertRaisesRegex(SystemExit, "did not report"):
            c["configure"]("ctrl+cmd+j", "/usr/bin/true")

    def test_stale_listening_after_agent_exit_is_not_ready(self):
        c = self.c
        c["time"].sleep.side_effect = lambda _: c["STATUS"].write_text("Listening")
        c["running"].return_value = False
        with self.assertRaisesRegex(SystemExit, "exited"):
            c["configure"]("ctrl+cmd+j", "/usr/bin/true")

    def test_agent_approval_does_not_restart_job_or_report_ready(self):
        c = self.c
        c["loaded"].return_value = True
        c["service"].side_effect = ["enabled", "approval"]
        with self.assertRaisesRegex(SystemExit, "Login Items"):
            c["configure"]("ctrl+cmd+j", "/usr/bin/true")
        self.assertFalse(c["STATUS"].exists())
        self.assertEqual(c["subprocess"].run.call_args.args[0][1], "configure")
