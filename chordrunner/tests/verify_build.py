"""Inspect the actual standalone package without registering jobs or requesting access."""
from pathlib import Path
import plistlib
import subprocess
import tempfile

source = Path(__file__).resolve().parents[1]
window = source / "build/ChordRunner.app"
contents = window / "Contents"
helper = contents / "Helpers/ChordRunnerHelper.app"
agent = contents / "Helpers/ChordRunnerAgent"


def check_bundle(bundle, identifier):
    info = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
    assert info["CFBundleIdentifier"] == identifier
    assert info["CFBundleExecutable"] == bundle.stem
    assert info["LSMinimumSystemVersion"] == "14.0"
    executable = bundle / "Contents/MacOS" / bundle.stem
    assert executable.stat().st_mode & 0o111
    return executable


control = check_bundle(window, "local.chordrunner.settings")
detector = check_bundle(helper, "local.chordrunner.helper")
hyper = contents / "Helpers/ChordRunnerHyperKey.app"
remapper = check_bundle(hyper, "local.chordrunner.hyper")
for binary in (control, agent, detector, remapper):
    build = subprocess.check_output(["xcrun", "vtool", "-show-build", binary], text=True)
    assert "minos 14.0\n" in build, build

cli = contents / "Resources/chordrunner"
assert cli.read_bytes() == (source / "ui/chordrunner").read_bytes()
subprocess.run([cli, "--help"], stdout=subprocess.DEVNULL, check=True)
subprocess.run([cli, "verify"], check=True)
assert subprocess.run([control, "--service", "unknown", "status"], timeout=5).returncode == 64
with tempfile.TemporaryDirectory() as folder:
    subprocess.run(["Contents/Helpers/ChordRunnerAgent", "verify-peer"],
                   executable=agent, cwd=folder, check=True)

daemon = plistlib.loads((contents / "Library/LaunchDaemons/local.chordrunner.helper.plist").read_bytes())
login = plistlib.loads((contents / "Library/LaunchAgents/local.chordrunner.login-agent.plist").read_bytes())
assert daemon["MachServices"] == {"local.chordrunner.helper": True}
assert "ProgramArguments" not in daemon
assert login["KeepAlive"] is True
sealed = plistlib.loads((contents / "_CodeSignature/CodeResources").read_bytes())["files2"]
hyper_job = plistlib.loads((contents / "Library/LaunchAgents/local.chordrunner.hyper.plist").read_bytes())
assert hyper_job["KeepAlive"] and hyper_job["LimitLoadToSessionType"] == "Aqua"
for definition, service in ((daemon, helper), (login, agent), (hyper_job, hyper)):
    digest = sealed[str(service.relative_to(contents))]["cdhash"]
    assert len(digest) == 20
    assert definition["EnvironmentVariables"] == {"CHORDRUNNER_SERVICE_CDHASH": digest.hex()}
print("Verified standalone ChordRunner settings app, helper and login agent")
