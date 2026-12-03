"""Pruebas del configurador compartido de instalación."""
import json
import tempfile
import unittest
from pathlib import Path

from core import InstallationConfigurator
from engine.errors import ValidationError


class InstallationConfiguratorTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name) / "Neko Project II Bento"
        self.root.mkdir()
        self.games = Path(self.temp.name) / "Biblioteca PC-98"
        self.games.mkdir()

    def tearDown(self):
        self.temp.cleanup()

    def test_automatic_and_manual_use_the_same_bento_frontend_config(self):
        frontend = self.root / "1-FRONTEND" / "frontend"
        frontend.mkdir(parents=True)
        config = frontend / "config.json"
        config.write_text(json.dumps({"puerto": 8098, "emulador": "NP21kai_windows.exe"}), encoding="utf-8")

        configurator = InstallationConfigurator()
        automatic = configurator.configure("automatic", self.root, self.games)
        manual = configurator.configure("manual", self.root, self.games)

        self.assertEqual(automatic["frontend_config"], str(config.resolve()))
        self.assertEqual(manual["frontend_config"], str(config.resolve()))
        saved = json.loads(config.read_text(encoding="utf-8"))
        self.assertEqual(saved["carpeta_juegos"], str(self.games.resolve()))
        self.assertEqual(saved["puerto"], 8098)
        self.assertEqual(saved["emulador"], "NP21kai_windows.exe")
        self.assertTrue(automatic["games_preserved_in_place"])
        self.assertTrue(self.games.is_dir())

    def test_existing_legacy_frontend_config_is_respected(self):
        frontend = self.root / "1-FRONTED"
        frontend.mkdir()
        config = frontend / "config.json"
        config.write_text("{}", encoding="utf-8")

        result = InstallationConfigurator().configure("manual", self.root, self.games)

        self.assertEqual(result["frontend_config"], str(config.resolve()))
        self.assertEqual(json.loads(config.read_text())["carpeta_juegos"], str(self.games.resolve()))

    def test_new_installation_does_not_create_frontend_before_deployment(self):
        with self.assertRaisesRegex(ValidationError, "Frontend todavía no está instalado"):
            InstallationConfigurator().configure("automatic", self.root, self.games)
        expected = self.root / "1-FRONTEND" / "resources" / "frontend"
        self.assertFalse(expected.exists())

    def test_invalid_mode_or_missing_library_is_rejected(self):
        configurator = InstallationConfigurator()
        with self.assertRaises(ValidationError):
            configurator.configure("automatico", self.root, self.games)
        with self.assertRaises(ValidationError):
            configurator.configure("manual", self.root, self.root / "no-existe")


if __name__ == "__main__":
    unittest.main()
