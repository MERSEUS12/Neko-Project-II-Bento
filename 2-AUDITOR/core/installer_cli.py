"""CLI de instalación usado por la interfaz Electron empaquetada."""
from __future__ import annotations

import json
import os
import re
import shutil
import tempfile
from datetime import datetime, timezone
from pathlib import Path

from engine.errors import ValidationError
from .downloads import DownloadManager
from .github_releases import GitHubReleaseProvider, NoActionsProvider, default_component_registry
from .installer import ComponentInstaller
from .versioning import VersionResolver


class _Progress:
    def check_cancel(self) -> None:
        return None

    def step(self, message: str, *, current=None, total=None) -> None:
        print(json.dumps({
            "type": "progress", "message": message,
            "current": current, "total": total,
        }, ensure_ascii=False), flush=True)

    def log(self, *_args, **_kwargs) -> None:
        return None


def _atomic_json(path: Path, data: dict) -> str | None:
    backup = None
    if path.exists():
        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
        backup = str(path.with_name(path.name + ".bak-" + stamp))
        shutil.copy2(path, backup)
    fd, temp_name = tempfile.mkstemp(prefix="." + path.name + ".", suffix=".tmp", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as stream:
            json.dump(data, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
        os.replace(temp_name, path)
    except Exception:
        try:
            os.unlink(temp_name)
        except OSError:
            pass
        raise
    return backup


def _configure_frontend(root: Path, games: Path, emulator: Path | None, container: Path | None) -> dict | None:
    candidates = (
        root / "1-FRONTEND/resources/frontend",
        root / "1-FRONTEND/frontend",
        root / "1-FRONTED",
    )
    frontend = next((p for p in candidates if (p / "iniciar_pc98.bat").is_file()), None)
    if frontend is None:
        return None
    config_path = frontend / "config.json"
    if config_path.is_file():
        try:
            config = json.loads(config_path.read_text(encoding="utf-8-sig"))
        except (OSError, json.JSONDecodeError) as exc:
            raise ValidationError(f"El config.json del Frontend no es válido: {exc}") from exc
        if not isinstance(config, dict):
            raise ValidationError("config.json del Frontend debe contener un objeto JSON.")
    else:
        example = frontend / "config.example.json"
        if example.is_file():
            try:
                config = json.loads(example.read_text(encoding="utf-8-sig"))
            except (OSError, json.JSONDecodeError) as exc:
                raise ValidationError(f"config.example.json no es válido: {exc}") from exc
            if not isinstance(config, dict):
                raise ValidationError("config.example.json debe contener un objeto JSON.")
        else:
            config = {}
    config["carpeta_juegos"] = str(games)
    if emulator is not None:
        config["emulador"] = str(emulator)
    if container is not None:
        config["contenedor"] = str(container)
    backup = _atomic_json(config_path, config)
    return {"path": str(config_path), "backup": backup}



def _version_key(value: str) -> tuple[int, ...]:
    """Clave numérica para comparar versiones estables como 1.10.0 y 1.9.0."""
    parts = re.findall(r"\\d+", str(value))
    return tuple(int(part) for part in parts)


def check_updates(root_path: str | Path) -> dict:
    """Compara Releases estables con los componentes instalados; no modifica archivos."""
    root = Path(root_path).expanduser().resolve()
    if not root.is_dir():
        raise ValidationError("La carpeta raíz de Bento no existe.")
    metadata_path = root / "installation.json"
    metadata = {}
    if metadata_path.is_file():
        try:
            metadata = json.loads(metadata_path.read_text(encoding="utf-8-sig"))
        except (OSError, json.JSONDecodeError) as exc:
            raise ValidationError(f"No se pudo leer installation.json: {exc}") from exc
        if not isinstance(metadata, dict):
            raise ValidationError("installation.json no contiene un objeto válido.")
    installed = metadata.get("components") or {}
    if not isinstance(installed, dict):
        installed = {}

    registry = default_component_registry()
    provider = GitHubReleaseProvider()
    results = []
    folders = {"frontend": "1-FRONTEND", "emulator": "3-EMULATOR", "container": "4-OVERLAY"}
    for component_id, folder in folders.items():
        target = root / folder
        if not target.is_dir():
            results.append({"component": component_id, "status": "not_installed"})
            continue
        descriptor = registry.require(component_id)
        latest = provider.latest_stable(descriptor)
        if latest is None:
            results.append({"component": component_id, "status": "no_stable_release"})
            continue
        current = installed.get(component_id)
        current_version = current.get("version") if isinstance(current, dict) else None
        if not current_version:
            status = "update_available"
        else:
            current_key = _version_key(current_version)
            latest_key = _version_key(latest.version)
            status = (
                "update_available" if latest_key > current_key
                else "installed_newer" if current_key > latest_key
                else "up_to_date"
            )
        results.append({
            "component": component_id,
            "status": status,
            "installed_version": str(current_version) if current_version else None,
            "latest_version": latest.version,
            "release_url": f"https://github.com/{latest.repository}/releases",
        })
    return {"ok": True, "root": str(root), "components": results}


def run_install_request(request_path: str | Path) -> int:
    try:
        request = json.loads(Path(request_path).read_text(encoding="utf-8-sig"))
        if not isinstance(request, dict):
            raise ValidationError("La solicitud de instalación no es un objeto válido.")
        root = Path(str(request.get("root", ""))).expanduser().resolve()
        games = Path(str(request.get("games", ""))).expanduser().resolve()
        if not root.is_dir() or not games.is_dir():
            raise ValidationError("La raíz de instalación y la biblioteca de juegos deben existir.")
        components = request.get("components")
        allowed = {"frontend", "emulator", "container"}
        if not isinstance(components, list) or not components or any(item not in allowed for item in components):
            raise ValidationError("La selección de componentes no es válida.")
        components = list(dict.fromkeys(components))
        overwrite = set(request.get("overwrite_components") or [])
        if not overwrite.issubset(allowed):
            raise ValidationError("La autorización de actualización contiene componentes no válidos.")

        manual_exe = request.get("exe")
        manual_ini = request.get("ini")
        if manual_exe:
            manual_exe = Path(str(manual_exe)).expanduser().resolve(strict=True)
            if not manual_exe.is_file() or manual_exe.suffix.lower() != ".exe" or not ComponentInstaller.is_pe_executable(manual_exe):
                raise ValidationError("El EXE seleccionado no es válido.")
        if manual_ini:
            manual_ini = Path(str(manual_ini)).expanduser().resolve(strict=True)
            if not manual_ini.is_file() or manual_ini.suffix.lower() != ".ini":
                raise ValidationError("El INI seleccionado no es válido.")

        registry = default_component_registry()
        resolver = VersionResolver(GitHubReleaseProvider(), NoActionsProvider())
        downloads = DownloadManager()
        installer = ComponentInstaller()
        context = _Progress()
        results = []

        with tempfile.TemporaryDirectory(prefix=".bento-download-", dir=root) as download_dir:
            for component_id in components:
                print(json.dumps({
                    "type": "progress",
                    "message": f"Buscando la versión estable de {component_id}…",
                }, ensure_ascii=False), flush=True)
                plan = resolver.resolve(component_id, registry)
                candidate = plan.components[-1].candidate
                archive = downloads.download(candidate, download_dir, context=context)
                result = installer.install(
                    candidate, archive, root, games_path=games,
                    overwrite=component_id in overwrite, context=context,
                )
                results.append(result)

        emulator = None
        installed_emulator = root / "3-EMULATOR/NP21kai_windows.exe"
        if installed_emulator.is_file():
            emulator = installed_emulator
        elif manual_exe is not None:
            emulator = manual_exe
        else:
            for candidate in (
                root / "3-EMULATOR/NP21kai_windows.exe",
                root / "Emulador/NP21kai_windows.exe",
                root / "Emulador/np21nt_x64.exe",
            ):
                if candidate.is_file():
                    emulator = candidate
                    break

        if "emulator" in components and manual_ini is not None:
            ini_target = root / "3-EMULATOR/np21.ini"
            if not ini_target.exists():
                shutil.copy2(manual_ini, ini_target)

        container_candidates = (
            root / "4-OVERLAY/GamingOverlayHost.exe",
            root / "GamingOverlayHost.exe",
        )
        container_executable = next((path for path in container_candidates if path.is_file()), None)
        frontend_config = _configure_frontend(root, games, emulator, container_executable)
        installation_path = root / "installation.json"
        installation = {}
        if installation_path.is_file():
            try:
                installation = json.loads(installation_path.read_text(encoding="utf-8-sig"))
            except (OSError, json.JSONDecodeError) as exc:
                raise ValidationError(f"installation.json no es válido: {exc}") from exc
            if not isinstance(installation, dict):
                raise ValidationError("installation.json debe contener un objeto JSON.")
        installation.setdefault("schema_version", 1)
        installation["root"] = str(root)
        installation["games_path"] = str(games)
        installation["layout"] = "bento"
        if emulator is not None:
            installation["emulator_executable"] = str(emulator)
        if container_executable is not None:
            installation["container_executable"] = str(container_executable)
        ini = root / "3-EMULATOR/np21.ini"
        if manual_ini is not None and "emulator" not in components:
            installation["emulator_ini"] = str(manual_ini)
        elif ini.is_file():
            installation["emulator_ini"] = str(ini)
        component_versions = dict(installation.get("components") or {})
        for item in results:
            component_versions[item["component"]] = {
                "version": item["version"],
                "channel": "stable",
                "target": item["target"],
                "installed_at": datetime.now(timezone.utc).isoformat(),
                "backup": item["backup"],
            }
        installation["components"] = component_versions
        installation["updated_at"] = datetime.now(timezone.utc).isoformat()
        installation_backup = _atomic_json(installation_path, installation)
        ini_candidates = (
            root / "3-EMULATOR/np21.ini",
            root / "Emulador/np21.ini",
            root / "Emulador/NP21kai_windows.ini",
        )
        detected_ini = manual_ini if manual_ini is not None else next(
            (path for path in ini_candidates if path.is_file()), None
        )
        warnings = []
        if emulator is not None and detected_ini is None:
            warnings.append(
                "No se encontró un INI junto al emulador. No se creó uno automáticamente; "
                "puedes seleccionarlo en la instalación manual."
            )

        print(json.dumps({
            "type": "result", "ok": True, "components": results,
            "frontend_config": frontend_config,
            "installation_path": str(installation_path),
            "installation_backup": installation_backup,
            "emulator": str(emulator) if emulator else None,
            "container": str(container_executable) if container_executable else None,
            "emulator_ini": str(detected_ini) if detected_ini else None,
            "warnings": warnings,
        }, ensure_ascii=False), flush=True)
        return 0
    except Exception as exc:
        print(json.dumps({
            "type": "result", "ok": False,
            "error": str(exc), "error_type": type(exc).__name__,
        }, ensure_ascii=False), flush=True)
        return 1
