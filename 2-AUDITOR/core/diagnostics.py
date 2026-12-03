"""Adaptador administrativo del diagnóstico de solo lectura existente."""
from __future__ import annotations

from pathlib import Path

from engine.diagnose import recognize_installation

from .state import InstallationState


class DiagnosticManager:
    """Convierte el diagnóstico real del motor en estado consumible por Auditor.

    No escribe manifiestos, no corrige rutas y no modifica componentes.
    """

    def inspect(self, root: str | Path) -> InstallationState:
        if isinstance(root, str) and not root.strip():
            raise ValueError("La ruta raíz no puede estar vacía.")
        diagnosis = recognize_installation(Path(root))
        return InstallationState.from_diagnosis(diagnosis)
