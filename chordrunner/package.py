"""Generate launchd definitions inside the app before code signing."""
from pathlib import Path
import plistlib
import re
import subprocess
import sys


def cdhash(executable):
    report = subprocess.check_output(["/usr/bin/codesign", "-dvvv", executable],
                                     stderr=subprocess.STDOUT, text=True)
    match = re.search(r"^CDHash=([0-9a-f]{40})$", report, re.M)
    if not match:
        raise SystemExit(f"Cannot read signed service identity for {executable.name}.")
    return match.group(1)


def jobs(app):
    helper = "local.chordrunner.helper"
    agent = "local.chordrunner.login-agent"
    hyper = "local.chordrunner.hyper"
    definitions = {
        f"LaunchAgents/{hyper}.plist": {
            "Label": hyper,
            "BundleProgram": "Contents/Helpers/ChordRunnerHyperKey.app/Contents/MacOS/ChordRunnerHyperKey",
            "KeepAlive": True,
            "ThrottleInterval": 10,
            "LimitLoadToSessionType": "Aqua",
        },
        f"LaunchDaemons/{helper}.plist": {
            "Label": helper,
            "BundleProgram": "Contents/Helpers/ChordRunnerHelper.app/Contents/MacOS/ChordRunnerHelper",
            "MachServices": {helper: True},
        },
        f"LaunchAgents/{agent}.plist": {
            "Label": agent,
            "BundleProgram": "Contents/Helpers/ChordRunnerAgent",
            "KeepAlive": True,
            "ThrottleInterval": 10,
            "LimitLoadToSessionType": "Aqua",
        },
    }
    # BTM saw identical plist checksums across changes to the signed code.
    # Make the job configuration change with its executable, keeping the
    # service labels and permissions stable. This is metadata, never trust.
    for definition in definitions.values():
        digest = cdhash(app / definition["BundleProgram"])
        definition["EnvironmentVariables"] = {"CHORDRUNNER_SERVICE_CDHASH": digest}
    return definitions


if __name__ == "__main__":
    app = Path(sys.argv[1])
    for name, definition in jobs(app).items():
        path = app / "Contents/Library" / name
        path.parent.mkdir(exist_ok=True, parents=True)
        path.write_bytes(plistlib.dumps(definition))
