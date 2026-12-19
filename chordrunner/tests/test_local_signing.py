"""Exercise identity selection without using the login Keychain."""
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import Mock, patch


class LocalSigningTests(unittest.TestCase):
    def setUp(self):
        module = runpy.run_path(str(Path(__file__).resolve().parents[1] / "local_signing.py"))
        self.setup = module["setup"]
        self.pinned = module["pinned"]
        self.resolve = module["resolve"]
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.pin = Path(folder.name) / "config/signing-identity"
        self.key = "A" * 40
        self.available = {self.key: module["NAME"]}
        self.verify = Mock()
        stubs = patch.dict(self.setup.__globals__, PIN=self.pin, identities=lambda: self.available,
                           verify_signer=self.verify, generate=Mock(side_effect=AssertionError("unexpected key creation")))
        stubs.start()
        self.addCleanup(stubs.stop)
        quiet = patch("builtins.print")
        quiet.start()
        self.addCleanup(quiet.stop)

    def test_installer_build_never_silently_selects_ad_hoc_signing(self):
        with self.assertRaisesRegex(SystemExit, "setup-signing"):
            self.resolve()
        self.assertFalse(self.pin.exists())
        self.setup(None)
        self.assertEqual(self.resolve(), self.key)

    def test_setup_is_explicit_and_reuses_pinned_certificate(self):
        self.assertIsNone(self.pinned())
        self.setup(None)
        self.available["B" * 40] = self.available[self.key]
        self.setup(None)
        self.assertEqual(self.pinned(), self.key)
        self.assertEqual([call.args[1] for call in self.verify.call_args_list], [self.key, self.key])

    def test_missing_pinned_key_never_falls_back_or_rotates(self):
        self.setup(None)
        self.available["B" * 40] = self.available.pop(self.key)
        with self.assertRaisesRegex(SystemExit, "unavailable"):
            self.pinned()
        with self.assertRaisesRegex(SystemExit, "unavailable"):
            self.setup(None)
        self.assertEqual(self.pin.read_text().strip(), self.key)

    def test_ambiguous_name_requires_explicit_selection(self):
        self.available["B" * 40] = self.available[self.key]
        with self.assertRaisesRegex(SystemExit, "Several"):
            self.setup(None)
        self.setup(self.key.lower())
        self.assertEqual(self.pinned(), self.key)

    def test_failed_signing_probe_keeps_previous_pin(self):
        self.setup(None)
        self.available["B" * 40] = "Another identity"
        self.verify.side_effect = SystemExit("cannot sign")
        with self.assertRaisesRegex(SystemExit, "cannot sign"):
            self.setup("B" * 40)
        self.assertEqual(self.pinned(), self.key)

    def test_invalid_pin_stops_build(self):
        self.pin.parent.mkdir()
        self.pin.write_text("-")
        with self.assertRaisesRegex(SystemExit, "fingerprint"):
            self.pinned()

    def test_new_identity_is_verified_before_pinning(self):
        self.available.clear()

        def import_key(*args, **kwargs):
            self.assertEqual(args[0][-1], "--install")
            self.assertEqual(kwargs["input"], b"private pipe")
            self.available[self.key] = "Imported"

        with patch.dict(self.setup.__globals__, generate=lambda _: (self.key, b"private pipe")), \
                patch("subprocess.run", side_effect=import_key):
            self.setup(None)
        self.verify.assert_called_once()
        self.assertEqual(self.pinned(), self.key)
