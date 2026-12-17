"""Run with /usr/bin/python3 -B -m unittest discover -s tests on macOS."""

import base64
import contextlib
import io
import json
import plistlib
import shlex
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts import setup_betterdisplay as bd

SUFFIX = "@Display:63"
IDS = "storedIdentifiers" + SUFFIX
ASSIGNED = "userDefinedControls" + SUFFIX


def edid(model):
    block = bytearray(128)
    block[:12] = bytes.fromhex("00ffffffffffff0010ac") + model.to_bytes(2, "little")
    block[-1] = -sum(block) % 256
    return bytes(block)


DOCK = edid(0x4310)
DIRECT = edid(0x4308)


def identifiers(*blocks):
    return json.dumps([{"edidData": base64.b64encode(b).decode()} for b in blocks])


def initial():
    return {
        IDS: identifiers(DOCK),
        "storedIdentifiers@Display:2": identifiers(DIRECT),
        "allowDDC@Display:2": True,
        "allowDDC" + SUFFIX: True,
        "allowSoftwareAdjustments" + SUFFIX: True,
        ASSIGNED: '[{"controlTarget":"other","controllerTypeString":"IntegrationController"}]',
        bd.CUSTOM: '[{"controlTarget":"other","configuration":{"text":"Unrelated"}}]',
        "unrelated": b"preserve",
    }


class SelectionTests(unittest.TestCase):
    def test_transport(self):
        usb = b"Dell Pro Dock WD25@00150000"
        port = {
            "Active": True,
            "BranchDeviceID": "SYNAÑ1",
            "BranchDeviceOUI": b"\x90\xcc$",
            "ProductName": "DELL U4025QW",
            "EDID": DOCK,
            "Tunneled": False,
        }
        self.assertEqual(bd.dock_edid(usb, [port, {"Active": False}]), DOCK)
        for bus, ports in [
            (b"", [port]),
            (usb, []),
            (usb, [port, port]),
            (usb, [dict(port, Tunneled=True)]),
            (usb, [dict(port, BranchDeviceID="other")]),
            (usb, [dict(port, EDID=DOCK[:-1] + b"\0")]),
            (usb, [dict(port, ProductName="other")]),
        ]:
            with self.assertRaises(ValueError):
                bd.dock_edid(bus, ports)

    def test_exact_profile_only(self):
        self.assertEqual(bd.profile(initial(), DOCK), SUFFIX)
        for prefs in [
            {},
            {**initial(), IDS: identifiers(DOCK, DIRECT)},
            {**initial(), "storedIdentifiers@Display:5": identifiers(DOCK)},
        ]:
            with self.assertRaises(ValueError):
                bd.profile(prefs, DOCK)

    def test_conflicts(self):
        for key, value in [
            (bd.CUSTOM, '[{"controlTarget":"showM4","configuration":{"text":"Mine"}}]'),
            (ASSIGNED, "{}"),
            (bd.control("shellScriptAction", "switchMac", SUFFIX), "mine"),
        ]:
            with self.assertRaises(ValueError):
                bd.install_plan({**initial(), key: value}, SUFFIX, bd.HELPER)


