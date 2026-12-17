"""Install the switching script in a disposable home directory."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class SwitchInstallerTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="test home ")
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        self.target = self.home / ".local/bin/switch-dell-input"

    def install(self, *args, expected=0):
        result = subprocess.run([ROOT / "install-switch.sh", *args], cwd=self.home,
                                env={"HOME": str(self.home), "PATH": "/bin:/usr/bin"},
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, expected, result.stderr)

    def test_preview_and_install(self):
        self.install()
        self.install("--dry-run")
        self.install("--dry-run", "--apply", expected=2)
        self.assertFalse(self.target.parent.exists())
        self.install("--apply")
        self.assertEqual(self.target.read_bytes(), (ROOT / "switch-dell-input").read_bytes())
        self.assertEqual(self.target.stat().st_mode & 0o777, 0o700)
        before = self.target.stat()
        self.install("--apply")
        self.assertEqual(before, self.target.stat())

    def test_preserve_local_edits_and_permissions(self):
        self.install("--apply")
        self.target.chmod(0o600)
        self.install("--apply", expected=1)
        self.assertFalse(os.access(self.target, os.X_OK))
        self.target.write_text("custom script")
        self.target.chmod(0o700)
        self.install("--apply", expected=1)
        self.assertEqual(self.target.read_text(), "custom script")

    def test_refuse_symlink_even_when_dangling(self):
        self.target.parent.mkdir(parents=True)
        other = self.home / "other"
        self.target.symlink_to(other)
        self.install("--apply", expected=1)
        self.assertFalse(other.exists())
        other.write_text("keep this file")
        self.install("--apply", expected=1)
        self.assertTrue(self.target.is_symlink())
        self.assertEqual(other.read_text(), "keep this file")
