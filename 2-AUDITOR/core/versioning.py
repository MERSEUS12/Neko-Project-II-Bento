"""Resolución de versiones sin descargar ni instalar componentes.

Prioriza Releases estables compatibles. Solo consulta Actions cuando no existe
un Release utilizable; un artefacto de Actions se trata como experimental y
requiere consentimiento explícito para cada componente.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Iterable, Protocol
from urllib.parse import urlparse

from engine.errors import ValidationError

from .registry import ComponentDescriptor, ComponentRegistry


@dataclass(frozen=True)
class VersionCandidate:
    component_id: str
    version: str
    channel: str
    source: str
    repository: str
    asset_name: str
    download_url: str
    sha256: str
    platform: str = "windows"
    architecture: str = "x64"
    published_at: str | None = None
    commit_sha: str | None = None
    workflow: str | None = None
    run_id: int | None = None
    run_status: str | None = None
    expires_at: str | None = None

    def __post_init__(self) -> None:
        for field_name in ("component_id", "version", "repository", "asset_name"):
            value = getattr(self, field_name)
            if not isinstance(value, str) or not value.strip():
                raise ValidationError(f"{field_name} es obligatorio.")
        if self.channel not in ("stable", "experimental"):
            raise ValidationError("El canal debe ser stable o experimental.")
        if self.source not in ("github_releases", "github_actions"):
            raise ValidationError("La fuente de versión no es válida.")
        if not isinstance(self.download_url, str):
            raise ValidationError("La URL de descarga es obligatoria.")
        parsed = urlparse(self.download_url)
        if parsed.scheme != "https" or not parsed.netloc:
            raise ValidationError("La descarga debe usar una URL HTTPS válida.")
        if not isinstance(self.sha256, str):
            raise ValidationError("El candidato debe incluir un SHA-256 válido.")
        digest = self.sha256.removeprefix("sha256:").lower()
        if len(digest) != 64 or any(char not in "0123456789abcdef" for char in digest):
            raise ValidationError("El candidato debe incluir un SHA-256 válido.")
        object.__setattr__(self, "sha256", digest)
        if self.platform != "windows" or self.architecture != "x64":
            raise ValidationError("Solo se admiten candidatos Windows x64.")
        if self.source == "github_releases" and self.channel != "stable":
            raise ValidationError("Un GitHub Release se registra como stable.")
        if self.source == "github_actions":
            if self.channel != "experimental":
                raise ValidationError("Los artefactos de Actions son experimentales.")
            if self.run_status != "success":
                raise ValidationError("No se aceptan ejecuciones Actions que no hayan terminado correctamente.")
            if not self.workflow or not self.commit_sha or not self.run_id:
                raise ValidationError("Actions requiere workflow, commit SHA y run ID.")
            if not self.expires_at:
                raise ValidationError("El artefacto de Actions debe informar su expiración.")


class ReleaseProvider(Protocol):
    def latest_stable(self, component: ComponentDescriptor) -> VersionCandidate | None:
        """Devuelve el Release estable compatible más reciente o None si no existe."""


class ActionsProvider(Protocol):
    def latest_successful(self, component: ComponentDescriptor) -> VersionCandidate | None:
        """Devuelve el artefacto Actions Windows x64 más reciente que sea válido."""


@dataclass(frozen=True)
class ComponentInstallPlan:
    component: ComponentDescriptor
    candidate: VersionCandidate


@dataclass(frozen=True)
class InstallPlan:
    components: tuple[ComponentInstallPlan, ...]
    requested_component: str
    created_at: str

    @property
    def experimental_components(self) -> tuple[str, ...]:
        return tuple(
            item.component.id for item in self.components
            if item.candidate.channel == "experimental"
        )


class ExperimentalConsentRequired(ValidationError):
    """Se encontró un artefacto experimental que requiere aprobación explícita."""

    def __init__(self, component_id: str, candidate: VersionCandidate):
        super().__init__(
            f"El componente {component_id!r} solo tiene una versión experimental "
            "disponible. Se requiere consentimiento explícito para ese componente."
        )
        self.component_id = component_id
        self.candidate = candidate


class VersionResolver:
    """Construye un plan reproducible; no descarga ni instala archivos."""

    def __init__(self, release_provider: ReleaseProvider, actions_provider: ActionsProvider):
        self._releases = release_provider
        self._actions = actions_provider

    @staticmethod
    def _validate_candidate(component: ComponentDescriptor, candidate: VersionCandidate, source: str) -> None:
        if not isinstance(candidate, VersionCandidate):
            raise ValidationError("El proveedor devolvió un candidato de versión inválido.")
        if candidate.component_id != component.id:
            raise ValidationError("El proveedor devolvió un candidato para otro componente.")
        if candidate.repository != component.repository:
            raise ValidationError("El candidato no corresponde al repositorio declarado.")
        if candidate.source != source:
            raise ValidationError("La procedencia del candidato no coincide con el proveedor.")
        if candidate.platform != "windows" or candidate.architecture != "x64":
            raise ValidationError("El candidato no es compatible con Windows x64.")

    @staticmethod
    def _actions_not_expired(candidate: VersionCandidate) -> bool:
        try:
            expiry = datetime.fromisoformat(candidate.expires_at.replace("Z", "+00:00"))
        except (AttributeError, TypeError, ValueError):
            raise ValidationError("La fecha de expiración del artefacto Actions no es válida.")
        if expiry.tzinfo is None:
            expiry = expiry.replace(tzinfo=timezone.utc)
        return expiry > datetime.now(timezone.utc)

    def _resolve_component(
        self, component: ComponentDescriptor, experimental_consent: set[str]
    ) -> VersionCandidate:
        if not component.repository:
            raise ValidationError(
                f"El componente {component.id!r} no tiene repositorio configurado."
            )

        # Un error del proveedor se propaga: no se confunde un fallo de red
        # con la ausencia real de un Release.
        release = self._releases.latest_stable(component)
        if release is not None:
            self._validate_candidate(component, release, "github_releases")
            return release

        action = self._actions.latest_successful(component)
        if action is None:
            raise ValidationError(
                f"No hay Release estable utilizable ni artefacto Actions válido "
                f"para {component.id!r}."
            )
        self._validate_candidate(component, action, "github_actions")
        if not self._actions_not_expired(action):
            raise ValidationError(
                f"El artefacto Actions de {component.id!r} ya expiró."
            )
        if component.id not in experimental_consent:
            raise ExperimentalConsentRequired(component.id, action)
        return action

    def resolve(
        self,
        component_id: str,
        registry: ComponentRegistry,
        *,
        experimental_consent: Iterable[str] = (),
    ) -> InstallPlan:
        """Resuelve el componente y sus dependencias, en orden de instalación."""
        order = registry.dependency_order((component_id,))
        consent = set(experimental_consent)
        planned = []
        for current_id in order:
            component = registry.require(current_id)
            candidate = self._resolve_component(component, consent)
            planned.append(ComponentInstallPlan(component, candidate))
        return InstallPlan(
            components=tuple(planned),
            requested_component=component_id,
            created_at=datetime.now(timezone.utc).isoformat(),
        )
