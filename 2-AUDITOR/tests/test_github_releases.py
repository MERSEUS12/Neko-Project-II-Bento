"""Pruebas del catálogo oficial de Releases estables."""
import json
import unittest
from contextlib import contextmanager

from core.github_releases import (
    GitHubReleaseProvider,
    NoActionsProvider,
    REPOSITORY,
    default_component_registry,
)


class Response:
    def __init__(self, value):
        self.value = value

    def read(self):
        return json.dumps(self.value).encode("utf-8")

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


class ReleaseProviderTests(unittest.TestCase):
    def setUp(self):
        self.releases = [
            {
                "tag_name": "emulator-v0.86.0.22-1",
                "draft": False, "prerelease": False,
                "published_at": "2026-11-01T00:00:00Z",
                "assets": [{
                    "name": "emulator-windows-x64.zip",
                    "digest": "sha256:" + "1" * 64,
                    "browser_download_url": "https://github.com/example/old.zip",
                }],
            },
            {
                "tag_name": "emulator-v0.86.0.22-2",
                "draft": False, "prerelease": False,
                "published_at": "2026-12-01T00:00:00Z",
                "assets": [{
                    "name": "emulator-windows-x64.zip",
                    "digest": "sha256:" + "2" * 64,
                    "browser_download_url": "https://github.com/example/new.zip",
                }],
            },
            {
                "tag_name": "emulator-v0.99-beta",
                "draft": False, "prerelease": True,
                "published_at": "2026-12-02T00:00:00Z",
                "assets": [{
                    "name": "emulator-windows-x64.zip",
                    "digest": "sha256:" + "3" * 64,
                    "browser_download_url": "https://github.com/example/beta.zip",
                }],
            },
        ]

    def provider(self):
        def opener(_request, timeout):
            self.assertEqual(timeout, 20.0)
            return Response(self.releases)
        return GitHubReleaseProvider(opener=opener)

    def test_registry_contains_only_the_three_managed_components(self):
        registry = default_component_registry()
        self.assertEqual(
            {item.id for item in registry.list()},
            {"frontend", "emulator", "container"},
        )
        self.assertTrue(all(item.repository == REPOSITORY for item in registry.list()))

    def test_default_registry_is_constructed_with_all_component_ids(self):
        registry = default_component_registry()
        self.assertEqual(
            {item.id for item in registry.list()},
            {"frontend", "emulator", "container"},
        )

    def test_selects_newest_published_stable_release_and_digest(self):
        candidate = self.provider().latest_stable(default_component_registry().require("emulator"))
        self.assertEqual(candidate.version, "v0.86.0.22-2")
        self.assertEqual(candidate.download_url, "https://github.com/example/new.zip")
        self.assertEqual(candidate.sha256, "2" * 64)
        self.assertEqual(candidate.channel, "stable")

    def test_missing_release_asset_digest_is_not_accepted(self):
        self.releases = [{
            "tag_name": "frontend-v1.0.0-1",
            "draft": False, "prerelease": False,
            "published_at": "2026-12-01T00:00:00Z",
            "assets": [{
                "name": "frontend-windows-x64.zip",
                "browser_download_url": "https://github.com/example/frontend.zip",
            }],
        }]
        self.assertIsNone(
            self.provider().latest_stable(default_component_registry().require("frontend"))
        )

    def test_actions_provider_does_not_select_experimental_without_consent(self):
        self.assertIsNone(NoActionsProvider().latest_successful(
            default_component_registry().require("container")
        ))


if __name__ == "__main__":
    unittest.main()
