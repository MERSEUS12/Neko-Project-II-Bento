"""Pruebas de planificación y reparación reversible."""
import tempfile
import unittest
from pathlib import Path

from core.backups import BackupManager
from core.repairs import RepairManager
from engine.errors import ValidationError


class RepairManagerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        base = Path(self.temp.name)
        self.source = base / "source"
        self.source.mkdir()
        (self.source / "config.json").write_text("correcto", encoding="utf-8")
        self.target = base / "target"
        self.target.mkdir()
        self.games = base / "games"
        self.games.mkdir()
        (self.games / "game.hdi").write_bytes(b"juego del usuario")
        self.backups = BackupManager()
        self.archive = self.backups.backup(self.source, ["config.json"])
        self.manager = RepairManager(self.backups)

    def tearDown(self):
        self.temp.cleanup()

    def test_plan_is_read_only_and_lists_missing_files(self):
        plan = self.manager.plan_restore(self.archive, self.target, games_path=self.games)
        self.assertEqual(plan.missing, ("config.json",))
        self.assertEqual(plan.conflicts, ())
        self.assertFalse((self.target / "config.json").exists())
        self.assertFalse(plan.to_dict()["changes_applied"])

    def test_plan_detects_conflicts_without_overwriting(self):
        target_file = self.target / "config.json"
        target_file.write_text("personalizado", encoding="utf-8")
        plan = self.manager.plan_restore(self.archive, self.target, games_path=self.games)
        self.assertEqual(plan.conflicts, ("config.json",))
        self.assertEqual(target_file.read_text(encoding="utf-8"), "personalizado")

    def test_apply_requires_explicit_approval(self):
        plan = self.manager.plan_restore(self.archive, self.target)
        with self.assertRaises(ValidationError):
            self.manager.apply_restore(plan)
        self.assertFalse((self.target / "config.json").exists())

    def test_apply_creates_safety_backup_before_overwrite(self):
        target_file = self.target / "config.json"
        target_file.write_text("personalizado", encoding="utf-8")
        unknown = self.target / "archivo-ajeno.txt"
        unknown.write_text("no tocar", encoding="utf-8")
        plan = self.manager.plan_restore(self.archive, self.target, games_path=self.games)

        result = self.manager.apply_restore(plan, approved=True)

        self.assertEqual(target_file.read_text(encoding="utf-8"), "correcto")
        self.assertEqual(unknown.read_text(encoding="utf-8"), "no tocar")
        self.assertTrue(result.safety_backup)
        saved = self.backups.inspect(result.safety_backup)
        self.assertEqual([item["path"] for item in saved["entries"]], ["config.json"])
        self.assertEqual((self.games / "game.hdi").read_bytes(), b"juego del usuario")

    def test_stale_plan_is_rejected(self):
        plan = self.manager.plan_restore(self.archive, self.target)
        (self.target / "config.json").write_text("aparecio despues", encoding="utf-8")
        with self.assertRaises(ValidationError):
            self.manager.apply_restore(plan, approved=True)
        self.assertEqual((self.target / "config.json").read_text(encoding="utf-8"), "aparecio despues")

    def test_archive_cannot_target_external_games_library(self):
        plan_archive = self.backups.backup(self.games, ["game.hdi"])
        with self.assertRaises(ValidationError):
            self.manager.plan_restore(plan_archive, self.target, games_path=self.games)


if __name__ == "__main__":
    unittest.main()
