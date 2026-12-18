"""Check the ChordRunner CLI without requiring launchd or a keyboard."""

from pathlib import Path
import runpy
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
