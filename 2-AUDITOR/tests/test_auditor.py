import json
import struct
import tempfile
import unittest
from pathlib import Path

from auditor import audit_installation


def write_pe(path: Path) -> None:
    """Crea un archivo mínimo con firmas MZ/PE para probar la detección sin ejecutar EXE."""
    path.parent.mkdir(parents=True, exist_ok=True)
    data = bytearray(0x100)
    data[0:2] = b"MZ"
    struct.pack_into("<I", data, 0x3C, 0x40)
    data[0x40:0x44] = b"PE\0\0"
    path.write_bytes(data)


class AuditorReadOnlyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)

    def tearDown(self):
        self.temp.cleanup()

    def make_frontend(self, config=None):
        frontend = self.root / "1-FRONTED"
        frontend.mkdir(parents=True, exist_ok=True)
        (frontend / "iniciar_pc98.bat").write_text("@echo off\n", encoding="utf-8")
        if config is not None:
            (frontend / "config.json").write_text(
                json.dumps(config), encoding="utf-8"
            )

    def test_empty_folder_is_incomplete_and_unchanged(self):
        before = sorted(str(p.relative_to(self.root)) for p in self.root.rglob("*"))
        report = audit_installation(self.root)
        after = sorted(str(p.relative_to(self.root)) for p in self.root.rglob("*"))
        self.assertEqual(report["overall_status"], "incomplete")
        self.assertEqual(before, after)
        self.assertEqual(report["mode"], "read_only")


    def test_current_bento_frontend_and_external_games_library_are_detected(self):
        frontend = self.root / "1-FRONTEND" / "frontend"
        frontend.mkdir(parents=True)
        (frontend / "iniciar_pc98.bat").write_text("@echo off\\n", encoding="utf-8")
        games = self.root.parent / (self.root.name + "-external-games")
        games.mkdir()
        try:
            (frontend / "config.json").write_text(
                json.dumps({"carpeta_juegos": str(games)}), encoding="utf-8"
            )
            report = audit_installation(self.root)
            self.assertEqual(report["components"]["frontend"]["status"], "detected")
            self.assertEqual(
                report["components"]["frontend"]["entry"],
                str(Path("1-FRONTEND") / "frontend" / "iniciar_pc98.bat"),
            )
            self.assertEqual(report["components"]["library"]["status"], "detected")
            self.assertEqual(report["components"]["library"]["path"], str(games))
        finally:
            import shutil
            shutil.rmtree(games, ignore_errors=True)

    def test_corrupt_config_is_reported_as_error(self):
        frontend = self.root / "1-FRONTED"
        frontend.mkdir()
        (frontend / "iniciar_pc98.bat").write_text("@echo off\n", encoding="utf-8")
        (frontend / "config.json").write_text("{invalid", encoding="utf-8")
        report = audit_installation(self.root)
        self.assertEqual(report["overall_status"], "error")
        self.assertTrue(any("config.json" in item for item in report["errors"]))

    def test_single_emulator_and_conventional_ini_are_detected(self):
        emulator = self.root / "Emulador" / "NP21kai_windows.exe"
        write_pe(emulator)
        (emulator.parent / "np21.ini").write_text("[NekoProjectII]\n", encoding="utf-8")
        self.make_frontend({
            "emulador": str(emulator),
            "carpeta_juegos": str(self.root / "Juegos"),
        })
        (self.root / "Juegos").mkdir()
        report = audit_installation(self.root)
        self.assertEqual(report["components"]["emulator"]["status"], "detected")
        self.assertEqual(
            report["components"]["emulator"]["ini"],
            str(Path("Emulador") / "np21.ini"),
        )
        self.assertEqual(report["components"]["emulator"]["ini_status"], "detected")
        self.assertEqual(report["components"]["library"]["status"], "detected")
        self.assertIn(report["overall_status"], ("ready", "ready_with_warnings"))

    def test_ini_matching_executable_name_is_detected(self):
        emulator = self.root / "Emulador" / "NP21kai_windows.exe"
        write_pe(emulator)
        named_ini = emulator.with_suffix(".ini")
        named_ini.write_text("[NekoProjectII]\n", encoding="utf-8")
        self.make_frontend({"emulador": str(emulator)})
        report = audit_installation(self.root)
        self.assertEqual(
            report["components"]["emulator"]["ini"],
            str(Path("Emulador") / "NP21kai_windows.ini"),
        )
        self.assertEqual(report["components"]["emulator"]["ini_status"], "detected")
        self.assertFalse(report["warnings"])

    def test_multiple_valid_candidates_require_manual_selection(self):
        first = self.root / "Emulador" / "NP21kai_windows.exe"
        second = self.root / "Emulador" / "np21nt_x64.exe"
        write_pe(first)
        write_pe(second)
        self.make_frontend({"emulador": str(first)})
        report = audit_installation(self.root)
        self.assertEqual(report["components"]["emulator"]["status"], "ambiguous")
        self.assertEqual(report["overall_status"], "needs_selection")
        self.assertEqual(len(report["components"]["emulator"]["candidates"]), 2)

    def test_missing_ini_is_warning_not_automatic_repair(self):
        emulator = self.root / "NP21kai_windows.exe"
        write_pe(emulator)
        self.make_frontend({"emulador": str(emulator)})
        report = audit_installation(self.root)
        self.assertEqual(report["components"]["emulator"]["ini_status"], "missing")
        self.assertTrue(any("np21.ini" in item for item in report["warnings"]))
        self.assertFalse((self.root / "np21.ini").exists())
        self.assertFalse(emulator.with_suffix(".ini").exists())


if __name__ == "__main__":
    unittest.main()
