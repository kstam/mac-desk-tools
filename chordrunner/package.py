"""Generate launchd definitions inside the app before code signing."""
from pathlib import Path
import plistlib
import sys


def jobs():
    helper = "local.chordrunner.helper"
    agent = "local.chordrunner.login-agent"
    return {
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


if __name__ == "__main__":
    for name, definition in jobs().items():
        path = Path(sys.argv[1]) / "Contents/Library" / name
        path.parent.mkdir(exist_ok=True, parents=True)
        path.write_bytes(plistlib.dumps(definition))
