"""No network, accounts or real local settings required."""
from pathlib import Path
import tempfile
import unittest

from Tools.configure import configure, settings


class ConfigurationTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.env = self.root / ".env"
        self.out = self.root / ".artifacts" / "Local.xcconfig"

    def test_absent_file_resets_generated_settings(self):
        self.env.write_text("DEVELOPMENT_TEAM=" + "X" * 10)
        configure(self.root, settings(self.env, {}))
        self.assertEqual(self.out.stat().st_mode & 0o777, 0o600)
        self.assertIn("DEVELOPMENT_TEAM", self.out.read_text())
        self.env.unlink()
        configure(self.root, settings(self.env, {}))
        self.assertEqual(self.out.read_text(), "")

    def test_empty_template_uses_default_bundle_ids(self):
        template = Path(__file__).resolve().parents[2] / ".env.example"
        self.assertEqual(settings(template, {}), {})

    def test_single_app_store_identifier_is_optional_and_literal(self):
        key = "AKSARA_APP_ID"
        self.assertEqual(settings(self.env, {key: ""}), {})
        value = "org.example.exhibition"
        self.assertEqual(settings(self.env, {key: value}), {key: value})
        with self.assertRaises(ValueError):
            settings(self.env, {key: "$(UNTRUSTED)"})

    def test_music_switch_fails_closed_and_can_be_overridden(self):
        key = "AKSARA_APPLE_MUSIC"
        self.env.write_text(key + "=YES\n")
        self.assertEqual(settings(self.env, {}), {key: "YES"})
        self.assertEqual(settings(self.env, {key: "NO"}), {key: "NO"})
        self.assertEqual(settings(self.env, {key: ""}), {})
        for value in ("true", "1", "Yes", "YES EXTRA", "$(OTHER)"):
            with self.assertRaises(ValueError):
                settings(self.env, {key: value})

    def test_preserves_leading_hyphen_and_only_accepts_known_keys(self):
        self.env.write_text("# local\nAKSARA_LRCLIB_APP_ID=-fixture_01\n"
                            "AKSARA_BUNDLE_PREFIX=org.example.aksara\n"
                            "AKSARA_SPOTIFY_CLIENT_ID=" + "a" * 32 + "\n")
        values = settings(self.env, {"AKSARA_SPOTIFY_CLIENT_ID": "b" * 32, "OTHER": "ignore"})
        self.assertEqual(values["AKSARA_LRCLIB_APP_ID"], "-fixture_01")
        self.assertEqual(values["AKSARA_SPOTIFY_CLIENT_ID"], "b" * 32)
        self.assertEqual(values["AKSARA_BUNDLE_PREFIX"], "org.example.aksara")
        self.assertNotIn("OTHER", values)

    def test_bad_input_fails_without_echoing_values(self):
        for bad in ("OTHER=private-value", "AKSARA_SPOTIFY_CLIENT_ID=private-value",
                    "AKSARA_LRCLIB_APP_ID=private-value\nAKSARA_LRCLIB_APP_ID=dup",
                    "AKSARA_BUNDLE_PREFIX=$(private-value)", "DEVELOPMENT_TEAM=private-value"):
            with self.subTest(field=bad.partition("=")[0]):
                self.env.write_text(bad)
                with self.assertRaises(ValueError) as failure:
                    settings(self.env, {})
                self.assertNotIn("private-value", str(failure.exception))


if __name__ == "__main__":
    unittest.main()
