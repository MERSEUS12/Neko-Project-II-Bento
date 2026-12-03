"""Auditor de instalación Neko Project II — primera fase, solo lectura.

Selecciona la carpeta raíz de la instalación y genera un diagnóstico.
No mueve, modifica, elimina ni ejecuta componentes.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import struct
from pathlib import Path
from datetime import datetime, timezone


FRONTEND_ENTRY_CANDIDATES = (
    Path("1-FRONTEND") / "resources" / "frontend" / "iniciar_pc98.bat",
    Path("1-FRONTEND") / "frontend" / "iniciar_pc98.bat",
    Path("1-FRONTED") / "iniciar_pc98.bat",
)
FRONTEND_CONFIG_CANDIDATES = (
    Path("1-FRONTEND") / "resources" / "frontend" / "config.json",
    Path("1-FRONTEND") / "frontend" / "config.json",
    Path("1-FRONTED") / "config.json",
)
KNOWN_EMULATOR_ARTIFACTS = (
    Path("3-EMULATOR") / "NP21kai_windows.exe",
    Path("Emulador") / "NP21kai_windows.exe",
    Path("Emulador") / "np21nt_x64.exe",
    Path("NP21kai_windows.exe"),
    Path("np21nt_x64.exe"),
)


def is_pe_executable(path: Path) -> bool:
    """Comprueba la cabecera DOS/PE; no ejecuta el archivo."""
    try:
        with path.open("rb") as stream:
            if stream.read(2) != b"MZ":
                return False
            stream.seek(0x3C)
            offset_data = stream.read(4)
            if len(offset_data) != 4:
                return False
            pe_offset = struct.unpack("<I", offset_data)[0]
            if pe_offset > 16 * 1024 * 1024:
                return False
            stream.seek(pe_offset)
            return stream.read(4) == b"PE\0\0"
    except (OSError, ValueError):
        return False


def load_json(path: Path):
    try:
        with path.open("r", encoding="utf-8-sig") as stream:
            return json.load(stream), None
    except (OSError, json.JSONDecodeError) as exc:
        return None, str(exc)


def relative_or_absolute(path: Path, root: Path) -> str:
    try:
        return str(path.resolve().relative_to(root.resolve()))
    except (OSError, ValueError):
        return str(path)


def find_emulator_ini(executable: Path) -> Path | None:
    """Busca primero el INI convencional y después el INI con el nombre del EXE."""
    candidates = (
        executable.parent / "np21.ini",
        executable.with_suffix(".ini"),
    )
    seen = set()
    for candidate in candidates:
        key = str(candidate.resolve()).casefold()
        if key in seen:
            continue
        seen.add(key)
        if candidate.is_file():
            return candidate
    return None


def audit_installation(root: Path) -> dict:
    root = root.expanduser().resolve()
    result = {
        "schema_version": 1,
        "audit_timestamp": datetime.now(timezone.utc).isoformat(),
        "root": str(root),
        "mode": "read_only",
        "components": {},
        "warnings": [],
        "errors": [],
    }

    if not root.is_dir():
        result["errors"].append("La carpeta seleccionada no existe o no es un directorio.")
        return result

    frontend_entry = next(
        (root / relative for relative in FRONTEND_ENTRY_CANDIDATES
         if (root / relative).is_file()),
        None,
    )
    frontend_config = next(
        (root / relative for relative in FRONTEND_CONFIG_CANDIDATES
         if (root / relative).is_file()),
        None,
    )
    frontend_ok = frontend_entry is not None

    result["components"]["frontend"] = {
        "detected": frontend_ok,
        "entry": relative_or_absolute(frontend_entry, root) if frontend_ok else None,
        "config": relative_or_absolute(frontend_config, root) if frontend_config else None,
        "status": "detected" if frontend_ok else "missing",
    }

    if not frontend_ok:
        result["warnings"].append(
            "No se encontró iniciar_pc98.bat en 1-FRONTEND/frontend ni en la estructura antigua 1-FRONTED."
        )

    config_data = None
    if frontend_config is not None and frontend_config.is_file():
        config_data, config_error = load_json(frontend_config)
        if config_error:
            result["errors"].append("config.json no se pudo leer: " + config_error)
        elif not isinstance(config_data, dict):
            result["errors"].append("config.json no contiene un objeto JSON.")
            config_data = None

    emulator_candidates = []
    configured_path = None
    if isinstance(config_data, dict) and frontend_config is not None:
        configured_value = config_data.get("emulador")
        if isinstance(configured_value, str) and configured_value.strip():
            configured_path = Path(os.path.expandvars(configured_value.strip().strip('"')))
            if not configured_path.is_absolute():
                configured_path = (frontend_config.parent / configured_path).resolve()
            if configured_path.is_file() and is_pe_executable(configured_path):
                emulator_candidates.append(("configured", configured_path))
            else:
                result["warnings"].append(
                    "La ruta emulador de config.json no apunta a un EXE PE válido: "
                    + str(configured_path)
                )

    # Solo nombres confirmados en el workflow/instalación previa del proyecto.
    for relative in KNOWN_EMULATOR_ARTIFACTS:
        candidate = root / relative
        if candidate.is_file() and is_pe_executable(candidate):
            if all(candidate.resolve() != p.resolve() for _, p in emulator_candidates):
                emulator_candidates.append(("known_artifact", candidate))

    unique_paths = {}
    for source, candidate in emulator_candidates:
        unique_paths[str(candidate.resolve()).lower()] = (source, candidate.resolve())

    emulator_candidates = list(unique_paths.values())
    emulator_status = "missing"
    emulator_path = None
    if len(emulator_candidates) == 1:
        emulator_status = "detected"
        emulator_path = emulator_candidates[0][1]
    elif len(emulator_candidates) > 1:
        emulator_status = "ambiguous"
        result["warnings"].append(
            "Se detectaron varios ejecutables candidatos; se requiere selección manual."
        )

    ini_path = find_emulator_ini(emulator_path) if emulator_path else None
    ini_exists = ini_path is not None

    result["components"]["emulator"] = {
        "status": emulator_status,
        "executable": relative_or_absolute(emulator_path, root) if emulator_path else None,
        "ini": relative_or_absolute(ini_path, root) if ini_exists else None,
        "ini_status": "detected" if ini_exists else ("unknown" if not emulator_path else "missing"),
        "candidates": [
            relative_or_absolute(path, root) for _, path in emulator_candidates
        ],
    }

    if emulator_status == "missing":
        result["warnings"].append("No se encontró un ejecutable NP21 validado.")
    if emulator_status == "detected" and not ini_exists:
        result["warnings"].append(
            "No se encontró np21.ini ni un archivo INI con el nombre del ejecutable; "
            "no se creará automáticamente."
        )

    library_path = None
    if isinstance(config_data, dict) and frontend_config is not None:
        configured_library = config_data.get("carpeta_juegos")
        if isinstance(configured_library, str) and configured_library.strip():
            library_path = Path(os.path.expandvars(configured_library.strip().strip('"')))
            if not library_path.is_absolute():
                library_path = (frontend_config.parent / library_path).resolve()

    result["components"]["library"] = {
        "path": relative_or_absolute(library_path, root) if library_path else None,
        "status": (
            "detected" if library_path and library_path.is_dir()
            else "missing" if library_path else "not_configured"
        ),
    }

    if library_path and not library_path.is_dir():
        result["warnings"].append(
            "La carpeta de juegos configurada no existe. No se creará ni cambiará."
        )

    if result["errors"]:
        result["overall_status"] = "error"
    elif emulator_status == "ambiguous":
        result["overall_status"] = "needs_selection"
    elif frontend_ok and emulator_status == "detected":
        result["overall_status"] = "ready_with_warnings" if result["warnings"] else "ready"
    else:
        result["overall_status"] = "incomplete"

    return result


def choose_folder():
    try:
        import tkinter as tk
        from tkinter import filedialog
    except ImportError as exc:
        raise RuntimeError("No está disponible Tkinter para abrir el selector de carpetas.") from exc

    window = tk.Tk()
    window.withdraw()
    window.attributes("-topmost", True)
    selected = filedialog.askdirectory(title="Selecciona la carpeta raíz de Neko Project II")
    window.destroy()
    return Path(selected) if selected else None


def main():
    try:
        root = choose_folder()
    except Exception as exc:
        print("No se pudo abrir el selector:", exc)
        input("Pulsa Enter para salir...")
        return 2

    if root is None:
        print("Operación cancelada. No se modificó ningún archivo.")
        return 0

    report = audit_installation(root)
    print(json.dumps(report, ensure_ascii=False, indent=2))
    print("\nAuditoría de solo lectura. No se modificó ni ejecutó ningún componente.")
    input("\nPulsa Enter para cerrar...")
    return 0 if report["overall_status"] in ("ready", "ready_with_warnings") else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Auditor de instalación Neko Project II Bento")
    parser.add_argument("--install-request", help="JSON de solicitud de instalación para la interfaz gráfica")
    parser.add_argument("--check-updates", help="Consulta Releases estables para la instalación indicada")
    arguments = parser.parse_args()
    if arguments.install_request:
        from core.installer_cli import run_install_request
        raise SystemExit(run_install_request(arguments.install_request))
    if arguments.check_updates:
        from core.installer_cli import check_updates
        try:
            print(json.dumps(check_updates(arguments.check_updates), ensure_ascii=False), flush=True)
            raise SystemExit(0)
        except Exception as exc:
            print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False), flush=True)
            raise SystemExit(1)
    raise SystemExit(main())
