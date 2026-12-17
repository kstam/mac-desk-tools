"""Check the ChordRunner CLI without requiring launchd or a keyboard."""

from pathlib import Path
import plistlib
import runpy
import tempfile
import unittest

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
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "job.plist"
            path.write_bytes(plistlib.dumps({"Label": "job", "ProgramArguments": ["/helper", "501"]}))
            verify(path, "job", ["/helper", "501"])
            for label, args in (("other", ["/helper", "501"]), ("job", ["/helper", "502"]),
                                ("job", ["/other", "501"])):
                with self.subTest(label=label, args=args), self.assertRaises(SystemExit):
                    verify(path, label, args)
            link = path.with_suffix(".link")
            link.symlink_to(path)
            with self.assertRaises(SystemExit):
                verify(link, "job", ["/helper", "501"])
