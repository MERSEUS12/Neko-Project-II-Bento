"""Pruebas de consulta de actualizaciones sin red."""
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from core.github_releases import COMPONENTS
from core.installer_cli import check_updates
from core.versioning import VersionCandidate


class UpdateCheckTests(unittest.TestCase):
    def candidate(self, component_id, version="2.0.0"):
        return VersionCandidate(
            component_id=component_id,
            version=version,
            channel="stable",
            source="github_releases",
            repository="MERSEUS12/Neko-Project-II-Bento",
            asset_name=COMPONENTS[component_id][1],
            download_url="https://github.com/MERSEUS12/Neko-Project-II-Bento/releases/download/test/package.zip",
            sha256="a" * 64,
        )

    @patch("core.installer_cli.GitHubReleaseProvider.latest_stable")
    def test_reports_updates_and_preserves_external_library_metadata(self, latest):
        latest.side_effect = lambda component: self.candidate(component.id)
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for folder in ("1-FRONTEND", "3-EMULATOR", "4-OVERLAY"):
                (root / folder).mkdir()
            games = root.parent / (root.name + "-games")
            games.mkdir()
            try:
                (root / "installation.json").write_text(json.dumps({
                    "games_path": str(games),
                    "components": {
                        "frontend": {"version": "1.0.0"},
                        "emulator": {"version": "2.0.0"}
                    }
                }), encoding="utf-8")
                result = check_updates(root)
                statuses = {item["component"]: item["status"] for item in result["components"]}
                self.assertEqual(statuses["frontend"], "update_available")
                self.assertEqual(statuses["emulator"], "up_to_date")
                self.assertEqual(statuses["container"], "update_available")
                saved = json.loads((root / "installation.json").read_text(encoding="utf-8"))
                self.assertEqual(saved["games_path"], str(games))
            finally:
                import shutil
                shutil.rmtree(games, ignore_errors=True)

    @patch("core.installer_cli.GitHubReleaseProvider.latest_stable", return_value=None)
    def test_reports_missing_stable_release_without_using_actions(self, _latest):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "1-FRONTEND").mkdir()
            result = check_updates(root)
            self.assertEqual(result["components"][0]["status"], "no_stable_release")


if __name__ == "__main__":
    unittest.main()
