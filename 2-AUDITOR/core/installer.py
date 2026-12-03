"""Instalación transaccional y segura de los tres paquetes Bento."""
from __future__ import annotations

import hashlib
import os
import shutil
import stat
import tempfile
import zipfile
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath

from engine.errors import ValidationError
from .versioning import VersionCandidate


_COMPONENTS = {
    "frontend": ("1-FRONTEND", "resources/frontend/iniciar_pc98.bat"),
    "emulator": ("3-EMULATOR", "NP21kai_windows.exe"),
    "container": ("4-OVERLAY", "GamingOverlayHost.exe"),
}
_MAX_FILES = 100_000
_MAX_TOTAL_SIZE = 3 * 1024 * 1024 * 1024
_MAX_FILE_SIZE = 1024 * 1024 * 1024
_MAX_COMPRESSION_RATIO = 1000


def _inside(path: Path, parent: Path) -> bool:
    try:
        path.relative_to(parent)
        return True
    except ValueError:
        return False


class ComponentInstaller:
    """Valida ZIP antes de extraer y sustituye el componente con rollback.

    Los componentes se instalan en carpetas independientes. La biblioteca de
    juegos nunca se copia, mueve ni extrae. Las versiones anteriores permanecen
    en .bento-backups y pueden recuperarse manualmente.
    """

    @staticmethod
    def _check_cancel(context) -> None:
        if context is not None:
            context.check_cancel()

    @staticmethod
    def is_pe_executable(path: str | Path) -> bool:
        """Valida MZ y la firma PE sin ejecutar el binario."""
        try:
            with Path(path).open("rb") as stream:
                if stream.read(2) != b"MZ":
                    return False
                stream.seek(0x3C)
                raw_offset = stream.read(4)
                if len(raw_offset) != 4:
                    return False
                offset = int.from_bytes(raw_offset, "little")
                if offset > 16 * 1024 * 1024:
                    return False
                stream.seek(offset)
                return stream.read(4) == b"PE\\0\\0"
        except (OSError, ValueError):
            return False

    @staticmethod
    def _relative_name(info: zipfile.ZipInfo) -> PurePosixPath | None:
        raw = info.filename
        if not isinstance(raw, str) or not raw or "\x00" in raw or "\\" in raw:
            raise ValidationError("El ZIP contiene una ruta vacía o no segura.")
        if raw.startswith("/") or (len(raw) >= 2 and raw[1] == ":"):
            raise ValidationError(f"Ruta absoluta no permitida en ZIP: {raw}")
        name = raw[:-1] if info.is_dir() and raw.endswith("/") else raw
        path = PurePosixPath(name)
        if path.is_absolute() or not path.parts or any(part in ("", ".", "..") for part in path.parts):
            raise ValidationError(f"Ruta insegura dentro del ZIP: {raw}")
        if any(":" in part for part in path.parts):
            raise ValidationError(f"Ruta con unidad o flujo alternativo no permitida: {raw}")
        mode = (info.external_attr >> 16) & 0xFFFF
        kind = stat.S_IFMT(mode)
        if kind not in (0, stat.S_IFREG, stat.S_IFDIR):
            raise ValidationError(f"El ZIP contiene un enlace o archivo especial: {raw}")
        if info.flag_bits & 0x1:
            raise ValidationError("No se admiten archivos ZIP cifrados.")
        if info.file_size < 0 or info.file_size > _MAX_FILE_SIZE:
            raise ValidationError(f"El archivo ZIP supera el tamaño permitido: {raw}")
        if info.file_size and info.compress_size == 0:
            raise ValidationError(f"Relación de compresión ZIP no válida: {raw}")
        if info.compress_size and info.file_size / info.compress_size > _MAX_COMPRESSION_RATIO:
            raise ValidationError(f"Relación de compresión ZIP excesiva: {raw}")
        return path

    def inspect(self, candidate: VersionCandidate, archive_path: str | Path) -> dict:
        if not isinstance(candidate, VersionCandidate):
            raise ValidationError("El candidato de instalación no es válido.")
        if candidate.component_id not in _COMPONENTS:
            raise ValidationError("El componente no pertenece al catálogo Bento.")
        archive = Path(archive_path).expanduser().resolve(strict=True)
        if not archive.is_file():
            raise ValidationError("El paquete descargado no es un archivo regular.")
        digest = hashlib.sha256()
        with archive.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
        if digest.hexdigest() != candidate.sha256:
            raise ValidationError("El SHA-256 del ZIP no coincide con el Release seleccionado.")
        seen: set[str] = set()
        names: set[str] = set()
        total = 0
        try:
            with zipfile.ZipFile(archive, "r") as bundle:
                infos = bundle.infolist()
                if not infos or len(infos) > _MAX_FILES:
                    raise ValidationError("El ZIP está vacío o contiene demasiadas entradas.")
                for info in infos:
                    self._check_cancel(None)
                    relative = self._relative_name(info)
                    if relative is None:
                        continue
                    key = relative.as_posix().casefold()
                    if key in seen:
                        raise ValidationError(f"El ZIP contiene rutas duplicadas: {info.filename}")
                    seen.add(key)
                    names.add(relative.as_posix())
                    total += info.file_size
                    if total > _MAX_TOTAL_SIZE:
                        raise ValidationError("El tamaño descomprimido del paquete supera el límite.")
                if candidate.component_id == "frontend":
                    sentinel = "resources/frontend/iniciar_pc98.bat"
                    if sentinel not in names or not any(
                        "/" not in name and name.lower().endswith(".exe") for name in names
                    ):
                        raise ValidationError("El paquete Frontend no contiene la aplicación Electron y su iniciador.")
                elif candidate.component_id == "emulator":
                    if "NP21kai_windows.exe" not in names:
                        raise ValidationError("El paquete del emulador no contiene NP21kai_windows.exe.")
                elif candidate.component_id == "container":
                    if "GamingOverlayHost.exe" not in names or "overlay/index.html" not in names:
                        raise ValidationError("El paquete del contenedor no contiene el ejecutable y overlay/index.html.")
                return {"component": candidate.component_id, "files": len(infos), "uncompressed_size": total}
        except (OSError, zipfile.BadZipFile, RuntimeError) as exc:
            raise ValidationError(f"No se pudo validar el paquete ZIP: {exc}") from exc

    @staticmethod
    def _preserve_user_configuration(component_id: str, existing: Path, staged: Path) -> None:
        preserved = []
        if component_id == "frontend":
            preserved.append(Path("resources/frontend/config.json"))
        elif component_id == "emulator":
            if existing.is_dir():
                for source in existing.rglob("*.ini"):
                    if source.is_file() and not source.is_symlink():
                        relative = source.relative_to(existing)
                        preserved.append(relative)
        for relative in preserved:
            source = existing / relative
            destination = staged / relative
            if source.is_file() and not destination.exists():
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(source, destination)

    def install(
        self,
        candidate: VersionCandidate,
        archive_path: str | Path,
        root: str | Path,
        *,
        games_path: str | Path | None = None,
        overwrite: bool = False,
        context=None,
    ) -> dict:
        if not isinstance(candidate, VersionCandidate):
            raise ValidationError("El candidato de instalación no es válido.")
        root_path = Path(root).expanduser().resolve()
        if not root_path.is_dir():
            raise ValidationError("La raíz de instalación debe existir y ser una carpeta.")
        games = Path(games_path).expanduser().resolve() if games_path else None
        target_name, _ = _COMPONENTS.get(candidate.component_id, (None, None))
        if target_name is None:
            raise ValidationError("El componente no pertenece al catálogo Bento.")
        target = root_path / target_name
        if games is not None and (games == target or _inside(games, target) or _inside(target, games)):
            raise ValidationError("La carpeta del componente se cruza con la biblioteca de juegos; no se modificará.")
        if target.is_symlink() or (target.exists() and not target.is_dir()):
            raise ValidationError("El destino del componente no es una carpeta segura.")
        if target.exists() and not overwrite:
            raise FileExistsError(f"El componente ya existe y requiere autorización para actualizar: {target}")
        if target.exists():
            for current, dirs, files in os.walk(target, followlinks=False):
                base = Path(current)
                if any((base / name).is_symlink() for name in dirs + files):
                    raise ValidationError("El destino contiene enlaces simbólicos; no se sustituirá automáticamente.")

        report = self.inspect(candidate, archive_path)
        self._check_cancel(context)
        archive = Path(archive_path).expanduser().resolve(strict=True)
        staging_root = Path(tempfile.mkdtemp(prefix=".bento-stage-", dir=root_path))
        staged = staging_root / target_name
        backup_path = None
        moved_old = False
        installed = False
        try:
            staged.mkdir(parents=True)
            with zipfile.ZipFile(archive, "r") as bundle:
                for info in bundle.infolist():
                    self._check_cancel(context)
                    relative = self._relative_name(info)
                    if relative is None:
                        continue
                    destination = staged.joinpath(*relative.parts)
                    if not _inside(destination.resolve(strict=False), staged.resolve()):
                        raise ValidationError(f"Ruta de extracción fuera del staging: {info.filename}")
                    if info.is_dir():
                        destination.mkdir(parents=True, exist_ok=True)
                        continue
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    with bundle.open(info, "r") as source, destination.open("xb") as output:
                        shutil.copyfileobj(source, output, length=1024 * 1024)
                    if context is not None:
                        context.step(f"Preparando {info.filename}")
            self._preserve_user_configuration(candidate.component_id, target, staged)
            # Validar de nuevo los archivos esenciales ya extraídos.
            _, sentinel = _COMPONENTS[candidate.component_id]
            if not (staged / Path(*PurePosixPath(sentinel).parts)).is_file():
                raise ValidationError("El paquete extraído no contiene su archivo esencial.")
            if candidate.component_id in ("emulator", "container"):
                executable = staged / Path(*PurePosixPath(sentinel).parts)
                if not self.is_pe_executable(executable):
                    raise ValidationError("El ejecutable del paquete no tiene una cabecera PE válida.")
            elif candidate.component_id == "frontend":
                executables = [p for p in staged.glob("*.exe") if p.is_file()]
                if not executables or not any(self.is_pe_executable(p) for p in executables):
                    raise ValidationError("El paquete Frontend no contiene un ejecutable PE válido.")
            self._check_cancel(context)

            if target.exists():
                backup_root = root_path / ".bento-backups"
                backup_root.mkdir(parents=True, exist_ok=True)
                stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
                backup_path = backup_root / f"{target_name}-{stamp}"
                os.replace(target, backup_path)
                moved_old = True
            try:
                os.replace(staged, target)
                installed = True
            except Exception:
                if moved_old and backup_path is not None and backup_path.exists():
                    os.replace(backup_path, target)
                    moved_old = False
                    backup_path = None
                raise
            self._check_cancel(context)
            if context is not None:
                context.log(
                    f"Instalar {candidate.component_id}",
                    f"Paquete estable {candidate.version} verificado por SHA-256 y estructura ZIP.",
                    revert=f"Restaurar la carpeta de respaldo {backup_path}" if backup_path else "Retirar el componente instalado.",
                    details={"target": str(target), "backup": str(backup_path) if backup_path else None},
                )
            return {
                **report,
                "version": candidate.version,
                "target": str(target),
                "backup": str(backup_path) if backup_path else None,
            }
        except Exception:
            if installed and target.exists():
                failed = staging_root / "failed-install"
                try:
                    os.replace(target, failed)
                except OSError:
                    pass
            if moved_old and backup_path is not None and backup_path.exists() and not target.exists():
                try:
                    os.replace(backup_path, target)
                except OSError:
                    pass
            raise
        finally:
            shutil.rmtree(staging_root, ignore_errors=True)
