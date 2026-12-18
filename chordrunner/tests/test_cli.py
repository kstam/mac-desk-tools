"""Check the ChordRunner CLI without requiring launchd or a keyboard."""

from pathlib import Path
import plistlib
import runpy
import tempfile
import unittest
from unittest.mock import patch

chordrunner = runpy.run_path(str(Path(__file__).resolve().parents[1] / "bin/chordrunner"))


class ChordRunnerTests(unittest.TestCase):
    def test_keyboard_filter(self):
        matches = chordrunner["supported_keyboard"]
        keyboard = dict(Transport="USB", VendorID=1452, ProductID=615,
                        PrimaryUsagePage=1, PrimaryUsage=6)
        self.assertTrue(matches(keyboard))
        self.assertFalse(matches({}))
        for field, value in dict(Transport="Bluetooth", VendorID=123, ProductID=591,
                                 PrimaryUsagePage=7, PrimaryUsage=2).items():
            with self.subTest(field=field):
                self.assertFalse(matches({**keyboard, field: value}))

    def test_launchd_job_is_bound_to_one_account_and_binary(self):
        verify = chordrunner["verify_job"]
        binary = chordrunner["HELPER"]
        program = str(binary.relative_to(chordrunner["WINDOW"]))
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "job.plist"
            job = {"Label": "job", "BundleProgram": program, "ProgramArguments": ["/helper", "501"]}
            path.write_bytes(plistlib.dumps(job))
            verify(path, "job", binary, ["/helper", "501"])
            for label, args in (("other", ["/helper", "501"]), ("job", ["/helper", "502"]),
                                ("job", ["/other", "501"])):
                with self.subTest(label=label, args=args), self.assertRaises(SystemExit):
                    verify(path, label, binary, args)
            link = path.with_suffix(".link")
            link.symlink_to(path)
            with self.assertRaises(SystemExit):
                verify(link, "job", binary, ["/helper", "501"])

            for override in ({"Program": "/other"}, {"BundleProgram": "Contents/other"}):
                path.write_bytes(plistlib.dumps({**job, **override}))
                with self.subTest(override=override), self.assertRaises(SystemExit):
                    verify(path, "job", binary, ["/helper", "501"])

    @patch("subprocess.run")
    def test_running_requires_current_launchd_pid(self, run):
        run.return_value.returncode = 0
        run.return_value.stdout = "\tstate = spawn scheduled\n\tlast exit code = 78\n"
        self.assertFalse(chordrunner["running"]("job"))
        run.return_value.stdout = "\tstate = running\n\tpid = 123\n"
        self.assertTrue(chordrunner["running"]("job"))
        run.return_value.returncode = 1
        self.assertFalse(chordrunner["running"]("job"))
