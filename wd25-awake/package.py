"""Make a local native Installer pair and check both expanded packages."""
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

LABEL = "local.wd25.awake"
VERSION = "1.0.1"
SOURCE = Path("installer")
HELPER = Path("PrivilegedHelperTools") / LABEL
PLIST = Path("LaunchDaemons") / (LABEL + ".plist")


def run(*args):
    subprocess.run(args, check=True)


def verify_startup(payload):
    # Verify the files launchd will see at boot, independently of the
    # installer's one-time bootstrap. Unconditional KeepAlive implies RunAtLoad.
    job = plistlib.loads((payload / "LaunchDaemons" / f"{LABEL}.plist").read_bytes())
    assert job["Label"] == LABEL and job["KeepAlive"] is True
    assert job.get("RunAtLoad", True) is True and not job.get("Disabled")
    assert job.get("UserName", "root") == "root" and "LimitLoadToSessionType" not in job
    assert "Program" not in job and job["ProgramArguments"] == [str("/Library" / HELPER), "run"]
    assert (payload / HELPER).stat().st_mode & 0o100
    for path in (PLIST, HELPER):
        assert not (payload / path).stat().st_mode & 0o022


def build(out, remove):
    action = "Remove" if remove else "Install"
    name = action + " WD25 Awake.pkg"
    identifier = LABEL + "." + action.lower()
    scripts = out / action
    scripts.mkdir()
    shutil.copy2(out / LABEL, scripts / LABEL)
    shutil.copy2(SOURCE / PLIST.name, scripts / PLIST.name)
    shutil.copy2(SOURCE / "hook", scripts / "postinstall")
    args = ["pkgbuild", "--identifier", identifier, "--version", VERSION, "--scripts", scripts]
    if remove:
        (scripts / "remove").touch()
        args += ["--nopayload"]
    else:
        shutil.copy2(SOURCE / "hook", scripts / "preinstall")
        root = out / "root"
        for path in (HELPER, PLIST):
            (root / path).parent.mkdir(parents=True)
            shutil.copy2(scripts / path.name, root / path)
        args += ["--root", root, "--install-location", "/Library", "--ownership", "recommended"]
    run(*args, out / name)
    expanded = out / (action + "-expanded")
    run("pkgutil", "--expand-full", out / name, expanded)
    info = ET.parse(expanded / "PackageInfo").getroot()
    assert info.get("identifier") == identifier and info.get("auth") == "root"
    assert info.get("version") == VERSION
    run("diff", "-qr", scripts, expanded / "Scripts")
    for hook in (["postinstall"] if remove else ["preinstall", "postinstall"]):
        assert info.find("scripts/" + hook) is not None
        path = expanded / "Scripts" / hook
        run("/bin/sh", "-n", path)
        denied = subprocess.run([path, name, "/", "/invalid"], capture_output=True)
        assert denied.returncode == 1 and b"startup volume" in denied.stderr
    if remove:
        assert not (expanded / "Payload").exists()
    else:
        assert info.get("install-location") == "/Library"
        run("diff", "-qr", root, expanded / "Payload")
        verify_startup(expanded / "Payload")
        run("codesign", "--verify", "--strict", expanded / "Payload" / HELPER)
        entries = subprocess.check_output(["lsbom", "-p", "fMu", expanded / "Bom"], text=True).splitlines()
        assert entries and all(line.endswith("\t0") for line in entries)
    return out / name


if __name__ == "__main__":
    directory = Path(sys.argv[1])
    packages = [build(directory, remove) for remove in (False, True)]
    print("Verified WD25 Awake install and removal packages.")
    if sys.argv[2:] == ["--local"]:
        dest = Path(tempfile.mkdtemp(prefix="local-", dir=directory.parent))
        for pkg in packages:
            print(pkg.rename(dest / pkg.name))
