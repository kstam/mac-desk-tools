"""Build and verify macOS Installer payloads. Development checks use a temporary directory."""
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
APP = BUILD / "ChordRunner.app"
POLICY = BUILD / "InstallerPolicy"
RESOURCES = ROOT / "installer"
INSTALL = "Install ChordRunner.pkg"
REMOVE = "Remove ChordRunner.pkg"
REMOVE_TITLE = "ChordRunner Uninstaller — “Install” removes the app"
REMOVE_PAGES = RESOURCES / "removal"


def output(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.STDOUT)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify_signers():
    team = None
    for item in (APP, APP / "Contents/Helpers/ChordRunnerHyperKey.app", APP / "Contents/Helpers/ChordRunnerHelper.app",
                 APP / "Contents/Helpers/ChordRunnerAgent", POLICY):
        lines = output("/usr/bin/codesign", "-dvv", item).splitlines()
        require(any(line.startswith("Authority=Developer ID Application:") for line in lines),
                "Release builds require a Developer ID Application signature on every executable.")
        subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "-R=anchor apple generic", item], check=True)
        value = next((line.split("=", 1)[1] for line in lines if line.startswith("TeamIdentifier=")), None)
        require(value and value != "not set" and (team is None or value == team), "Signing team mismatch.")
        team = value
    return team


def preflight_script():
    # Installer JS can read property lists but not the plain-text protected
    # receipt. Compare the nested signing requirements as an early warning.
    contents = APP / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    files = plistlib.loads((contents / "_CodeSignature/CodeResources").read_bytes())["files2"]
    requirements = {name: files[name]["requirement"]
                    for name in ("Helpers/ChordRunnerAgent", "Helpers/ChordRunnerHelper.app")}
    candidate = dict(build=int(info["CFBundleVersion"]), requirements=requirements)
    return "var candidate = " + json.dumps(candidate) + ";\n" + (RESOURCES / "preflight.js").read_text()


def wrap_package(component, pkg, signing):
    distribution = component.parent / "Distribution"
    subprocess.run(["/usr/bin/productbuild", "--synthesize", "--package", component, distribution], check=True)
    document = ET.parse(distribution)
    root = document.getroot()
    root.find("options").set("hostArchitectures", os.uname().machine)
    ET.SubElement(root, "domains", enable_anywhere="false", enable_currentUserHome="false",
                  enable_localSystem="true")
    args = ["/usr/bin/productbuild", "--distribution", distribution, "--package-path", component.parent]
    if pkg.name == INSTALL:
        # A component's preinstall stderr only reaches the Installer log.
        root.find("options").set("require-scripts", "true")
        ET.SubElement(root, "title").text = "ChordRunner"
        ET.SubElement(root, "script").text = preflight_script()
        ET.SubElement(root, "installation-check", script="checkChordRunner()")
    else:
        # macOS labels the authorization button "Install" even for removal.
        ET.SubElement(root, "title").text = REMOVE_TITLE
        for page in ("welcome", "conclusion"):
            ET.SubElement(root, page, file=page + ".rtf", **{"mime-type": "text/rtf"})
        args.extend(["--resources", REMOVE_PAGES])
    document.write(distribution, encoding="utf-8", xml_declaration=True)
    if signing:
        args.extend(["--sign", signing, "--timestamp"])
    subprocess.run([*args, pkg], check=True)


def verify_package(pkg, destination, scripts, identifier, version, team):
    if team:
        report = output("/usr/sbin/pkgutil", "--check-signature", pkg)
        require(any("1. Developer ID Installer:" in line and f"({team})" in line for line in report.splitlines()),
                "A matching Developer ID Installer signature is required.")
    subprocess.run(["/usr/sbin/pkgutil", "--expand-full", pkg, destination], check=True)
    distribution = ET.parse(destination / "Distribution")
    if pkg.name == INSTALL:
        require(distribution.find("installation-check").get("script") == "checkChordRunner()"
                and distribution.findtext("script").strip() == preflight_script().strip(),
                "Missing installation recovery check.")
        destination = destination / "ChordRunner.pkg"
        require((destination / "Scripts" / REMOVE).read_bytes() == (pkg.parent / REMOVE).read_bytes(),
                "The install package must include the matching uninstaller.")
    else:
        require(distribution.findtext("title") == REMOVE_TITLE, "Missing removal title.")
        for page in ("welcome", "conclusion"):
            filename = page + ".rtf"
            require(distribution.find(page).get("file") == filename
                    and (destination / "Resources" / filename).read_bytes() == (REMOVE_PAGES / filename).read_bytes(),
                    f"Missing removal {page} page.")
        destination = destination / "Uninstall.pkg"
    info = ET.parse(destination / "PackageInfo").getroot()
    require(info.get("identifier") == identifier and info.get("version") == version, "Wrong package metadata.")
    subprocess.run(["/usr/bin/diff", "-qr", scripts, destination / "Scripts"], check=True)
    hooks = ["preinstall", "postinstall"] if pkg.name == INSTALL else ["postinstall"]
    require(info.get("auth") == "root", "Installer must require administrator approval.")
    for hook in hooks:
        require(info.find(f"scripts/{hook}") is not None, f"Missing {hook} hook.")
        # Exercise the extracted hook without privileges or a valid target.
        denied = subprocess.run([destination / "Scripts" / hook, pkg, "/Applications", "/invalid-target"],
                                text=True, capture_output=True)
        require(denied.returncode == 1 and "startup volume" in denied.stderr, "Unsafe or broken installer hook.")
    payload = destination / "Payload"
    if pkg.name == INSTALL:
        require(info.get("install-location") == "/Applications" and info.find("relocate/bundle") is None
                and info.get("relocatable") == "false" and info.find("upgrade-bundle/bundle") is not None,
                "Installer must target /Applications without relocation.")
        require([p.name for p in payload.iterdir()] == [APP.name], "Unexpected installer payload.")
        subprocess.run(["/usr/bin/diff", "-qr", APP, payload / APP.name], check=True)
        subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", payload / APP.name], check=True)
        entries = output("/usr/bin/lsbom", "-p", "fMu", destination / "Bom").splitlines()
        require(entries and all(line.endswith("\t0") for line in entries), "Payload must belong to root.")
    else:
        require(not payload.exists(), "Removal package must not contain an app.")


