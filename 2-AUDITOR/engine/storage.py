"""Almacenamiento de manifest.json e installation.json.

Reglas:
- Nunca se escribe un documento inválido (se valida antes y se aborta).
- Nunca se sobrescribe sin copia de seguridad (.bak con marca de tiempo).
- Escritura atómica (archivo temporal + os.replace) para no dejar archivos
  a medias si se corta el proceso.
- Nunca se borra ningún archivo del usuario.
"""
from __future__ import annotations

import json
import os
import shutil
from datetime import datetime, timezone
from pathlib import Path

from .errors import ValidationError

MANIFEST_FILE = "manifest.json"
INSTALLATION_FILE = "installation.json"
SCHEMA_VERSION = 1

# Especificación del punto 5: estable/experimental por componente.
CHANNELS = ("stable", "experimental")
# Multi-origen (decisión F0): local primero, GitHub después.
ORIGINS = ("local", "github_releases", "github_actions", "unknown")

_SHA256_PREFIX = "sha256:"
_SHA256_HEX = 64


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _valid_hash(value: str) -> bool:
    if not value.startswith(_SHA256_PREFIX):
        return False
    digest = value[len(_SHA256_PREFIX):]
    return len(digest) == _SHA256_HEX and all(c in "0123456789abcdef" for c in digest.lower())


def load_document(path: Path) -> dict:
    """Lee un JSON. Devuelve {exists, data, error}; error None si está bien."""
    if not path.is_file():
        return {"exists": False, "data": None, "error": None}
    try:
        with path.open("r", encoding="utf-8-sig") as stream:
            data = json.load(stream)
    except (OSError, json.JSONDecodeError) as exc:
        return {"exists": True, "data": None, "error": str(exc)}
    return {"exists": True, "data": data, "error": None}


def validate_manifest(data) -> list[str]:
    """Valida manifest.json. Devuelve [] si es válido, o la lista de errores."""
    if not isinstance(data, dict):
        return ["manifest.json debe ser un objeto JSON."]
    errors: list[str] = []
    if data.get("schema_version") != SCHEMA_VERSION:
        errors.append(
            f"manifest.json: schema_version no soportado ({data.get('schema_version')!r}); "
            f"se espera {SCHEMA_VERSION}."
        )
    components = data.get("components")
    if not isinstance(components, list):
        errors.append("manifest.json: 'components' debe ser una lista.")
        return errors
    for index, component in enumerate(components):
        where = f"components[{index}]"
        if not isinstance(component, dict):
            errors.append(f"manifest.json: {where} debe ser un objeto.")
            continue
        for key in ("id", "version", "channel"):
            value = component.get(key)
            if not isinstance(value, str) or not value.strip():
                errors.append(f"manifest.json: {where}.{key} falta o no es texto.")
        channel = component.get("channel")
        if isinstance(channel, str) and channel and channel not in CHANNELS:
            errors.append(
                f"manifest.json: {where}.channel inválido ({channel!r}); "
                f"esperado uno de {CHANNELS}."
            )
        origin = component.get("origin")
        if origin is not None and origin not in ORIGINS:
            errors.append(
                f"manifest.json: {where}.origin inválido ({origin!r}); "
                f"esperado uno de {ORIGINS}."
            )
        digest = component.get("hash")
        if digest is not None and (not isinstance(digest, str) or not _valid_hash(digest)):
            errors.append(f"manifest.json: {where}.hash debe ser 'sha256:' + 64 hex.")
        dependencies = component.get("dependencies")
        if dependencies is not None and not isinstance(dependencies, list):
            errors.append(f"manifest.json: {where}.dependencies debe ser una lista.")
        installed_at = component.get("installed_at")
        if installed_at is not None and not isinstance(installed_at, str):
            errors.append(f"manifest.json: {where}.installed_at debe ser texto ISO.")
    return errors


def validate_installation(data) -> list[str]:
    """Valida installation.json. Devuelve [] si es válido, o la lista de errores."""
    if not isinstance(data, dict):
        return ["installation.json debe ser un objeto JSON."]
    errors: list[str] = []
    if data.get("schema_version") != SCHEMA_VERSION:
        errors.append(
            f"installation.json: schema_version no soportado "
            f"({data.get('schema_version')!r}); se espera {SCHEMA_VERSION}."
        )
    root = data.get("root")
    if not isinstance(root, str) or not root.strip():
        errors.append("installation.json: 'root' falta o no es texto.")
    for key in ("games_path", "emulator_executable", "frontend_entry"):
        value = data.get(key)
        if value is not None and not isinstance(value, str):
            errors.append(f"installation.json: {key} debe ser texto o ausente.")
    layout = data.get("layout")
    if layout is not None and layout not in ("bento", "legacy", "unknown"):
        errors.append(f"installation.json: 'layout' inválido ({layout!r}).")
    preferences = data.get("preferences")
    if preferences is not None and not isinstance(preferences, dict):
        errors.append("installation.json: 'preferences' debe ser un objeto.")
    return errors


def _save(path: Path, data: dict, validator) -> Path:
    """Valida, respalda el anterior y escribe de forma atómica."""
    errors = validator(data)
    if errors:
        raise ValidationError("Documento inválido; no se escribió nada.",
                             detail=errors)
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        if path.is_file():
            stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%f")
            backup = path.with_name(f"{path.name}.bak-{stamp}")
            shutil.copy2(path, backup)
        data = dict(data)
        data["updated_at"] = _now()
        data.setdefault("created_at", data["updated_at"])
        temp = path.with_name(path.name + ".tmp")
        with temp.open("w", encoding="utf-8", newline="\n") as stream:
            json.dump(data, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
        os.replace(temp, path)
    except OSError as exc:
        raise ValidationError(f"No se pudo escribir {path.name}: {exc}") from exc
    return path


def read_manifest(root: Path) -> dict:
    return load_document(Path(root) / MANIFEST_FILE)


def write_manifest(root: Path, data: dict) -> Path:
    return _save(Path(root) / MANIFEST_FILE, data, validate_manifest)


def read_installation(root: Path) -> dict:
    return load_document(Path(root) / INSTALLATION_FILE)


def write_installation(root: Path, data: dict) -> Path:
    return _save(Path(root) / INSTALLATION_FILE, data, validate_installation)
