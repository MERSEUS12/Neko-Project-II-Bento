"""Respaldos selectivos y verificables de archivos de instalación."""
from __future__ import annotations

import hashlib
import json
import os
import shutil
import tempfile
import zipfile
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath
from typing import Iterable

from engine.errors import ValidationError


_FORMAT = "bento-backup"
_SCHEMA_VERSION = 1
_MANIFEST = "backup-manifest.json"


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _inside(path: Path, parent: Path) -> bool:
    try:
        path.relative_to(parent)
        return True
    except ValueError:
        return False


class BackupManager:
    """Crea respaldos ZIP de rutas explícitas; nunca incluye la biblioteca."""

    def backup(
        self,
        root: str | Path,
        paths: Iterable[str | Path],
        *,
        destination_dir: str | Path | None = None,
        games_path: str | Path | None = None,
        context=None,
    ) -> Path:
        root_path = Path(root).expanduser().resolve()
        if not root_path.is_dir():
            raise ValidationError("La raíz de instalación no existe o no es una carpeta.")
        selected = tuple(paths)
        if not selected:
            raise ValidationError("Debe indicarse al menos una ruta para respaldar.")

        games = Path(games_path).expanduser().resolve() if games_path else None
        destination = (
            Path(destination_dir).expanduser().resolve()
            if destination_dir is not None
            else root_path / ".bento-backups"
        )
        if _inside(destination, root_path) and any(
            _inside(Path(p).expanduser().resolve(), destination) for p in selected
        ):
            raise ValidationError("El destino de respaldo no puede estar dentro de una ruta seleccionada.")
        destination.mkdir(parents=True, exist_ok=True)

        files: dict[str, Path] = {}

        def add_file(path: Path) -> None:
            resolved = path.resolve(strict=True)
            if games is not None and (resolved == games or _inside(resolved, games)):
                return
            if not _inside(resolved, root_path):
                raise ValidationError(f"La ruta seleccionada está fuera de la instalación: {path}")
            if _inside(resolved, destination):
                raise ValidationError("El destino de respaldo no puede formar parte del respaldo.")
            if path.is_symlink():
                raise ValidationError(f"No se respaldan enlaces simbólicos: {path}")
            if not resolved.is_file():
                raise ValidationError(f"La ruta seleccionada no es un archivo: {path}")
            relative = resolved.relative_to(root_path).as_posix()
            if relative == _MANIFEST or relative.startswith("../"):
                raise ValidationError("Ruta de respaldo no válida.")
            files[relative] = resolved

        for raw in selected:
            candidate = Path(raw)
            if not candidate.is_absolute():
                candidate = root_path / candidate
            if not candidate.exists():
                raise ValidationError(f"No existe la ruta seleccionada: {candidate}")
            if candidate.is_symlink():
                raise ValidationError(f"No se respaldan enlaces simbólicos: {candidate}")
            resolved = candidate.resolve(strict=True)
            if games is not None and (resolved == games or _inside(resolved, games)):
                continue
            if not _inside(resolved, root_path):
                raise ValidationError(f"La ruta seleccionada está fuera de la instalación: {candidate}")
            if resolved.is_file():
                add_file(resolved)
            elif resolved.is_dir():
                for current, dirs, names in os.walk(resolved, followlinks=False):
                    current_path = Path(current)
                    dirs[:] = [
                        name for name in dirs
                        if not (current_path / name).is_symlink()
                        and not _inside((current_path / name).resolve(), destination)
                        and not (
                            games is not None
                            and _inside((current_path / name).resolve(), games)
                        )
                    ]
                    for name in names:
                        file_path = current_path / name
                        if file_path.is_symlink():
                            continue
                        add_file(file_path)
            else:
                raise ValidationError(f"Tipo de ruta no admitido: {candidate}")

        if not files:
            raise ValidationError("No hay archivos de instalación para respaldar (la biblioteca se excluye).")

        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
        archive = destination / f"bento-backup-{stamp}.zip"
        entries = []
        for relative, source in sorted(files.items()):
            if context is not None:
                context.check_cancel()
            entries.append({
                "path": relative,
                "size": source.stat().st_size,
                "sha256": _sha256(source),
            })
        manifest = {
            "format": _FORMAT,
            "schema_version": _SCHEMA_VERSION,
            "created_at": datetime.now(timezone.utc).isoformat(),
            "root": str(root_path),
            "entries": entries,
        }

        temp_path = None
        try:
            with tempfile.NamedTemporaryFile(
                prefix=".bento-backup-", suffix=".tmp", dir=destination, delete=False
            ) as temp:
                temp_path = Path(temp.name)
            with zipfile.ZipFile(temp_path, "w", compression=zipfile.ZIP_DEFLATED) as bundle:
                bundle.writestr(_MANIFEST, json.dumps(manifest, ensure_ascii=False, indent=2))
                for relative, source in sorted(files.items()):
                    if context is not None:
                        context.check_cancel()
                    bundle.write(source, arcname=relative)
                    if context is not None:
                        context.step(f"Respaldando {relative}")
            os.replace(temp_path, archive)
            temp_path = None
            try:
                self.inspect(archive)
            except Exception:
                archive.unlink(missing_ok=True)
                raise
            if context is not None:
                context.log(
                    "Crear respaldo",
                    "Protección previa a mantenimiento",
                    revert="Restaurar el respaldo mediante el flujo de recuperación autorizado.",
                    details={"archive": str(archive), "files": len(entries)},
                )
            return archive
        finally:
            if temp_path is not None:
                try:
                    temp_path.unlink(missing_ok=True)
                except OSError:
                    pass

    def inspect(self, archive_path: str | Path) -> dict:
        """Valida estructura, rutas, tamaños y hashes sin extraer archivos."""
        archive = Path(archive_path)
        try:
            with zipfile.ZipFile(archive, "r") as bundle:
                names = bundle.namelist()
                if names.count(_MANIFEST) != 1:
                    raise ValidationError("El respaldo no contiene un manifiesto único.")
                manifest = json.loads(bundle.read(_MANIFEST).decode("utf-8"))
                if (
                    not isinstance(manifest, dict)
                    or manifest.get("format") != _FORMAT
                    or manifest.get("schema_version") != _SCHEMA_VERSION
                    or not isinstance(manifest.get("entries"), list)
                    or not manifest.get("entries")
                ):
                    raise ValidationError("El manifiesto del respaldo no es válido.")
                expected = {_MANIFEST}
                seen = set()
                for entry in manifest["entries"]:
                    if not isinstance(entry, dict):
                        raise ValidationError("Entrada de respaldo no válida.")
                    relative = entry.get("path")
                    if not isinstance(relative, str) or not relative:
                        raise ValidationError("El respaldo contiene una ruta vacía.")
                    parsed = PurePosixPath(relative)
                    if parsed.is_absolute() or any(part in ("", ".", "..") for part in parsed.parts) or "\\" in relative:
                        raise ValidationError("El respaldo contiene una ruta insegura.")
                    if relative in seen or relative == _MANIFEST:
                        raise ValidationError("El respaldo contiene rutas duplicadas o reservadas.")
                    seen.add(relative)
                    expected.add(relative)
                    data = bundle.read(relative)
                    if len(data) != entry.get("size") or hashlib.sha256(data).hexdigest() != entry.get("sha256"):
                        raise ValidationError(f"Integridad incorrecta en el respaldo: {relative}")
                if set(names) != expected:
                    raise ValidationError("El contenido del ZIP no coincide con el manifiesto.")
                return manifest
        except (OSError, zipfile.BadZipFile, KeyError, UnicodeDecodeError, json.JSONDecodeError) as exc:
            raise ValidationError(f"No se pudo validar el respaldo: {exc}") from exc

    def restore(
        self,
        archive_path: str | Path,
        root: str | Path,
        *,
        overwrite: bool = False,
        games_path: str | Path | None = None,
        context=None,
    ) -> tuple[Path, ...]:
        """Restaura solo archivos enumerados; nunca elimina archivos desconocidos.

        Sobrescribir archivos existentes requiere overwrite=True, que debe
        proceder de una confirmación explícita de la interfaz.
        """
        root_path = Path(root).expanduser().resolve()
        if not root_path.is_dir():
            raise ValidationError("La raíz de instalación no existe o no es una carpeta.")
        manifest = self.inspect(archive_path)
        games = Path(games_path).expanduser().resolve() if games_path else None

        with zipfile.ZipFile(archive_path, "r") as bundle, tempfile.TemporaryDirectory(
            prefix=".bento-restore-", dir=root_path
        ) as temp_name:
            temp_root = Path(temp_name)
            staged_root = temp_root / "staged"
            rollback_root = temp_root / "rollback"
            plans = []

            # Prevalidar todas las rutas antes de tocar la instalación.
            for entry in manifest["entries"]:
                if context is not None:
                    context.check_cancel()
                relative = PurePosixPath(entry["path"])
                target = root_path.joinpath(*relative.parts)
                resolved = target.resolve(strict=False)
                if not _inside(resolved, root_path):
                    raise ValidationError(f"Ruta de restauración fuera de la instalación: {entry['path']}")
                if games is not None and (resolved == games or _inside(resolved, games)):
                    raise ValidationError("El respaldo intenta modificar la biblioteca de juegos.")
                current = root_path
                for part in relative.parts:
                    current = current / part
                    if current.is_symlink():
                        raise ValidationError(f"No se restaura a través de enlaces simbólicos: {current}")
                if target.exists() and not target.is_file():
                    raise ValidationError(f"El destino no es un archivo regular: {target}")
                if target.exists() and not overwrite:
                    raise FileExistsError(
                        f"El archivo ya existe; se requiere confirmación para sobrescribir: {target}"
                    )

                staged = staged_root.joinpath(*relative.parts)
                staged.parent.mkdir(parents=True, exist_ok=True)
                data = bundle.read(entry["path"])
                staged.write_bytes(data)
                if _sha256(staged) != entry["sha256"]:
                    raise ValidationError(f"Falló la verificación al preparar: {entry['path']}")
                rollback = rollback_root.joinpath(*relative.parts)
                if target.exists():
                    rollback.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(target, rollback)
                plans.append((target, staged, rollback if target.exists() else None))

            applied = []
            created_dirs = set()
            try:
                for target, staged, rollback in plans:
                    if context is not None:
                        context.check_cancel()
                    missing = []
                    parent = target.parent
                    while not parent.exists() and _inside(parent, root_path):
                        missing.append(parent)
                        parent = parent.parent
                    target.parent.mkdir(parents=True, exist_ok=True)
                    created_dirs.update(missing)
                    os.replace(staged, target)
                    applied.append((target, rollback))
                    if context is not None:
                        context.step(f"Restaurando {target.relative_to(root_path).as_posix()}")
                if context is not None:
                    context.check_cancel()
            except Exception:
                # Revertir únicamente los archivos tocados por esta operación.
                for target, rollback in reversed(applied):
                    try:
                        if rollback is not None and rollback.is_file():
                            os.replace(rollback, target)
                        else:
                            target.unlink(missing_ok=True)
                    except OSError:
                        pass
                for directory in sorted(created_dirs, key=lambda item: len(item.parts), reverse=True):
                    try:
                        directory.rmdir()
                    except OSError:
                        pass
                raise

        restored = tuple(item[0] for item in plans)
        if context is not None:
            context.log(
                "Restaurar respaldo",
                "Recuperación solicitada explícitamente",
                revert="Crear un nuevo respaldo antes de otra modificación; no se eliminaron archivos desconocidos.",
                details={"archive": str(archive_path), "files": len(restored), "overwrote": overwrite},
            )
        return restored
