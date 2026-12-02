"""Reconocimiento y diagnóstico de una instalación de Neko Project II Bento.

Combina tres fuentes, todas de solo lectura:
1. auditor.audit_installation  → detección de frontend/emulador/INI/biblioteca
2. engine.layout               → forma de la instalación (bento vs legacy)
3. engine.storage              → manifest.json / installation.json

Resultado: un Diagnosis con estado, hallazgos y la ruta de juegos preservada
(nunca se mueve la colección del usuario).
"""
from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path

from auditor import audit_installation

from .layout import detect_layout
from .storage import (
    read_installation,
    read_manifest,
    validate_installation,
    validate_manifest,
)

# Estados posibles del diagnóstico.
STATUS_NOT_INSTALLED = "not_installed"
STATUS_INCOMPLETE = "incomplete"
STATUS_READY = "ready"
STATUS_READY_WARNINGS = "ready_with_warnings"
STATUS_NEEDS_SELECTION = "needs_selection"
STATUS_ERROR = "error"

_AUDIT_TO_DIAGNOSIS = {
    "ready": STATUS_READY,
    "ready_with_warnings": STATUS_READY_WARNINGS,
    "needs_selection": STATUS_NEEDS_SELECTION,
    "incomplete": STATUS_INCOMPLETE,
    "error": STATUS_ERROR,
}


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _finding(level: str, message: str) -> dict:
    return {"level": level, "message": message}


@dataclass
class Diagnosis:
    root: str
    timestamp: str = field(default_factory=_now)
    read_only: bool = True
    layout: str = "unknown"
    recognized: bool = False
    status: str = STATUS_NOT_INSTALLED
    audit: dict | None = None
    manifest: dict | None = None
    installation: dict | None = None
    games_path: str | None = None
    findings: list[dict] = field(default_factory=list)

    def to_dict(self) -> dict:
        return {
            "root": self.root,
            "timestamp": self.timestamp,
            "read_only": self.read_only,
            "layout": self.layout,
            "recognized": self.recognized,
            "status": self.status,
            "audit": self.audit,
            "manifest": self.manifest,
            "installation": self.installation,
            "games_path": self.games_path,
            "findings": self.findings,
        }


def recognize_installation(root: Path) -> Diagnosis:
    """Reconoce una instalación existente (lo que hace Auditor al reiniciar).

    Solo lectura: no escribe, mueve, borra ni ejecuta nada.
    """
    root = Path(root).expanduser().resolve()
    diagnosis = Diagnosis(root=str(root))

    if not root.is_dir():
        diagnosis.status = STATUS_ERROR
        diagnosis.findings.append(
            _finding("error", "La carpeta seleccionada no existe o no es un directorio.")
        )
        return diagnosis

    layout = detect_layout(root)
    diagnosis.layout = layout["kind"]

    # 1) Componentes (reutiliza la auditoría de solo lectura existente).
    audit = audit_installation(root)
    diagnosis.audit = audit
    for message in audit.get("warnings", []):
        diagnosis.findings.append(_finding("warning", message))
    for message in audit.get("errors", []):
        diagnosis.findings.append(_finding("error", message))

    # 2) Manifiesto de componentes.
    manifest_doc = read_manifest(root)
    if manifest_doc["exists"]:
        if manifest_doc["error"]:
            diagnosis.findings.append(
                _finding("error", f"manifest.json ilegible: {manifest_doc['error']}")
            )
        else:
            errors = validate_manifest(manifest_doc["data"])
            if errors:
                for message in errors:
                    diagnosis.findings.append(_finding("error", message))
            else:
                diagnosis.manifest = manifest_doc["data"]

    # 3) Datos de la instalación.
    installation_doc = read_installation(root)
    if installation_doc["exists"]:
        if installation_doc["error"]:
            diagnosis.findings.append(
                _finding("error", f"installation.json ilegible: {installation_doc['error']}")
            )
        else:
            errors = validate_installation(installation_doc["data"])
            if errors:
                for message in errors:
                    diagnosis.findings.append(_finding("error", message))
            else:
                diagnosis.installation = installation_doc["data"]

    # "Reconocida" = ambos documentos presentes y válidos.
    diagnosis.recognized = (
        diagnosis.manifest is not None and diagnosis.installation is not None
    )

    # Ruta de juegos: installation.json manda (preserva la original, aunque
    # esté fuera de la raíz); si no, la que reporte la auditoría.
    games_path = None
    if diagnosis.installation is not None:
        configured = diagnosis.installation.get("games_path")
        if isinstance(configured, str) and configured.strip():
            games_path = configured
    if not games_path and diagnosis.audit is not None:
        library = diagnosis.audit.get("components", {}).get("library", {})
        if library.get("status") == "detected":
            games_path = library.get("path")
    diagnosis.games_path = games_path

    # Estado global.
    overall = audit.get("overall_status", "incomplete")
    if overall == "error":
        diagnosis.status = STATUS_ERROR
    elif not diagnosis.recognized:
        # ¿Hay algo detectable? Si no, no es una instalación.
        anything = (
            layout["frontend_entry"] is not None
            or layout["emulator_dirs"]
            or audit.get("components", {}).get("emulator", {}).get("status")
            in ("detected", "ambiguous")
        )
        diagnosis.status = STATUS_INCOMPLETE if anything else STATUS_NOT_INSTALLED
    else:
        diagnosis.status = _AUDIT_TO_DIAGNOSIS.get(overall, STATUS_INCOMPLETE)

    if diagnosis.recognized and not diagnosis.findings:
        diagnosis.findings.append(
            _finding("info", "Instalación reconocida por manifest.json e installation.json.")
        )

    return diagnosis


def summary_lines(diagnosis: Diagnosis) -> list[str]:
    """Resumen legible para la pantalla de diagnóstico (especificación punto 8)."""
    audit = diagnosis.audit or {}
    components = audit.get("components", {})

    def mark(condition: bool) -> str:
        return "Correcto" if condition else "Faltante"

    frontend = components.get("frontend", {}).get("status") == "detected"
    emulator = components.get("emulator", {}).get("status") == "detected"
    ini = components.get("emulator", {}).get("ini_status") == "detected"
    library = components.get("library", {}).get("status") == "detected"

    ready = frontend and emulator and ini and library
    return [
        "Estado de Neko Project II Bento",
        f"Frontend: {mark(frontend)}",
        f"Emulador: {mark(emulator)}",
        f"Configuración INI: {mark(ini)}",
        f"Biblioteca de juegos: {mark(library)}",
        "Integridad de componentes: "
        + ("Verificada" if diagnosis.recognized else "Sin verificar"),
        "Instalación preparada" if ready else "Instalación NO preparada",
    ]
