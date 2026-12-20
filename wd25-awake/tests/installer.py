"""Run the actual hook with a disposable filesystem and launchctl double."""
from pathlib import Path
import subprocess
import tempfile
import unittest


class InstallerTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.label = "local.wd25.awake"
        self.plist = self.root / "Library/LaunchDaemons" / (self.label + ".plist")
        self.helper = self.root / "Library/PrivilegedHelperTools" / self.label
        self.loaded = self.root / "loaded"
        self.restored = self.root / "restored"
        self.bin = self.root / self.label
        self.bin.write_text('#!/bin/sh\ntest "$1" = restore && test ! -e loaded && test ! -e blocked && touch restored\n')
        self.bin.chmod(0o755)
        (self.root / self.plist.name).write_text("expected")
        launchctl = self.root / "launchctl"
        launchctl.write_text("""#!/bin/sh
case "$1" in
    print) test ! -e unknown || exit 1
           test -e loaded || exit 113 ;;
    bootstrap) test -f "$3" && touch loaded ;;
    bootout) test ! -e stuck || exit 1
             rm loaded ;;
    *) exit 1 ;;
esac
""")
        launchctl.chmod(0o755)
        hook = Path("installer/hook").read_text()
        hook = hook.replace("/usr/bin/id -u", "echo 0").replace("/bin/launchctl", "./launchctl")
        hook = hook.replace("/Library/", "$PWD/Library/")
        for name in ("preinstall", "postinstall"):
            (self.root / name).write_text(hook)

    def invoke(self, name="postinstall", success=True):
        result = subprocess.run(["/bin/sh", self.root / name, "test", "/", "/"],
                                cwd=self.root, text=True, capture_output=True)
        self.assertEqual(result.returncode == 0, success, result.stderr)

    def install(self):
        self.invoke("preinstall")
        for file in (self.plist, self.helper):
            file.parent.mkdir(parents=True)
            file.write_bytes((self.root / file.name).read_bytes())
        self.invoke()
        self.assertTrue(self.loaded.exists())
        (self.root / "remove").touch()

    def test_restore_before_removal(self):
        self.install()
        for failure in ("unknown", "stuck", "blocked"):
            (self.root / failure).touch()
            self.invoke(success=False)
            self.assertTrue(self.helper.exists() and self.plist.exists())
            self.assertFalse(self.restored.exists())
            (self.root / failure).unlink()
        self.invoke()
        self.assertTrue(self.restored.exists())
        self.assertFalse(self.helper.exists() or self.plist.exists() or self.loaded.exists())

    def test_wrong_remover(self):
        self.install()
        self.helper.write_text("other build")
        self.invoke(success=False)
        self.assertTrue(self.loaded.exists())
        self.assertFalse(self.restored.exists())

    def test_foreign_installation(self):
        self.helper.parent.mkdir(parents=True)
        self.helper.symlink_to("missing")
        self.invoke("preinstall", success=False)
        self.assertTrue(self.helper.is_symlink())


if __name__ == "__main__":
    unittest.main()
