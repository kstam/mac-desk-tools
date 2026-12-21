"""The source CLI only builds and delegates. Native lifecycle tests live in ManagementTests.swift."""
import os
from pathlib import Path
import runpy
import subprocess
import unittest
from unittest.mock import call, patch


class SourceTests(unittest.TestCase):
    def setUp(self):
        path = Path(__file__).resolve().parents[1] / "bin/chordrunner"
        self.main = runpy.run_path(str(path))["main"]

    @patch("subprocess.run", side_effect=subprocess.CalledProcessError(1, ["package.sh"]))
    def test_failed_build_does_not_open_an_old_installer(self, run):
        with patch("sys.argv", ["chordrunner", "install"]), self.assertRaises(subprocess.CalledProcessError):
            self.main()
        run.assert_called_once()
        self.assertEqual(run.call_args.args[0][0].name, "package.sh")

    @patch("os.execv")
    @patch("pathlib.Path.is_file", return_value=True)
    def test_explicit_fingerprint_is_forwarded_as_a_value(self, exists, execute):
        command = ["configure", "ctrl+cmd+j", "/usr/bin/true"]
        for value in ("a" * 64, ""):
            for args in (["--allow-locked", value], ["--allow-locked=" + value]):
                with self.subTest(args=args), patch("sys.argv", ["chordrunner", *command, *args]):
                    self.main()
                    self.assertEqual(execute.call_args.args[1][1:], [*command, "--allow-locked", value])

    @patch("os.execv")
    @patch("subprocess.run")
    @patch("pathlib.Path.is_file", return_value=True)
    def test_build_only_for_install_or_update(self, exists, run, execute):
        for args in (["install"], ["update"], ["status"], ["uninstall"],
                     ["hyper-key", "status"], ["hyper-key", "off"], ["hyper-key", "on", "left-option"],
                     ["configure", "ctrl+cmd+j", "/usr/bin/true"],
                     ["configure", "ctrl+cmd+j", "/usr/bin/true", "--allow-locked"],
                     ["configure", "ctrl+cmd+j", "/usr/bin/true", "--allow-locked", "a" * 64],
                     ["configure", "ctrl+cmd+j", "/usr/bin/true", "--disallow-locked"]):
            with self.subTest(args=args), patch("sys.argv", ["chordrunner", *args]):
                run.reset_mock()
                execute.reset_mock()
                with patch("builtins.print"):
                    self.main()
                if args[0] in ("install", "update"):
                    root = Path(__file__).resolve().parents[1]
                    self.assertEqual(run.call_args_list, [
                        call([root / "package.sh", "--packages-only"], check=True),
                        call(["/usr/bin/open", root / "build/Install ChordRunner.pkg"], check=True),
                    ])
                    execute.assert_not_called()
                else:
                    executable, argv = execute.call_args.args
                    self.assertEqual(argv, [os.fspath(executable), *args])
                    self.assertEqual(str(executable), "/Applications/ChordRunner.app/Contents/Resources/chordrunner")
                    run.assert_not_called()
