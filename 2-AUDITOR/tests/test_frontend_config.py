"""Pruebas de configuración de la biblioteca del Frontend."""
import json
import tempfile
import unittest
from pathlib import Path

from engine import ValidationError, configure_games_library


class FrontendLibraryConfigTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.config = self.root / "frontend" / "config.json"
        self.games = self.root / "otra_unidad" / "Biblioteca PC-98"
        self.games.mkdir(parents=True)

    def tearDown(self):
        self.temp.cleanup()

    def test_writes_external_absolute_library_path_and_preserves_options(self):
        self.config.parent.mkdir(parents=True)
        original = {
            "emulador": "D:/NP2kai/NP21kai_windows.exe",
            "contenedor": "GamingOverlayHost.exe",
            "puerto": 8098,
            "carpeta_juegos": "juegos",
        }
        self.config.write_text(json.dumps(original), encoding="utf-8")

        result = configure_games_library(self.config, self.games)

        saved = json.loads(self.config.read_text(encoding="utf-8"))
        self.assertEqual(saved["carpeta_juegos"], str(self.games.resolve()))
        self.assertEqual(saved["emulador"], original["emulador"])
        self.assertEqual(saved["contenedor"], original["contenedor"])
        self.assertEqual(saved["puerto"], original["puerto"])
        self.assertTrue(Path(result["backup_path"]).is_file())
        self.assertEqual(json.loads(Path(result["backup_path"]).read_text())["carpeta_juegos"], "juegos")

    def test_creates_config_when_missing(self):
        self.config.parent.mkdir(parents=True)
        result = configure_games_library(self.config, self.games)
        self.assertTrue(self.config.is_file())
        self.assertIsNone(result["backup_path"])
        self.assertEqual(
            json.loads(self.config.read_text(encoding="utf-8"))["carpeta_juegos"],
            str(self.games.resolve()),
        )

    def test_rejects_missing_frontend_directory_without_creating_it(self):
        with self.assertRaisesRegex(ValidationError, "Frontend todavía no está instalado"):
            configure_games_library(self.config, self.games)
        self.assertFalse(self.config.parent.exists())

    def test_rejects_missing_library_without_writing(self):
        with self.assertRaises(ValidationError):
            configure_games_library(self.config, self.root / "missing")
        self.assertFalse(self.config.exists())

    def test_rejects_invalid_existing_json_without_overwriting(self):
        self.config.parent.mkdir(parents=True)
        self.config.write_text("{invalid", encoding="utf-8")
        with self.assertRaises(ValidationError):
            configure_games_library(self.config, self.games)
        self.assertEqual(self.config.read_text(encoding="utf-8"), "{invalid")


if __name__ == "__main__":
    unittest.main()
