"""Detección de estructura: Bento (monorepo) vs. legacy (instalación antigua).

El organizador/instalador debe reconocer ambas formas sin reescribirlas:
- Bento:   1-FRONTEND/frontend/iniciar_pc98.bat + 3-EMULATOR/
- Legacy:  1-FRONTED/iniciar_pc98.bat + Emulador/
"""
from __future__ import annotations

from pathlib import Path

# Entradas del frontend (las dos formas conocidas).
FRONTEND_ENTRY_CANDIDATES = (
    Path("1-FRONTEND") / "resources" / "frontend" / "iniciar_pc98.bat",
    Path("1-FRONTEND") / "frontend" / "iniciar_pc98.bat",
    Path("1-FRONTED") / "iniciar_pc98.bat",
)

# Configuración del frontend (mismas formas).
FRONTEND_CONFIG_CANDIDATES = (
    Path("1-FRONTEND") / "resources" / "frontend" / "config.json",
    Path("1-FRONTEND") / "frontend" / "config.json",
    Path("1-FRONTED") / "config.json",
)

# Carpetas donde puede vivir el emulador.
EMULATOR_DIR_CANDIDATES = (
    Path("3-EMULATOR"),
    Path("Emulador"),
)

# Carpeta raíz del shell Electron (solo informativo).
ELECTRON_ENTRY_CANDIDATES = (
    Path("1-FRONTEND") / "electron" / "main.js",
)


def detect_layout(root: Path) -> dict:
    """Describe qué forma de instalación tiene la raíz.

    Devuelve:
      kind: "bento" | "legacy" | "unknown"
      frontend_entry / config: Path | None (primero candidato existente)
      emulator_dirs: lista de carpetas de emulador existentes
      electron_entry: Path | None
    """
    root = Path(root)
    entry = next((root / c for c in FRONTEND_ENTRY_CANDIDATES if (root / c).is_file()), None)
    config = next((root / c for c in FRONTEND_CONFIG_CANDIDATES if (root / c).is_file()), None)
    emulator_dirs = [root / c for c in EMULATOR_DIR_CANDIDATES if (root / c).is_dir()]
    electron_entry = next((root / c for c in ELECTRON_ENTRY_CANDIDATES if (root / c).is_file()), None)

    used_bento = any(
        str(p).replace("\\", "/").in str(p).replace("\\", "/") or "3-EMULATOR" in str(p)
        for p in (entry, config, electron_entry, *emulator_dirs) if p is not None
    )
    used_legacy = any(
        "1-FRONTED" in str(p) or "Emulador" in str(p)
        for p in (entry, config, *emulator_dirs) if p is not None
    )

    if used_bento:
        kind = "bento"
    elif used_legacy:
        kind = "legacy"
    else:
        kind = "unknown"

    return {
        "kind": kind,
        "frontend_entry": entry,
        "config": config,
        "emulator_dirs": emulator_dirs,
        "electron_entry": electron_entry,
    }
