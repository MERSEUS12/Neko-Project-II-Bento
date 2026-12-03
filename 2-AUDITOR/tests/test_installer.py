"""Pruebas del instalador transaccional de componentes Bento."""
import hashlib
import tempfile
import unittest
import zipfile
from pathlib import Path

from core.installer import ComponentInstaller
from core.versioning import VersionCandidate
from engine.errors import ValidationError


def pe_stub():
    data = bytearray(0x44)
    data[:2] = b"MZ"
    data[0x3C:0x40] = (0x40).to_bytes(4, "little")
    data[0x40:0x44] = b"PE\\0\\0"
    return bytes(data)


def candidate(component, archive):
    return VersionCandidate(
        component_id=component, version="1.0.0", channel="stable",
        source="github_releases", repository="MERSEUS12/Neko-Project-II-Bento",
        asset_name=f"{component}.zip",
        download_url="https://github.com/example/release/component.zip",
        sha256=hashlib.sha256(Path(archive).read_bytes()).hexdigest(),
    )


class InstallerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.installer = ComponentInstaller()

    def tearDown(self):
        self.temp.cleanup()

    def archive(self, component, entries):
        path = self.root / f"{component}.zip"
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as bundle:
            for name, data in entries.items():
                bundle.writestr(name, data)
        return path

    def valid_entries(self, component):
        if component == "frontend":
            return {
                "Neko Project II Bento.exe": pe_stub(),
                "resources/frontend/iniciar_pc98.bat": b"@echo off",
            }
        if component == "emulator":
            return {"NP21kai_windows.exe": pe_stub()}
        return {
            "GamingOverlayHost.exe": pe_stub(),
            "overlay/index.html": b"<html></html>",
        }

    def test_installs_three_components_to_independent_destinations(self):
        destinations = {
            "frontend": "1-FRONTEND",
            "emulator": "3-EMULATOR",
            "container": "4-OVERLAY",
        }
        for component, folder in destinations.items():
            archive = self.archive(component, self.valid_entries(component))
            result = self.installer.install(candidate(component, archive), archive, self.root)
            self.assertTrue(Path(result["target"]).samefile(self.root / folder))
            self.assertTrue((self.root / folder).is_dir())

    def test_existing_component_requires_explicit_overwrite(self):
        target = self.root / "3-EMULATOR"
        target.mkdir()
        (target / "keep.ini").write_text("user config", encoding="utf-8")
        archive = self.archive("emulator", self.valid_entries("emulator"))
        with self.assertRaises(FileExistsError):
            self.installer.install(candidate("emulator", archive), archive, self.root)
        self.assertEqual((target / "keep.ini").read_text(encoding="utf-8"), "user config")

    def test_update_keeps_previous_version_backup_and_ini(self):
        target = self.root / "3-EMULATOR"
        target.mkdir()
        (target / "old.exe").write_bytes(b"old")
        (target / "np21.ini").write_text("settings", encoding="utf-8")
        archive = self.archive("emulator", self.valid_entries("emulator"))
        result = self.installer.install(candidate("emulator", archive), archive, self.root, overwrite=True)
        self.assertTrue((target / "NP21kai_windows.exe").is_file())
        self.assertEqual((target / "np21.ini").read_text(encoding="utf-8"), "settings")
        self.assertTrue(Path(result["backup"]).is_dir())
        self.assertTrue((Path(result["backup"]) / "old.exe").is_file())

    def test_frontend_update_preserves_config_and_external_games_are_untouched(self):
        target = self.root / "1-FRONTEND"
        config = target / "resources/frontend/config.json"
        config.parent.mkdir(parents=True)
        config.write_text('{"carpeta_juegos":"Z:/ROMs"}', encoding="utf-8")
        games = self.root.parent / (self.root.name + "-games")
        games.mkdir()
        try:
            archive = self.archive("frontend", self.valid_entries("frontend"))
            self.installer.install(candidate("frontend", archive), archive, self.root,
                                   games_path=games, overwrite=True)
            self.assertIn("Z:/ROMs", (target / "resources/frontend/config.json").read_text(encoding="utf-8"))
            self.assertTrue(games.is_dir())
        finally:
            games.rmdir()

    def test_rejects_zip_traversal_before_writing_component(self):
        archive = self.archive("emulator", {
            "NP21kai_windows.exe": b"exe",
            "../outside.txt": b"escape",
        })
        with self.assertRaises(ValidationError):
            self.installer.install(candidate("emulator", archive), archive, self.root)
        self.assertFalse((self.root / "3-EMULATOR").exists())
        self.assertFalse((self.root.parent / "outside.txt").exists())

    def test_rejects_wrong_package_for_component(self):
        archive = self.archive("container", {"random.txt": b"no"})
        with self.assertRaises(ValidationError):
            self.installer.inspect(candidate("container", archive), archive)


if __name__ == "__main__":
    unittest.main()
