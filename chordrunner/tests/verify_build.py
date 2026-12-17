"""Check the installable bundles in a temporary directory without using launchd."""

from pathlib import Path
import plistlib
import runpy
import subprocess
import tempfile

cli = Path(__file__).resolve().parents[1] / "bin/chordrunner"
installer = runpy.run_path(str(cli))
build = installer["BUILD"]
window = build / installer["WINDOW"].name


def check_bundle(bundle, identifier, executable):
    info = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
    assert info["CFBundleIdentifier"] == identifier
    assert info["CFBundleExecutable"] == executable
    assert (bundle / "Contents/MacOS" / executable).stat().st_mode & 0o111


check_bundle(window, installer["SETTINGS_ID"], window.stem)
control = window / "Contents/Resources/chordrunner"
assert control.read_bytes() == cli.read_bytes()
subprocess.run([control, "--help"], stdout=subprocess.DEVNULL, check=True)

with tempfile.TemporaryDirectory(prefix="ChordRunner install ") as folder:
    # Exercise the same file list, modes, checksums and signature checks as the installer.
    subprocess.run(["/bin/sh", "-eu", "-c", installer["copy_helpers"]()], cwd=folder, check=True)
    helper = Path(folder) / installer["APP"].name
    check_bundle(helper, installer["SERVICE"], installer["HELPER"].name)
    assert (Path(folder) / installer["RUNNER"].name).stat().st_mode & 0o111
print("Verified ChordRunner settings app, helper and login agent")
