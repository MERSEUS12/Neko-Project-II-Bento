"""Pruebas de configuración final del Frontend durante la instalación."""
import json
import tempfile
import unittest
from pathlib import Path

from core.installer_cli import _configure_frontend


class InstallerCliConfigurationTests(unittest.TestCase):
    def test_configures_library_emulator_and_container_without_losing_preferences(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            frontend = root / "1-FRONTEND/resources/frontend"
            frontend.mkdir(parents=True)
            (frontend / "iniciar_pc98.bat").write_text("@echo off", encoding="utf-8")
            config_path = frontend / "config.json"
            config_path.write_text(json.dumps({
                "carpeta_juegos": "juegos",
                "vigilar_descargas": True,
                "puerto": 8098,
                "emulador": "NP21kai_windows.exe",
                "contenedor": "GamingOverlayHost.exe",
            }), encoding="utf-8")
            games = root / "biblioteca"
            games.mkdir()
            emulator = root / "3-EMULATOR/NP21kai_windows.exe"
            emulator.parent.mkdir()
            emulator.write_bytes(b"emulator")
            container = root / "4-OVERLAY/GamingOverlayHost.exe"
            container.parent.mkdir()
            container.write_bytes(b"container")

            result = _configure_frontend(root, games, emulator, container)
            config = json.loads(config_path.read_text(encoding="utf-8"))

            self.assertEqual(config["carpeta_juegos"], str(games.resolve()))
            self.assertEqual(config["emulador"], str(emulator))
            self.assertEqual(config["contenedor"], str(container))
            self.assertTrue(config["vigilar_descargas"])
            self.assertEqual(config["puerto"], 8098)
            self.assertIsNotNone(result["backup"])
            self.assertTrue(Path(result["backup"]).is_file())

    def test_preserves_existing_frontend_config_backup_on_update(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            frontend = root / "1-FRONTEND/resources/frontend"
            frontend.mkdir(parents=True)
            (frontend / "iniciar_pc98.bat").write_text("@echo off", encoding="utf-8")
            config_path = frontend / "config.json"
            config_path.write_text('{"opcion":"conservar"}', encoding="utf-8")
            games = root / "biblioteca"
            games.mkdir()

            result = _configure_frontend(root, games, None, None)

            self.assertIsNotNone(result["backup"])
            self.assertTrue(Path(result["backup"]).is_file())
            updated = json.loads(config_path.read_text(encoding="utf-8"))
            self.assertEqual(updated["opcion"], "conservar")
            self.assertEqual(updated["carpeta_juegos"], str(games.resolve()))


if __name__ == "__main__":
    unittest.main()
