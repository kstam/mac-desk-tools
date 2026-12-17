"""Install or undo WD25 controls in one BetterDisplay profile (macOS)."""

import argparse
import base64
import fcntl
import json
import os
import plistlib
import re
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

DOMAIN = "pro.betterdisplay.BetterDisplay"
HELPER = Path.home() / ".local/bin/wd25-ddc"
STATE = Path.home() / "Library/Application Support/wd25-ddc/betterdisplay"
CUSTOM = "customControlTargetList"
SLIDERS = {
    "hardwareBrightness": "brightness",
    "hardwareContrast": "contrast",
    "hardwareVolume": "volume",
    "sharpness": "sharpness",
}
BUTTONS = {
    "showM4": ("Show WD25", "set input dp"),
    "showM2": ("Show Thunderbolt", "set input thunderbolt"),
    "switchMac": ("Switch Input", "toggle input"),
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def output(*args):
    return subprocess.check_output(args, timeout=15)


def active_edid():
    usb = output("/usr/sbin/ioreg", "-p", "IOUSB", "-w0")
    ports = plistlib.loads(output("/usr/sbin/ioreg", "-arc", "IOPortTransportStateDisplayPort"))
    return dock_edid(usb, ports)


def dock_edid(usb, ports):
    require(
        usb.count(b"Dell Pro Dock WD25@") == 1,
        "Connect this Mac to one Dell Pro Dock WD25 with the Dell on DisplayPort, even for --dry-run.",
    )
    active = [port for port in ports if port.get("Active")]
    require(len(active) == 1, "Expected one active DisplayPort connection.")
    port = active[0]
    # ioreg represents the VMM8431 device ID as a Mac Roman string.
    require(
        port.get("Tunneled") is False
        and port.get("BranchDeviceOUI") == b"\x90\xcc\x24"
        and port.get("BranchDeviceID") == b"SYNA\x841".decode("mac_roman"),
        "The active display is not on the WD25 DisplayPort branch.",
    )
    edid = port.get("EDID", b"")
    require(
        port.get("ProductName") == "DELL U4025QW"
        and len(edid) >= 128
        and edid[:10] == b"\x00" + b"\xff" * 6 + b"\x00\x10\xac"
        and sum(edid[:128]) % 256 == 0,
        "Expected a valid Dell U4025QW EDID.",
    )
    return edid


def records(prefs, key):
    raw = prefs.get(key, "[]")
    require(isinstance(raw, str), f"Unrecognized BetterDisplay format for {key}.")
    rows = json.loads(raw)
    require(
        isinstance(rows, list) and all(isinstance(r, dict) for r in rows),
        f"Unrecognized BetterDisplay format for {key}.",
    )
    return rows


def profile(prefs, edid):
    encoded = base64.b64encode(edid).decode()
    matches = []
    for key in prefs:
        match = re.fullmatch(r"storedIdentifiers(@Display:[0-9]+)", key)
        if not match:
            continue
        ids = records(prefs, key)
        if any(row.get("edidData") == encoded for row in ids):
            require(
                all(row.get("edidData") == encoded for row in ids),
                f"{key} is shared across identities. Separate the profiles first.",
            )
            matches.append(match[1])
    require(
        len(matches) == 1,
        "Expected one matching profile. Open BetterDisplay with the Dell docked first.",
    )
    return matches[0]


def control(prop, target, suffix):
    return f"{prop}@{target}-IntegrationController{suffix}"


def install_plan(prefs, suffix, helper):
    custom = records(prefs, CUSTOM)
    assigned = "userDefinedControls" + suffix
    controls = records(prefs, assigned)
    changes = {}
    reads = {}
    command = shlex.quote(str(helper))

    def put(key, value):
        require(
            key not in prefs or type(prefs[key]) is type(value), f"Unexpected preference type for {key}."
        )
        if not equal(key, prefs.get(key), value):
            changes[key] = value

    for target in [*SLIDERS, *BUTTONS]:
        if target in BUTTONS or target == "sharpness":
            config = (
                {
                    "kind": "command",
                    "levels": ["display"],
                    "icon": "display",
                    "text": BUTTONS[target][0],
                    "tags": [],
                }
                if target in BUTTONS
                else {
                    "kind": "ranged",
                    "levels": ["display", "displayGroup"],
                    "icon": "speedometer",
                    "text": "Sharpness",
                    "tags": [],
                }
            )
            existing = [r for r in custom if r.get("controlTarget") == target]
            if existing:
                saved = existing[0].get("configuration", {})
                require(
                    len(existing) == 1
                    and isinstance(saved, dict)
                    and all(saved.get(k) == config[k] for k in ("kind", "text"))
                    and "display" in saved.get("levels", []),
                    f"Conflicting shared definition for {target}.",
                )
            else:
                custom.append({"configuration": config, "controlTarget": target})

        assignment = {"controllerTypeString": "IntegrationController", "controlTarget": target}
        matches = [r for r in controls if assignment.items() <= r.items()]
        require(len(matches) <= 1, f"Duplicate integration for {target}.")
        if not matches:
            controls.append(assignment)

        settings = {"actionMode": "shellScript", "isUnavailable": False}
        if target in SLIDERS:
            feature = SLIDERS[target]
            settings.update(
                shellScriptAction=f"{command} set {feature} '[*:VALUE:*]'",
                shellScriptActionGet=f"{command} get {feature}",
                allowActionGet=True,
                actionRateLimitTimeInterval=0.6,
                actionSendRedundancyCheckTimeInterval=0.0,
            )
            value_key = control("value", target, suffix)
            if not matches or value_key not in prefs:
                reads[value_key] = feature
        else:
            settings["shellScriptAction"] = f"{command} {BUTTONS[target][1]}"
        for prop, value in settings.items():
            key = control(prop, target, suffix)
            if prop in ("actionMode", "shellScriptAction", "shellScriptActionGet"):
                require(key not in prefs or prefs[key] == value, f"Conflicting action at {key}.")
            put(key, value)

    for key, rows in ((CUSTOM, custom), (assigned, controls)):
        put(key, json.dumps(rows, separators=(",", ":")))
    for flag in ("allowDDC", "allowCombinedBrightness", "allowSoftwareAdjustments"):
        put(flag + suffix, False)
    put("allowIntegration" + suffix, True)
    return changes, reads


def equal(key, a, b):
    if a is None or b is None:
        return a is b
    if key == CUSTOM or key.startswith("userDefinedControls@"):
        return json.loads(a) == json.loads(b)
    if type(a) is float and type(b) is float:
        return abs(a - b) < 1e-6  # defaults stores floats at single precision
    return type(a) is type(b) and a == b


def preferences(domain):
    return plistlib.loads(output("/usr/bin/defaults", "export", domain, "-"))


def check_closed():
    status = subprocess.run(
        ["/usr/bin/pgrep", "-x", "BetterDisplay"], stdout=subprocess.DEVNULL, check=False
    ).returncode
    require(status == 1, "Quit BetterDisplay and run again before applying changes.")


def read_level(feature):
    level = output(str(HELPER), "get", feature).strip()
    require(level.isdigit() and int(level) <= 100, f"Invalid {feature} reading.")
    return int(level) / 100


def write_key(domain, key, value):
    if value is None:
        output("/usr/bin/defaults", "delete", domain, key)
    else:
        kind = {str: "-string", bool: "-bool", float: "-float", int: "-int"}[type(value)]
        output("/usr/bin/defaults", "write", domain, key, kind, str(value))


def commit(domain, before, patch, new_receipt):
    # Only touch the keys in the plan, including during error recovery.
    written = []
    try:
        for key, value in patch.items():
            write_key(domain, key, value)
            written.append(key)
        after = preferences(domain)
        for key, value in patch.items():
            require(equal(key, after.get(key), value), f"Verification failed for {key}.")
    except (Exception, KeyboardInterrupt):
        for key in reversed(written):
            write_key(domain, key, before.get(key))
        restored = preferences(domain)
        require(
            all(equal(k, restored.get(k), before.get(k)) for k in patch),
            "Rollback incomplete. Keep BetterDisplay closed and review the backup.",
        )
        if new_receipt:
            new_receipt.unlink()
        raise


def undo_plan(prefs, receipt):
    require(
        profile(prefs, receipt["edid"]) == receipt["profile"],
        "BetterDisplay's saved display identity has changed. Review the backup.",
    )
    previous, installed = receipt["previous"], receipt["installed"]
    patch = {}
    for key, value in installed.items():
        current, old = prefs.get(key), previous.get(key)
        if equal(key, current, old):
            continue
        # The app updates slider positions during normal use.
        require(
            key.startswith("value@") or equal(key, current, value),
            f"{key} changed after installation. Review the backup before uninstalling.",
        )
        patch[key] = old
    if CUSTOM in patch:
        added = {r.get("controlTarget") for r in records(installed, CUSTOM)}
        added -= {r.get("controlTarget") for r in records(previous, CUSTOM)}
        for key in prefs:
            if (
                key.startswith("userDefinedControls@")
                and key != "userDefinedControls" + receipt["profile"]
            ):
                require(
                    not any(r.get("controlTarget") in added for r in records(prefs, key)),
                    "Another display now uses a shared definition. Keep it installed.",
                )
    return patch


def setup(apply, uninstall, domain=DOMAIN, state=STATE):
    receipt = state / "installed.plist"
    before = preferences(domain)
    reads = {}
    if uninstall:
        if not receipt.exists():
            print("No managed installation. Existing manual controls will be left alone.")
            return
        saved = plistlib.loads(receipt.read_bytes())
        suffix = saved["profile"]
        patch = undo_plan(before, saved)
        print(f"Undo setup on {suffix}.")
    else:
        version = output(str(HELPER), "--version").decode().strip()
        match = re.fullmatch(r"wd25-ddc (\d+)\.(\d+)\.(\d+)", version)
        require(
            match and tuple(map(int, match.groups())) >= (0, 2, 1), "Install wd25-ddc 0.2.1 or newer."
        )
        edid = active_edid()
        suffix = profile(before, edid)
        print(
            f"Dell Pro Dock WD25 → DELL U4025QW (DEL{int.from_bytes(edid[10:12], 'little'):04X}), "
            f"BetterDisplay {suffix}, {version}"
        )
        patch, reads = install_plan(before, suffix, HELPER)
        print(
            "Controls: brightness, contrast, volume, sharpness, Show WD25, Show Thunderbolt, Switch Input."
        )
        if (patch or reads) and receipt.exists():
            raise ValueError(
                "An installation is already managed. Review or uninstall it before applying a new setup."
            )

    for key in sorted(patch):
        detail = f" = {patch[key]}" if isinstance(patch[key], bool) else ""
        print("  Restore" if uninstall else "  Set", key + detail)
    if reads:
        print("  Initialize from hardware on apply:", ", ".join(reads.values()))
    print(f"{len(patch) + len(reads)} preference change(s).")
    if not apply or (not uninstall and not patch and not reads):
        return

    check_closed()
    for key, feature in reads.items():
        patch[key] = read_level(feature)
    if not uninstall:
        require(active_edid() == edid, "Display changed during setup.")
    check_closed()
    require(preferences(domain) == before, "Preferences changed during setup. Run again.")
    backup = Path(tempfile.mkdtemp(prefix="backup-", dir=state)) / "before.plist"
    backup.write_bytes(plistlib.dumps(before, fmt=plistlib.FMT_BINARY))
    print(f"Backup: {backup}", flush=True)
    if not uninstall:
        saved = {
            "profile": suffix,
            "edid": edid,
            "previous": {k: before[k] for k in patch if k in before},
            "installed": patch,
        }
        pending = backup.parent / "changes.plist"
        pending.write_bytes(plistlib.dumps(saved))
        os.link(pending, receipt)
    commit(domain, before, patch, None if uninstall else receipt)
    if uninstall:
        receipt.unlink()
    print("Verified. Reopen BetterDisplay.")


def main():
    parser = argparse.ArgumentParser(
        prog="setup-betterdisplay.sh",
        description=__doc__,
        epilog="For installation, both --dry-run and --apply require this Mac to be connected "
        "to the WD25 with the Dell on DisplayPort. Open BetterDisplay once while docked "
        "to save the profile. Uninstall works while undocked.",
    )
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="Preview only (default)")
    mode.add_argument(
        "--apply", action="store_true", help="Back up and write changes with BetterDisplay closed"
    )
    parser.add_argument(
        "--uninstall", action="store_true", help="Undo managed changes (preview unless --apply)"
    )
    args = parser.parse_args()
    if not args.apply:
        print("Dry run. No writes or hardware commands.")
        setup(False, args.uninstall)
        return
    os.umask(0o077)
    STATE.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (STATE / "setup.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        setup(True, args.uninstall)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as exc:
        sys.exit(f"Setup stopped: {exc}")
