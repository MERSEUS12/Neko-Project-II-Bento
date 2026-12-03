"""Pruebas del VersionResolver sin acceso de red."""
import unittest
from datetime import datetime, timedelta, timezone

from core import (
    ComponentDescriptor,
    ComponentRegistry,
    ExperimentalConsentRequired,
    VersionCandidate,
    VersionResolver,
)
from engine.errors import ValidationError


def release_candidate(component_id, repository):
    return VersionCandidate(
        component_id=component_id,
        version="1.2.0",
        channel="stable",
        source="github_releases",
        repository=repository,
        asset_name="component-win-x64.zip",
        download_url="https://github.com/example/repo/releases/download/v1.2.0/component-win-x64.zip",
        sha256="a" * 64,
    )


def actions_candidate(component_id, repository, *, expires=None):
    expiry = expires or (datetime.now(timezone.utc) + timedelta(days=2)).isoformat()
    return VersionCandidate(
        component_id=component_id,
        version="actions-123",
        channel="experimental",
        source="github_actions",
        repository=repository,
        asset_name="component-windows-x64.zip",
        download_url="https://github.com/example/repo/actions/runs/123/artifacts/456",
        sha256="b" * 64,
        commit_sha="c" * 40,
        workflow="build-windows.yml",
        run_id=123,
        run_status="success",
        expires_at=expiry,
    )


class FakeReleaseProvider:
    def __init__(self, candidates=None, error=None):
        self.candidates = candidates or {}
        self.error = error
        self.calls = []

    def latest_stable(self, component):
        self.calls.append(component.id)
        if self.error:
            raise self.error
        return self.candidates.get(component.id)


class FakeActionsProvider:
    def __init__(self, candidates=None):
        self.candidates = candidates or {}
        self.calls = []

    def latest_successful(self, component):
        self.calls.append(component.id)
        return self.candidates.get(component.id)


class VersionResolverTests(unittest.TestCase):
    def test_stable_release_has_priority_over_actions(self):
        component = ComponentDescriptor(
            "emulator", "Emulator", repository="MERSEUS12/NP2kai"
        )
        releases = FakeReleaseProvider({
            "emulator": release_candidate("emulator", "MERSEUS12/NP2kai")
        })
        actions = FakeActionsProvider({
            "emulator": actions_candidate("emulator", "MERSEUS12/NP2kai")
        })

        plan = VersionResolver(releases, actions).resolve(
            "emulator", ComponentRegistry([component])
        )

        self.assertEqual(plan.components[0].candidate.channel, "stable")
        self.assertEqual(actions.calls, [])

    def test_actions_fallback_requires_component_consent(self):
        component = ComponentDescriptor(
            "emulator", "Emulator", repository="MERSEUS12/NP2kai"
        )
        actions = FakeActionsProvider({
            "emulator": actions_candidate("emulator", "MERSEUS12/NP2kai")
        })
        resolver = VersionResolver(FakeReleaseProvider(), actions)
        registry = ComponentRegistry([component])

        with self.assertRaises(ExperimentalConsentRequired) as caught:
            resolver.resolve("emulator", registry)

        self.assertEqual(caught.exception.component_id, "emulator")
        plan = resolver.resolve(
            "emulator", registry, experimental_consent={"emulator"}
        )
        self.assertEqual(plan.experimental_components, ("emulator",))

    def test_actions_artifact_must_not_be_expired(self):
        component = ComponentDescriptor(
            "frontend", "Frontend", repository="MERSEUS12/Neko-Frontend"
        )
        expired = (datetime.now(timezone.utc) - timedelta(days=1)).isoformat()
        actions = FakeActionsProvider({
            "frontend": actions_candidate(
                "frontend", "MERSEUS12/Neko-Frontend", expires=expired
            )
        })
        with self.assertRaises(ValidationError):
            VersionResolver(FakeReleaseProvider(), actions).resolve(
                "frontend",
                ComponentRegistry([component]),
                experimental_consent={"frontend"},
            )

    def test_release_provider_error_is_not_treated_as_no_release(self):
        component = ComponentDescriptor(
            "overlay", "Overlay", repository="MERSEUS12/Overlay"
        )
        releases = FakeReleaseProvider(error=OSError("network unavailable"))
        actions = FakeActionsProvider()
        with self.assertRaises(OSError):
            VersionResolver(releases, actions).resolve(
                "overlay", ComponentRegistry([component])
            )
        self.assertEqual(actions.calls, [])

    def test_dependencies_are_resolved_before_requested_component(self):
        shared = ComponentDescriptor(
            "shared", "Shared", repository="MERSEUS12/shared"
        )
        frontend = ComponentDescriptor(
            "frontend", "Frontend", repository="MERSEUS12/frontend",
            dependencies=("shared",),
        )
        releases = FakeReleaseProvider({
            "shared": release_candidate("shared", "MERSEUS12/shared"),
            "frontend": release_candidate("frontend", "MERSEUS12/frontend"),
        })
        plan = VersionResolver(releases, FakeActionsProvider()).resolve(
            "frontend", ComponentRegistry([frontend, shared])
        )
        self.assertEqual(
            tuple(item.component.id for item in plan.components),
            ("shared", "frontend"),
        )


if __name__ == "__main__":
    unittest.main()
