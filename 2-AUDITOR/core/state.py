"""Modelo inmutable del estado reconocido de una instalación."""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Any, Mapping

from engine.errors import ValidationError


@dataclass(frozen=True)
class InstallationState:
    root: str
    layout: str = "unknown"
    recognized: bool = False
    status: str = "not_installed"
    games_path: str | None = None
    components: Mapping[str, Any] | None = None
    manifest: Mapping[str, Any] | None = None
    findings: tuple[Mapping[str, Any], ...] = ()

    def __post_init__(self) -> None:
        if not isinstance(self.root, str) or not self.root.strip():
            raise ValidationError("La ruta raíz de instalación es obligatoria.")
        if self.layout not in ("bento", "legacy", "unknown"):
            raise ValidationError(f"Tipo de instalación no válido: {self.layout!r}.")
        allowed_statuses = {
            "not_installed", "incomplete", "ready", "ready_with_warnings",
            "needs_selection", "error",
        }
        if self.status not in allowed_statuses:
            raise ValidationError(f"Estado de instalación no válido: {self.status!r}.")
        if self.games_path is not None and (
            not isinstance(self.games_path, str) or not self.games_path.strip()
        ):
            raise ValidationError("games_path debe ser una ruta no vacía o None.")

    @classmethod
    def from_diagnosis(cls, diagnosis: Any) -> "InstallationState":
        """Adapta Diagnosis sin escribir ni normalizar rutas externas."""
        data = diagnosis.to_dict() if hasattr(diagnosis, "to_dict") else diagnosis
        if not isinstance(data, Mapping):
            raise ValidationError("El diagnóstico debe ser un objeto o un mapeo.")
        audit = data.get("audit") or {}
        components = audit.get("components", {}) if isinstance(audit, Mapping) else {}
        manifest = data.get("manifest")
        findings = data.get("findings") or ()
        root = data.get("root")
        if not isinstance(root, str) or not root.strip():
            raise ValidationError("El diagnóstico no contiene una ruta raíz válida.")
        return cls(
            root=str(Path(root)),
            layout=data.get("layout", "unknown"),
            recognized=bool(data.get("recognized", False)),
            status=data.get("status", "not_installed"),
            games_path=data.get("games_path"),
            components=dict(components),
            manifest=dict(manifest) if isinstance(manifest, Mapping) else None,
            findings=tuple(dict(item) for item in findings),
        )

    def to_dict(self) -> dict:
        return {
            "root": self.root,
            "layout": self.layout,
            "recognized": self.recognized,
            "status": self.status,
            "games_path": self.games_path,
            "components": dict(self.components or {}),
            "manifest": dict(self.manifest) if self.manifest is not None else None,
            "findings": [dict(item) for item in self.findings],
        }
