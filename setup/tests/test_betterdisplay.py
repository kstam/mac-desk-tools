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

import betterdisplay as bd

SUFFIX = "@Display:63"
IDS = "storedIdentifiers" + SUFFIX
ASSIGNED = "userDefinedControls" + SUFFIX
TB = "@Display:2"
DIM = "dimBrightnessOnLock"
OFF = "ddcBacklightOffWhenLockNonMain"


def edid(model):
    block = bytearray(128)
    block[:12] = bytes.fromhex("00ffffffffffff0010ac") + model.to_bytes(2, "little")
    block[-1] = -sum(block) % 256
    return bytes(block)


DOCK = edid(0x4310)
DIRECT = edid(0x4308)
TB_PORT = {"Active": True, "Tunneled": True, "ProductName": "DELL U4025QW", "EDID": DIRECT}


def identifiers(*blocks):
    return json.dumps([{"edidData": base64.b64encode(b).decode()} for b in blocks])


def initial():
    return {
        IDS: identifiers(DOCK),
        "storedIdentifiers@Display:2": identifiers(DIRECT),
        "allowDDC@Display:2": True,
        DIM + TB: True,
        OFF + TB: True,
        "dimBrightnessOnLockTo" + TB: 10,
        DIM + SUFFIX: True,
        OFF + SUFFIX: True,
        "dimBrightnessOnLockSkipWhenMain" + SUFFIX: True,
        "allowDDC" + SUFFIX: True,
        "allowSoftwareAdjustments" + SUFFIX: True,
        ASSIGNED: '[{"controlTarget":"other","controllerTypeString":"IntegrationController"}]',
        bd.CUSTOM: '[{"controlTarget":"other","configuration":{"text":"Unrelated"}}]',
        "unrelated": b"preserve",
    }


