"""The source CLI only builds and delegates. Native lifecycle tests live in ManagementTests.swift."""
import os
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch


class SourceTests(unittest.TestCase):
    def setUp(self):
        path = Path(__file__).resolve().parents[1] / "bin/chordrunner"
        self.main = runpy.run_path(str(path))["main"]

    @patch("os.execv")
    @patch("subprocess.run")
    @patch("pathlib.Path.is_file", return_value=True)
    def test_build_only_for_install_or_update(self, exists, run, execute):
        for args in (["install"], ["update"], ["status"], ["uninstall"],
                     ["configure", "ctrl+cmd+j", "/usr/bin/true"]):
            with self.subTest(args=args), patch("sys.argv", ["chordrunner", *args]):
                run.reset_mock()
                execute.reset_mock()
                self.main()
                executable, argv = execute.call_args.args
                self.assertEqual(argv, [os.fspath(executable), *args])
                if args[0] in ("install", "update"):
                    self.assertIn("build/ChordRunner.app", str(executable))
                    run.assert_called_once()
                else:
                    self.assertEqual(str(executable), "/Applications/ChordRunner.app/Contents/Resources/chordrunner")
                    run.assert_not_called()
