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
    copied = Path(folder) / window.name
    command = installer["install_commands"](copied)
    subprocess.run(["/bin/sh", "-eu", "-c", command], check=True)
    assert copied.stat().st_mode & 0o777 == 0o755
    # A failed signature check must leave no partial installation.
    rejected = Path(folder) / "Rejected.app"
    bad = installer["install_commands"](rejected).replace("/usr/bin/codesign", "/usr/bin/false")
    result = subprocess.run(["/bin/sh", "-eu", "-c", bad])
    assert result.returncode != 0 and not rejected.exists()
    c = installer["verify_installation"].__globals__
    for key in ("HELPER", "APP", "RUNNER", "CONTROL", "USER", "SYSTEM", "WINDOW"):
        c[key] = copied / c[key].relative_to(c["WINDOW"])
    c["verify_installation"]()
    # Exercise the app's command dispatcher without querying live services.
    invalid = subprocess.run([c["CONTROL"], "--service", "unknown", "status"], timeout=5)
    assert invalid.returncode == 64
    # Simulate launchd's relative argv[0] with a working directory outside the app.
    subprocess.run(["Contents/Helpers/ChordRunnerAgent", "verify-peer"],
                   executable=c["RUNNER"], cwd=folder, check=True)
    check_bundle(c["APP"], c["SERVICE"], c["HELPER"].name)
    assert c["RUNNER"].stat().st_mode & 0o111
    assert plistlib.loads(c["SYSTEM"].read_bytes())["MachServices"] == {c["SERVICE"]: True}
    assert plistlib.loads(c["USER"].read_bytes())["KeepAlive"] is True
    assert {str(p.relative_to(copied)) for p in copied.rglob("*") if p.is_file()} == set(c["FILES"])
print("Verified ChordRunner settings app, helper and login agent")