class SelectionTests(unittest.TestCase):
    def test_thunderbolt_cli_defaults_to_preview_and_checks_the_cable(self):
        responses = {
            ("/usr/bin/defaults", "export", bd.DOMAIN, "-"): plistlib.dumps(initial()),
            ("/usr/sbin/ioreg", "-arc", "IOPortTransportStateDisplayPort"): plistlib.dumps([TB_PORT]),
            ("/usr/sbin/system_profiler", "SPThunderboltDataType"): b"Device Name: U4025QW",
        }
        with tempfile.TemporaryDirectory() as tmp, contextlib.ExitStack() as stack:
            # main normally uses default arguments bound to the real preferences and state.
            setup = bd.setup
            stack.enter_context(patch.object(
                bd, "setup", side_effect=lambda *a, **kw: setup(*a, state=Path(tmp), **kw)
            ))
            stack.enter_context(patch.object(bd, "output", side_effect=lambda *args: responses[args]))
            stack.enter_context(patch.object(sys, "argv", ["betterdisplay.sh", "--thunderbolt"]))
            log = stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
            bd.main()
            self.assertIn("Dry run", log.getvalue())
            self.assertIn(DIM + TB + " = False", log.getvalue())
            self.assertNotIn(DIM + SUFFIX, log.getvalue())
            self.assertFalse(list(Path(tmp).iterdir()))
            responses[("/usr/sbin/system_profiler", "SPThunderboltDataType")] = b""
            with self.assertRaisesRegex(ValueError, "direct Thunderbolt"):
                bd.main()

    def test_direct_transport(self):
        devices = b"Device Name: DELL U4025QW"
        self.assertEqual(bd.thunderbolt_edid(devices, [TB_PORT, {"Active": False}]), DIRECT)
        for bus, ports in [
            (b"Device Name: U4025QWX", [TB_PORT]),
            (b"", [TB_PORT]),
            (devices, []),
            (devices, [TB_PORT, TB_PORT]),
            (devices, [dict(TB_PORT, Tunneled=False)]),
            (devices, [dict(TB_PORT, Tunneled=None)]),
            (devices, [dict(TB_PORT, ProductName="other")]),
            (devices, [dict(TB_PORT, EDID=DIRECT[:-1] + b"\0")]),
        ]:
            with self.subTest(bus=bus, ports=ports), self.assertRaises(ValueError):
                bd.thunderbolt_edid(bus, ports)

    def test_lock_plan_leaves_defaults_and_manual_preferences_alone(self):
        self.assertEqual(bd.lock_plan({DIM + TB: False}, TB), {})
        self.assertEqual(bd.lock_plan(initial(), TB), {DIM + TB: False, OFF + TB: False})
        for flag in (DIM, OFF):
            with self.assertRaisesRegex(ValueError, "Unexpected preference type"):
                bd.lock_plan({flag + TB: 1}, TB)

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
        self.detect = stack.enter_context(
            patch.object(bd, "active_edid", side_effect=lambda thunderbolt: DIRECT if thunderbolt else DOCK)
        )
        self.closed = stack.enter_context(patch.object(bd, "check_closed"))
        stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
        subprocess.run(
            ["/usr/bin/defaults", "import", self.domain, "-"],
            input=plistlib.dumps(initial()),
            check=True,
        )

    def setup_controls(self, apply=True, uninstall=False, thunderbolt=False):
        bd.setup(apply, uninstall, self.domain, self.state, thunderbolt=thunderbolt)

    def test_direct_preview_install_repeat_undo_without_helper(self):
        self.helper.unlink()
        self.setup_controls(False, thunderbolt=True)
        self.closed.assert_not_called()
        self.assertFalse(list(self.state.iterdir()))
        self.assertEqual(bd.preferences(self.domain), initial())
        self.setup_controls(thunderbolt=True)
        self.setup_controls(thunderbolt=True)
        expected = {**initial(), DIM + TB: False, OFF + TB: False}
        self.assertEqual(bd.preferences(self.domain), expected)
        self.assertEqual(len(list(self.state.glob("backup-*"))), 1)
        self.assertFalse((self.state / "installed.plist").exists())
        self.detect.side_effect = AssertionError("Undo must work disconnected")
        self.setup_controls(False, True, thunderbolt=True)
        self.assertEqual(bd.preferences(self.domain), expected)
        self.setup_controls(True, True, thunderbolt=True)
        self.assertEqual(bd.preferences(self.domain), initial())
        self.assertFalse((self.state / "thunderbolt.plist").exists())

    def test_direct_rechecks_app_and_connection(self):
        self.closed.side_effect = ValueError("running")
        with self.assertRaisesRegex(ValueError, "running"):
            self.setup_controls(thunderbolt=True)
        self.closed.side_effect = None
        self.detect.side_effect = [DIRECT, DOCK]
        with self.assertRaisesRegex(ValueError, "Display changed"):
            self.setup_controls(thunderbolt=True)
        self.assertEqual(bd.preferences(self.domain), initial())
        self.assertFalse(list(self.state.iterdir()))

    def test_direct_preserves_disabled_ddc_and_user_edits(self):
        bd.write_key(self.domain, "allowDDC" + TB, False)
        with contextlib.redirect_stdout(io.StringIO()) as log:
            self.setup_controls(thunderbolt=True)
        self.assertIn("native DDC is disabled", log.getvalue())
        self.assertFalse(bd.preferences(self.domain)["allowDDC" + TB])
        bd.write_key(self.domain, DIM + TB, True)
        with self.assertRaisesRegex(ValueError, "already managed"):
            self.setup_controls(thunderbolt=True)
        bd.write_key(self.domain, OFF + TB, None)
        with self.assertRaisesRegex(ValueError, "changed after installation"):
            self.setup_controls(True, True, thunderbolt=True)
        self.assertNotIn(OFF + TB, bd.preferences(self.domain))

    def test_independent_receipts_on_same_mac(self):
        self.setup_controls()
        self.setup_controls(thunderbolt=True)
        self.setup_controls(True, True)
        self.assertEqual(bd.preferences(self.domain), {**initial(), DIM + TB: False, OFF + TB: False})
        self.setup_controls(True, True, thunderbolt=True)
        self.assertEqual(bd.preferences(self.domain), initial())

    def test_refuse_same_managed_profile_across_cables(self):
        self.setup_controls()
        managed = bd.preferences(self.domain)
        self.detect.side_effect = [DOCK]
        with self.assertRaisesRegex(ValueError, "other connection"):
            self.setup_controls(thunderbolt=True)
        self.assertEqual(bd.preferences(self.domain), managed)
        self.assertFalse((self.state / "thunderbolt.plist").exists())

    def test_upgrade_old_installation_rolls_back_and_preserves_original_undo(self):
        # Simulate the original installer, which did not manage lock settings.
        with patch.object(bd, "lock_plan", return_value={}):
            self.setup_controls()
        receipt = self.state / "installed.plist"
        original = receipt.read_bytes()
        before = bd.preferences(self.domain)
        write = bd.write_key

        def fail(domain, key, value):
            if key == OFF + SUFFIX:
                raise OSError("simulated failure")
            write(domain, key, value)

        with patch.object(bd, "write_key", side_effect=fail), self.assertRaisesRegex(OSError, "simulated"):
            self.setup_controls()
        self.assertEqual(receipt.read_bytes(), original)
        self.assertEqual(bd.preferences(self.domain), before)
        with patch.object(bd, "read_level", side_effect=AssertionError):
            self.setup_controls()
        self.assertEqual(bd.preferences(self.domain), {**before, DIM + SUFFIX: False, OFF + SUFFIX: False})
        self.setup_controls(True, True)
        self.assertEqual(bd.preferences(self.domain), initial())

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
        for key in (DIM, OFF):
            self.assertFalse(saved[key + SUFFIX])
            self.assertTrue(saved[key + TB])
        self.assertTrue(saved["dimBrightnessOnLockSkipWhenMain" + SUFFIX])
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
