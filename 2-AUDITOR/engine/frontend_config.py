"""Configuración segura de la biblioteca de juegos del Frontend.

La biblioteca puede estar fuera de la raíz Bento. Este módulo solo actualiza
la clave carpeta_juegos; conserva las demás opciones y nunca mueve la colección.
"""
from __future__ import annotations

import json
import os
import shutil
from datetime import datetime, timezone
from pathlib import Path

from .errors import ValidationError


def configure_games_library(config_path: Path, games_path: Path) -> dict:
    """Guarda la ruta absoluta de la biblioteca en config.json.

    Exige que la carpeta elegida ya exista. Si config.json existe, crea una
    copia de seguridad antes de sustituirlo. La escritura es atómica.
    """
    config_path = Path(config_path).expanduser().resolve()
    games_path = Path(games_path).expanduser().resolve()

    if not games_path.is_dir():
        raise ValidationError(
            "La carpeta de la biblioteca de juegos no existe o no es un directorio."
        )
    if not config_path.parent.is_dir():
        raise ValidationError(
            "El Frontend todavía no está instalado en la carpeta seleccionada. "
            "No se creará resources/frontend de forma anticipada; instala primero "
            "el componente Frontend y vuelve a guardar la biblioteca."
        )
    if config_path.exists() and not config_path.is_file():
        raise ValidationError("La ruta de configuración no es un archivo.")

    config = {}
    if config_path.is_file():
        try:
            with config_path.open("r", encoding="utf-8-sig") as stream:
                config = json.load(stream)
        except (OSError, json.JSONDecodeError) as exc:
            raise ValidationError(f"No se pudo leer config.json: {exc}") from exc
        if not isinstance(config, dict):
            raise ValidationError("config.json debe contener un objeto JSON.")

    config["carpeta_juegos"] = str(games_path)
    temp_path = config_path.with_name(config_path.name + ".tmp")
    backup_path = None

    try:
        if config_path.is_file():
            stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%f")
            backup_path = config_path.with_name(
                f"{config_path.name}.bak-{stamp}"
            )
            shutil.copy2(config_path, backup_path)

        with temp_path.open("w", encoding="utf-8", newline="\n") as stream:
            json.dump(config, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
        os.replace(temp_path, config_path)
    except OSError as exc:
        try:
            temp_path.unlink(missing_ok=True)
        except OSError:
            pass
        raise ValidationError(f"No se pudo guardar la configuración del Frontend: {exc}") from exc

    return {
        "config_path": str(config_path),
        "games_path": str(games_path),
        "backup_path": str(backup_path) if backup_path else None,
    }
