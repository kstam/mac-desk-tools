"""Exercise setup in disposable home directories without starting Karabiner."""

import contextlib
import io
import json
import os
import subprocess
import tempfile
import unittest
from copy import deepcopy
from pathlib import Path
from unittest.mock import patch

from scripts import setup_karabiner as ke


class KarabinerSetupTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="Karabiner test ")
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.config = self.home / ".config/karabiner/karabiner.json"
        self.config.parent.mkdir(parents=True)
        self.script = self.home / ".local/bin/switch-dell-input"
        self.backups = self.home / "Library/Application Support/wd25-ddc/karabiner"
        self.profile = {
            "name": "Work",
            "selected": True,
            "virtual_hid_keyboard": {"keyboard_type_v2": "iso"},
        }
        self.data = {
            "global": {"show_in_menu_bar": False},
            "profiles": [{"name": "Other"}, self.profile],
        }
        self.save()

    def save(self):
        self.config.write_text(json.dumps(self.data))

    def setup_controls(self, **options):
        with contextlib.redirect_stdout(io.StringIO()):
            ke.setup(self.home, **options)

    def test_install_preview_repeat_and_uninstall(self):
        unrelated = {
            "description": "Unrelated",
            "manipulators": [{"from": {"key_code": "k"}}],
        }
        self.profile["complex_modifications"] = {
            "rules": [unrelated],
            "parameters": {"custom": 1},
        }
        self.save()
        original = self.config.read_bytes()
        self.setup_controls()
        self.assertEqual(self.config.read_bytes(), original)
        self.assertFalse(self.script.exists())
        self.assertFalse(self.backups.exists())

        self.setup_controls(apply=True)
        self.assertEqual(self.script.read_bytes(), ke.SOURCE.read_bytes())
        self.assertTrue(os.access(self.script, os.X_OK))
        expected = deepcopy(self.data)
        rules = expected["profiles"][1]["complex_modifications"]["rules"]
        rules.append(ke.MANAGED)
        self.assertEqual(json.loads(self.config.read_bytes()), expected)
        (backup,) = self.backups.glob("*.json")
        self.assertEqual(backup.read_bytes(), original)
        self.assertEqual(backup.stat().st_mode & 0o077, 0)

        self.setup_controls(apply=True)
        self.setup_controls(uninstall=True)
        self.assertEqual(list(self.backups.iterdir()), [backup])
        self.assertEqual(json.loads(self.config.read_bytes()), expected)
        self.setup_controls(apply=True, uninstall=True)
        self.assertEqual(json.loads(self.config.read_bytes()), self.data)
        self.assertEqual(self.script.read_bytes(), ke.SOURCE.read_bytes())
        self.setup_controls(apply=True, uninstall=True)
        self.assertEqual(len(list(self.backups.glob("*.json"))), 2)

    def test_minimal_profile(self):
        self.setup_controls(apply=True)
        other, profile = json.loads(self.config.read_bytes())["profiles"]
        self.assertEqual(profile["complex_modifications"]["rules"], [ke.MANAGED])
        self.assertEqual(other, self.data["profiles"][0])

    def test_wrapper_in_disposable_home(self):
        def run(*args, expected=0):
            result = subprocess.run(
                [str(ke.ROOT / "scripts/setup-karabiner.sh"), *args],
                env={"HOME": str(self.home), "PATH": "/usr/bin:/bin"},
                cwd=self.home,
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(result.returncode, expected, result.stderr)
            return result.stdout + result.stderr

        original = self.config.read_bytes()
        preview = run()
        self.assertIn(str(self.script), preview)
        self.assertEqual(run("--dry-run"), preview)
        self.assertEqual(self.config.read_bytes(), original)
        self.assertFalse(self.script.exists())
        run("--apply")
        self.assertTrue(self.script.exists())
        applied = self.config.read_bytes()
        self.assertIn("Remove", run("--uninstall"))
        self.assertEqual(self.config.read_bytes(), applied)
        run("--uninstall", "--apply")
        self.assertEqual(
            json.loads(self.config.read_bytes())["profiles"][1][
                "complex_modifications"
            ]["rules"],
            [],
        )
        self.assertIn("not allowed", run("--apply", "--dry-run", expected=2))
        self.config.unlink()
        self.assertIn("Setup stopped", run(expected=1))

    def test_existing_manual_rule_only_fills_missing_script(self):
        for rule in (ke.RULE, ke.manual_rule(self.script)):
            with self.subTest(rule=rule):
                self.profile["complex_modifications"] = {"rules": [rule]}
                self.save()
                original = self.config.read_bytes()
                self.setup_controls(apply=True)
                self.setup_controls(apply=True, uninstall=True)
                self.assertEqual(self.config.read_bytes(), original)
                self.assertFalse(self.backups.exists())
                self.assertEqual(self.script.read_bytes(), ke.SOURCE.read_bytes())
                self.script.unlink()

    def test_overlapping_chords_refuse_install(self):
        for modifiers in [
            {"mandatory": ["left_command", "option", "control"]},
            {"mandatory": ["control"], "optional": ["command", "option"]},
            {"optional": ["any"]},
            {"mandatory": ["any"]},
            {"mandatory": ["any"], "optional": ["any"]},
            {"mandatory": ["any", "shift"]},
        ]:
            with self.subTest(modifiers=modifiers):
                other = {"from": {"key_code": "k", "modifiers": modifiers}}
                self.profile["complex_modifications"] = {
                    "rules": [{"manipulators": [other]}]
                }
                self.save()
                original = self.config.read_bytes()
                with self.assertRaisesRegex(ValueError, "Conflicting"):
                    self.setup_controls(apply=True)
                self.assertEqual(self.config.read_bytes(), original)
                self.assertFalse(self.script.exists())
                self.assertFalse(self.backups.exists())

    def test_uninstall_refuses_ambiguous_ownership(self):
        edited = dict(ke.MANAGED, manipulators=[])
        for duplicate in (edited, ke.MANAGED):
            self.profile["complex_modifications"] = {"rules": [ke.MANAGED, duplicate]}
            self.save()
            original = self.config.read_bytes()
            for apply in (False, True):
                with self.assertRaisesRegex(ValueError, "Multiple managed"):
                    self.setup_controls(apply=apply, uninstall=True)
                self.assertEqual(self.config.read_bytes(), original)
                self.assertFalse(self.backups.exists())

    def test_edited_managed_rule_is_preserved(self):
        edited = deepcopy(ke.MANAGED)
        edited["manipulators"][0]["to"][0]["shell_command"] = "something else"
        self.profile["complex_modifications"] = {"rules": [edited]}
        self.save()
        original = self.config.read_bytes()
        for uninstall in (False, True):
            with self.assertRaises(ValueError):
                self.setup_controls(apply=True, uninstall=uninstall)
            self.assertEqual(self.config.read_bytes(), original)

    def test_unknown_script_is_never_replaced(self):
        self.script.parent.mkdir(parents=True)
        self.script.write_text("mine")
        with self.assertRaisesRegex(ValueError, "Different script"):
            self.setup_controls(apply=True)
        self.assertEqual(self.script.read_text(), "mine")
        self.assertFalse(self.backups.exists())

    def test_non_executable_script_requires_manual_repair(self):
        self.script.parent.mkdir(parents=True)
        self.script.write_bytes(ke.SOURCE.read_bytes())
        self.script.chmod(0o600)
        with self.assertRaisesRegex(ValueError, "chmod"):
            self.setup_controls(apply=True)
        self.assertFalse(os.access(self.script, os.X_OK))
        self.assertFalse(self.backups.exists())

    def test_ambiguous_or_missing_profile(self):
        for selected in (True, False):
            for profile in self.data["profiles"]:
                profile["selected"] = selected
            self.save()
            with self.assertRaisesRegex(ValueError, "exactly one"):
                self.setup_controls(apply=True)
        self.assertFalse(self.script.exists())

    def test_config_missing_malformed_or_symlink(self):
        self.config.unlink()
        with self.assertRaisesRegex(ValueError, "finish setup"):
            self.setup_controls(apply=True)
        for raw in ("{", '{"profiles": [], "profiles": []}'):
            self.config.write_text(raw)
            with self.assertRaises(ValueError):
                self.setup_controls(apply=True)
            self.assertEqual(self.config.read_text(), raw)
        self.config.unlink()
        self.config.symlink_to(self.home / "elsewhere")
        with self.assertRaisesRegex(ValueError, "symbolic link"):
            self.setup_controls(apply=True)
        self.assertFalse(self.script.exists())

    def test_concurrent_edit_cancels_install_and_cleans_up(self):
        install = ke.install_script

        def edit_during_install(destination, contents):
            created = install(destination, contents)
            self.config.write_text("newer contents")
            return created

        with (
            patch.object(ke, "install_script", side_effect=edit_during_install),
            self.assertRaisesRegex(ValueError, "changed during setup"),
        ):
            self.setup_controls(apply=True)
        self.assertEqual(self.config.read_text(), "newer contents")
        self.assertFalse(self.script.exists())

    def test_script_failure_precedes_backup(self):
        with (
            patch.object(ke.os, "link", side_effect=FileExistsError),
            self.assertRaises(FileExistsError),
        ):
            self.setup_controls(apply=True)
        self.assertFalse(self.backups.exists())
        self.assertEqual(list(self.script.parent.iterdir()), [])
        self.assertEqual(json.loads(self.config.read_bytes()), self.data)

    def test_backup_sync_failure_leaves_no_partial_files(self):
        with (
            patch.object(ke.os, "fsync", side_effect=[None, OSError("full")]),
            self.assertRaisesRegex(OSError, "full"),
        ):
            self.setup_controls(apply=True)
        self.assertFalse(self.script.exists())
        self.assertEqual(list(self.backups.iterdir()), [])
        self.assertEqual(json.loads(self.config.read_bytes()), self.data)

    def test_rollback_preserves_concurrent_replacement_and_original_error(self):
        def replace_script(*args):
            self.script.unlink()
            self.script.symlink_to(self.home / "replacement")
            raise ValueError("profile write failed")

        with (
            patch.object(ke, "write_config", side_effect=replace_script),
            self.assertRaisesRegex(ValueError, "profile write failed"),
        ):
            self.setup_controls(apply=True)
        self.assertTrue(self.script.is_symlink())
        self.assertEqual(json.loads(self.config.read_bytes()), self.data)