@unittest.skipUnless(sys.platform == "darwin", "Uses macOS defaults against a temporary plist")
class InstallTests(unittest.TestCase):
    def setUp(self):
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        root = Path(stack.enter_context(tempfile.TemporaryDirectory()))
        self.domain = str(root / "TestDomain")
        self.state = root / "state"
        self.state.mkdir()
        self.helper = root / "test helper's wd25-ddc"
        self.helper.write_text("""#!/bin/sh
case "$*" in
  --version) echo wd25-ddc 0.2.3 ;;
  'get brightness'|'get contrast'|'get volume'|'get sharpness') echo 75 ;;
  *) exit 99 ;;
esac
""")
        self.helper.chmod(0o700)
        stack.enter_context(patch.object(bd, "HELPER", self.helper))
        stack.enter_context(patch.object(bd, "active_edid", return_value=DOCK))
        self.closed = stack.enter_context(patch.object(bd, "check_closed"))
        stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
        subprocess.run(
            ["/usr/bin/defaults", "import", self.domain, "-"],
            input=plistlib.dumps(initial()),
            check=True,
        )

    def setup_controls(self, apply=True, uninstall=False):
        bd.setup(apply, uninstall, self.domain, self.state)

    def test_preview_install_repeat_undo(self):
        with patch.object(bd, "read_level", side_effect=AssertionError):
            self.setup_controls(False)
        self.closed.assert_not_called()
        self.assertEqual(bd.preferences(self.domain), initial())
        self.assertFalse(list(self.state.iterdir()))
        self.setup_controls()
        (backup,) = self.state.glob("backup-*/before.plist")
        self.assertEqual(plistlib.loads(backup.read_bytes()), initial())
        saved = bd.preferences(self.domain)
        self.assertFalse(saved["allowDDC" + SUFFIX])
        self.assertTrue(saved["allowIntegration" + SUFFIX])
        self.assertTrue(saved["allowDDC@Display:2"])
        self.assertEqual(len(bd.records(saved, ASSIGNED)), 8)
        self.assertEqual(len(bd.records(saved, bd.CUSTOM)), 5)
        for target, feature in bd.SLIDERS.items():
            self.assertEqual(saved[bd.control("value", target, SUFFIX)], 0.75)
            action = saved[bd.control("shellScriptAction", target, SUFFIX)]
            self.assertEqual(shlex.split(action), [str(self.helper), "set", feature, "[*:VALUE:*]"])
        for target, (_, command) in bd.BUTTONS.items():
            action = saved[bd.control("shellScriptAction", target, SUFFIX)]
            self.assertEqual(shlex.split(action), [str(self.helper), *command.split()])
        self.setup_controls()
        self.setup_controls(False, True)
        self.assertEqual(len(list(self.state.glob("backup-*"))), 1)
        self.assertEqual(bd.preferences(self.domain), saved)
        bd.write_key(self.domain, "newSetting", "keep")
        bd.write_key(self.domain, bd.control("value", "sharpness", SUFFIX), 0.3)
        self.setup_controls(True, True)
        self.assertEqual(bd.preferences(self.domain), {**initial(), "newSetting": "keep"})
        self.assertFalse((self.state / "installed.plist").exists())

    def test_closed_required_and_read_failure(self):
        self.closed.side_effect = ValueError("running")
        with self.assertRaisesRegex(ValueError, "running"):
            self.setup_controls()
        self.closed.side_effect = None
        failure = patch.object(bd, "read_level", side_effect=ValueError("read failed"))
        with failure, self.assertRaisesRegex(ValueError, "read failed"):
            self.setup_controls()
        self.assertEqual(bd.preferences(self.domain), initial())
        self.assertFalse(list(self.state.iterdir()))

    def test_write_failure_reverts(self):
        write = bd.write_key

        def fail(domain, key, value):
            if key == ASSIGNED:
                raise OSError("simulated write failure")
            write(domain, key, value)

        failure = patch.object(bd, "write_key", side_effect=fail)
        with failure, self.assertRaisesRegex(OSError, "simulated"):
            self.setup_controls()
        self.assertEqual(bd.preferences(self.domain), initial())
        self.assertFalse((self.state / "installed.plist").exists())

    def test_reject_reused_profile_or_shared_definition_on_undo(self):
        self.setup_controls()
        bd.write_key(self.domain, IDS, identifiers(DIRECT))
        with self.assertRaisesRegex(ValueError, "matching profile"):
            self.setup_controls(True, True)
        bd.write_key(self.domain, IDS, identifiers(DOCK))
        bd.write_key(self.domain, "userDefinedControls@Display:2", '[{"controlTarget":"switchMac"}]')
        with self.assertRaisesRegex(ValueError, "Another display"):
            self.setup_controls(True, True)

    def test_unmanaged_controls_are_not_adopted(self):
        self.setup_controls()
        (self.state / "installed.plist").unlink()
        manual = bd.preferences(self.domain)
        self.setup_controls()
        self.setup_controls(True, True)
        self.assertEqual(bd.preferences(self.domain), manual)
        self.assertFalse((self.state / "installed.plist").exists())

    def test_connection_change_aborts_install(self):
        changed = patch.object(bd, "active_edid", side_effect=[DOCK, DIRECT])
        with changed, self.assertRaisesRegex(ValueError, "Display changed"):
            self.setup_controls()
        self.assertEqual(bd.preferences(self.domain), initial())
        self.assertFalse(list(self.state.iterdir()))

    def test_changed_control_blocks_undo(self):
        self.setup_controls()
        bd.write_key(self.domain, bd.control("shellScriptAction", "showM4", SUFFIX), "edited")
        edited = bd.preferences(self.domain)
        with self.assertRaisesRegex(ValueError, "changed after installation"):
            self.setup_controls(True, True)
        self.assertEqual(bd.preferences(self.domain), edited)
