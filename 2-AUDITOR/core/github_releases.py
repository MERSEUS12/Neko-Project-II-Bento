"""Catálogo de Releases estables de los tres componentes Bento."""
from __future__ import annotations

import json
from urllib.request import Request, urlopen

from engine.errors import ValidationError
from .registry import ComponentDescriptor
from .versioning import VersionCandidate


REPOSITORY = "MERSEUS12/Neko-Project-II-Bento"
COMPONENTS = {
    "frontend": ("frontend-", "frontend-windows-x64.zip", "Frontend"),
    "emulator": ("emulator-", "emulator-windows-x64.zip", "Emulador Neko Project II"),
    "container": ("overlay-", "overlay-windows-x64.zip", "Contenedor GamingOverlayHost"),
}


def default_component_registry():
    from .registry import ComponentRegistry
    return ComponentRegistry([
        ComponentDescriptor(id=component_id, display_name=display_name, repository=REPOSITORY)
        for component_id, (_, _, display_name) in COMPONENTS.items()
    ])


class GitHubReleaseProvider:
    """Consulta Releases públicos y exige SHA-256 publicado por GitHub."""

    def __init__(self, *, opener=urlopen, timeout: float = 20.0):
        self._opener = opener
        self._timeout = timeout

    def _releases(self):
        request = Request(
            f"https://api.github.com/repos/{REPOSITORY}/releases?per_page=100",
            headers={
                "Accept": "application/vnd.github+json",
                "X-GitHub-Api-Version": "2022-11-28",
                "User-Agent": "Neko-Project-II-Bento-Auditor",
            },
        )
        try:
            with self._opener(request, timeout=self._timeout) as response:
                data = json.loads(response.read().decode("utf-8"))
        except (OSError, UnicodeError, json.JSONDecodeError) as exc:
            raise ValidationError(f"No se pudieron consultar los Releases de Bento: {exc}") from exc
        if not isinstance(data, list):
            raise ValidationError("GitHub devolvió un catálogo de Releases inválido.")
        return data

    def latest_stable(self, component: ComponentDescriptor) -> VersionCandidate | None:
        if component.id not in COMPONENTS or component.repository != REPOSITORY:
            raise ValidationError("El componente no pertenece al catálogo oficial de Bento.")
        prefix, expected_asset, _ = COMPONENTS[component.id]
        matches = []
        for release in self._releases():
            if not isinstance(release, dict) or release.get("draft") or release.get("prerelease"):
                continue
            tag = release.get("tag_name")
            if not isinstance(tag, str) or not tag.startswith(prefix):
                continue
            assets = release.get("assets")
            if not isinstance(assets, list):
                continue
            asset = next(
                (item for item in assets if isinstance(item, dict) and item.get("name") == expected_asset),
                None,
            )
            if not asset:
                continue
            digest = asset.get("digest")
            url = asset.get("browser_download_url")
            if not isinstance(digest, str) or not isinstance(url, str):
                continue
            published = release.get("published_at") or ""
            matches.append((published, tag, digest, url, expected_asset, release.get("target_commitish")))
        if not matches:
            return None
        published, tag, digest, url, asset_name, commit = max(matches, key=lambda item: (item[0], item[1]))
        version = tag[len(prefix):]
        return VersionCandidate(
            component_id=component.id,
            version=version,
            channel="stable",
            source="github_releases",
            repository=REPOSITORY,
            asset_name=asset_name,
            download_url=url,
            sha256=digest,
            published_at=published or None,
            commit_sha=commit if isinstance(commit, str) else None,
        )


class NoActionsProvider:
    """No habilita artefactos experimentales sin una confirmación de la interfaz."""

    def latest_successful(self, component: ComponentDescriptor):
        return None
