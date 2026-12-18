"""Generate launchd definitions inside the app before code signing."""
import os
from pathlib import Path
import plistlib
import sys


def jobs(uid):
    if uid < 501:
        raise ValueError("Build as the login user who will own the shortcut")
    helper = "local.chordrunner.helper"
    agent = "local.chordrunner.login-agent"
    return {
        f"LaunchDaemons/{helper}.plist": {
            "Label": helper,
            "BundleProgram": "Contents/Helpers/ChordRunnerHelper.app/Contents/MacOS/ChordRunnerHelper",
            "ProgramArguments": ["ChordRunnerHelper", str(uid)],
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


if __name__ == "__main__":
    for name, definition in jobs(os.getuid()).items():
        path = Path(sys.argv[1]) / "Contents/Library" / name
        path.parent.mkdir(exist_ok=True, parents=True)
        path.write_bytes(plistlib.dumps(definition))