def build_packages(destination, signing=None, local=False):
    team = verify_signers() if signing else None
    with (APP / "Contents/Info.plist").open("rb") as file:
        version = plistlib.load(file)["CFBundleVersion"]
    receipt = output(POLICY, "receipt", APP)
    with tempfile.TemporaryDirectory() as tmp:
        temp = Path(tmp)
        payload = temp / "payload"
        payload.mkdir()
        shutil.copytree(APP, payload / APP.name)
        # Build removal first so the install package can retain the exact
        # verified (and, for releases, signed) companion on the destination.
        for name, suffix, hooks in [(REMOVE, "remove", ["remove"]),
                                    (INSTALL, "install", ["preinstall", "postinstall"])]:
            scripts = temp / suffix
            scripts.mkdir()
            for hook in hooks:
                shutil.copy2(RESOURCES / hook, scripts / ("postinstall" if hook == "remove" else hook))
            if name == INSTALL:
                shutil.copy2(destination / REMOVE, scripts / REMOVE)
            shutil.copy2(POLICY, scripts / POLICY.name)
            (scripts / "receipt").write_text(receipt)
            identifier = "local.chordrunner." + suffix
            args = ["/usr/bin/pkgbuild", "--identifier", identifier, "--version", version, "--scripts", scripts]
            if name == INSTALL:
                args.extend(["--root", payload, "--install-location", "/Applications", "--ownership", "recommended",
                             "--component-plist", RESOURCES / "components.plist"])
            else:
                args.append("--nopayload")
            if signing:
                args.extend(["--sign", signing, "--timestamp"])
            pkg = destination / name
            component = temp / ("ChordRunner.pkg" if name == INSTALL else "Uninstall.pkg")
            subprocess.run([*args, component], check=True)
            wrap_package(component, pkg, signing)
            verify_package(pkg, temp / (suffix + "-expanded"), scripts, identifier, version, team)
        if local:
            # Check the exact receipt on the build Mac without opening Installer.
            # A mismatch still leaves a verified package pair for migration.
            policy = temp / "install-expanded" / "ChordRunner.pkg" / "Scripts" / POLICY.name
            result = subprocess.run([policy, "preflight"], capture_output=True, text=True)
            if result.returncode:
                print("Local installation check stopped. " + result.stderr.strip(), file=sys.stderr)
            elif result.stdout:
                print(result.stdout.strip())
    print("Verified ChordRunner installer and removal packages")


def main():
    if sys.argv[1:] in (["--check"], ["--check", "--local-test"]):
        with tempfile.TemporaryDirectory(dir=BUILD) as tmp:
            checked = Path(tmp)
            build_packages(checked, local=sys.argv[-1] == "--local-test")
            if sys.argv[-1] == "--local-test":
                # Keep the verified pair together. Never overwrite an earlier
                # build's matching removal package or the signed release files.
                destination = Path(tempfile.mkdtemp(prefix="local-test-", dir=BUILD))
                for name in (INSTALL, REMOVE):
                    (checked / name).rename(destination / name)
                print(f"Unsigned local test packages only. Do not distribute.\n{destination}")
    elif len(sys.argv) == 3 and sys.argv[1] == "--release":
        identity = os.environ.get("CHORDRUNNER_INSTALLER_IDENTITY")
        require(identity and identity != "-", "Set CHORDRUNNER_INSTALLER_IDENTITY.")
        build_packages(Path(sys.argv[2]), identity)
    else:
        sys.exit("Expected --check [--local-test] or --release DESTINATION.")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        if error.output:
            print(error.output.strip(), file=sys.stderr)
        sys.exit(f"Package verification stopped. {Path(error.cmd[0]).name} failed (exit {error.returncode}).")
    except OSError as error:
        sys.exit(f"Packaging stopped. {error}")
