"""Preparación común de rutas para instalación automática y manual.

Ambos recorridos deben llamar a este servicio después de desplegar el Frontend.
La biblioteca puede estar en otra unidad y nunca se mueve ni se copia.
"""
from __future__ import annotations

from pathlib import Path

from engine.errors import ValidationError
from engine.frontend_config import configure_games_library


class InstallationConfigurator:
    """Aplica la configuración compartida que necesitan ambos modos del Auditor."""

    MODES = ("automatic", "manual")

    @staticmethod
    def frontend_config_path(root: str | Path) -> Path:
        root_path = Path(root).expanduser().resolve()
        if not root_path.is_dir():
            raise ValidationError("La carpeta raíz de Bento no existe.")
        packaged = root_path / "1-FRONTEND" / "resources" / "frontend"
        source = root_path / "1-FRONTEND" / "frontend"
        legacy = root_path / "1-FRONTED"
        if (packaged / "iniciar_pc98.bat").is_file() or packaged.is_dir():
            return packaged / "config.json"
        if (source / "iniciar_pc98.bat").is_file() or source.is_dir():
            return source / "config.json"
        if legacy.is_dir():
            return legacy / "config.json"
        # El Release estable de Frontend es una aplicación Electron empaquetada.
        candidates = (
            root_path / "1-FRONTEND" / "resources" / "frontend" / "config.json",
            root_path / "1-FRONTEND" / "frontend" / "config.json",
            root_path / "1-FRONTED" / "config.json",
        )
        return candidates[0]

    def configure(
        self,
        mode: str,
        root: str | Path,
        games_path: str | Path,
    ) -> dict:
        """Guarda la biblioteca en el config del Frontend para ambos modos."""
        if mode not in self.MODES:
            raise ValidationError("El modo debe ser automatic o manual.")
        root_path = Path(root).expanduser().resolve()
        if not root_path.is_dir():
            raise ValidationError("La carpeta raíz de Bento no existe.")
        config_path = self.frontend_config_path(root_path)
        result = configure_games_library(config_path, Path(games_path))
        result.update({
            "mode": mode,
            "root": str(root_path),
            "frontend_config": str(config_path),
            "games_preserved_in_place": True,
        })
        return result
