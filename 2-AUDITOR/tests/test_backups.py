"""Pruebas de respaldos selectivos, exclusión de biblioteca e integridad."""
import tempfile
import unittest
import zipfile
from pathlib import Path

from core.backups import BackupManager
from engine.errors import ValidationError


class BackupManagerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name) / "install"
        self.root.mkdir()
        (self.root / "frontend").mkdir()
        (self.root / "frontend" / "config.json").write_text('{"emulator":"Emulador/np21.exe"}', encoding="utf-8")
        (self.root / "Emulador").mkdir()
        (self.root / "Emulador" / "np21.ini").write_text("screen=1", encoding="utf-8")
        self.games = Path(self.temp.name) / "external-games"
        self.games.mkdir()
        (self.games / "game.hdi").write_bytes(b"large user game data")
        self.manager = BackupManager()

    def tearDown(self):
        self.temp.cleanup()

    def test_backup_is_selective_and_verifiable(self):
        archive = self.manager.backup(
            self.root,
            ["frontend", "Emulador"],
            games_path=self.games,
        )
        manifest = self.manager.inspect(archive)

        self.assertEqual(
            {entry["path"] for entry in manifest["entries"]},
            {"frontend/config.json", "Emulador/np21.ini"},
        )
        with zipfile.ZipFile(archive) as bundle:
            self.assertNotIn("game.hdi", bundle.namelist())

    def test_external_games_path_is_not_backed_up(self):
        with self.assertRaises(ValidationError):
            self.manager.backup(self.root, [self.games], games_path=self.games)

    def test_empty_selection_is_rejected(self):
        with self.assertRaises(ValidationError):
            self.manager.backup(self.root, [])

    def test_paths_outside_installation_are_rejected(self):
        outside = Path(self.temp.name) / "private.txt"
        outside.write_text("private", encoding="utf-8")
        with self.assertRaises(ValidationError):
            self.manager.backup(self.root, [outside])

    def test_snapshot_of_root_does_not_include_previous_backups(self):
        first = self.manager.backup(self.root, ["."])
        second = self.manager.backup(self.root, ["."])
        self.assertNotIn(".bento-backups/" + first.name, {
            item["path"] for item in self.manager.inspect(second)["entries"]
        })


    def test_restore_to_empty_installation(self):
        archive = self.manager.backup(self.root, ["frontend", "Emulador"])
        target = Path(self.temp.name) / "restored"
        target.mkdir()

        restored = self.manager.restore(archive, target)

        self.assertEqual(len(restored), 2)
        self.assertEqual(
            (target / "frontend" / "config.json").read_text(encoding="utf-8"),
            '{"emulator":"Emulador/np21.exe"}',
        )
        self.assertEqual((target / "Emulador" / "np21.ini").read_text(encoding="utf-8"), "screen=1")

    def test_restore_refuses_overwrite_without_explicit_approval(self):
        archive = self.manager.backup(self.root, ["frontend"])
        target = Path(self.temp.name) / "restored"
        (target / "frontend").mkdir(parents=True)
        existing = target / "frontend" / "config.json"
        existing.write_text("keep-me", encoding="utf-8")

        with self.assertRaises(FileExistsError):
            self.manager.restore(archive, target)

        self.assertEqual(existing.read_text(encoding="utf-8"), "keep-me")

    def test_approved_restore_overwrites_only_listed_files(self):
        archive = self.manager.backup(self.root, ["frontend"])
        target = Path(self.temp.name) / "restored"
        (target / "frontend").mkdir(parents=True)
        existing = target / "frontend" / "config.json"
        existing.write_text("old", encoding="utf-8")
        unknown = target / "unknown-user-file.txt"
        unknown.write_text("untouched", encoding="utf-8")

        self.manager.restore(archive, target, overwrite=True)

        self.assertEqual(
            existing.read_text(encoding="utf-8"),
            '{"emulator":"Emulador/np21.exe"}',
        )
        self.assertEqual(unknown.read_text(encoding="utf-8"), "untouched")

    def test_restore_never_writes_into_games_library(self):
        archive = self.manager.backup(self.root, ["frontend"])
        target = Path(self.temp.name) / "restored"
        target.mkdir()
        with self.assertRaises(ValidationError):
            self.manager.restore(
                archive,
                target,
                games_path=target / "frontend",
            )
        self.assertFalse((target / "frontend").exists())

    def test_modified_archive_is_rejected(self):
        archive = self.manager.backup(self.root, ["frontend"])
        tampered = Path(self.temp.name) / "tampered.zip"
        with zipfile.ZipFile(archive, "r") as source, zipfile.ZipFile(tampered, "w") as target:
            for name in source.namelist():
                data = source.read(name)
                if name == "frontend/config.json":
                    data += b"tampered"
                target.writestr(name, data)

        with self.assertRaises(ValidationError):
            self.manager.inspect(tampered)


if __name__ == "__main__":
    unittest.main()
