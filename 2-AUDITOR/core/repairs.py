"""Restauración guiada y reversible de una instalación."""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path, PurePosixPath

from engine.errors import ValidationError

from .backups import BackupManager


@dataclass(frozen=True)
class RestorePlan:
    """Vista previa inmutable de un respaldo que se propone restaurar."""

    root: str
    archive: str
    games_path: str | None
    entries: tuple[str, ...]
    missing: tuple[str, ...]
    conflicts: tuple[str, ...]

    def to_dict(self) -> dict:
        return {
            "root": self.root,
            "archive": self.archive,
            "games_path": self.games_path,
            "entries": list(self.entries),
            "missing": list(self.missing),
            "conflicts": list(self.conflicts),
            "requires_overwrite_approval": bool(self.conflicts),
            "changes_applied": False,
        }


@dataclass(frozen=True)
class RepairResult:
    restored: tuple[str, ...]
    safety_backup: str | None

    def to_dict(self) -> dict:
        return {
            "restored": list(self.restored),
            "safety_backup": self.safety_backup,
        }


class RepairManager:
    """No adivina reparaciones: prepara y aplica restauraciones verificadas.

    La planificación es estrictamente de solo lectura. Aplicar exige aprobación
    explícita y crea primero un respaldo de seguridad de los archivos que serán
    sobrescritos. Nunca elimina archivos ajenos al respaldo ni toca la biblioteca.
    """

    def __init__(self, backups: BackupManager | None = None) -> None:
        self.backups = backups or BackupManager()

    @staticmethod
    def _inside(path: Path, parent: Path) -> bool:
        try:
            path.relative_to(parent)
            return True
        except ValueError:
            return False

    def plan_restore(
        self,
        archive: str | Path,
        root: str | Path,
        *,
        games_path: str | Path | None = None,
    ) -> RestorePlan:
        root_path = Path(root).expanduser().resolve()
        if not root_path.is_dir():
            raise ValidationError("La raíz de instalación no existe o no es una carpeta.")
        archive_path = Path(archive).expanduser().resolve(strict=True)
        if not archive_path.is_file():
            raise ValidationError("El respaldo seleccionado no es un archivo regular.")

        games = Path(games_path).expanduser().resolve() if games_path else None
        manifest = self.backups.inspect(archive_path)
        entries: list[str] = []
        missing: list[str] = []
        conflicts: list[str] = []

        for item in manifest["entries"]:
            relative = PurePosixPath(item["path"])
            target = root_path.joinpath(*relative.parts)
            resolved = target.resolve(strict=False)
            if not self._inside(resolved, root_path):
                raise ValidationError(f"El respaldo apunta fuera de la instalación: {item['path']}")
            if games is not None and (resolved == games or self._inside(resolved, games)):
                raise ValidationError("El respaldo contiene una ruta de la biblioteca de juegos.")
            current = root_path
            for part in relative.parts:
                current = current / part
                if current.is_symlink():
                    raise ValidationError(f"No se restaura a través de enlaces simbólicos: {current}")
            if target.exists() and not target.is_file():
                raise ValidationError(f"El destino no es un archivo regular: {target}")
            entries.append(item["path"])
            if target.exists():
                conflicts.append(item["path"])
            else:
                missing.append(item["path"])

        return RestorePlan(
            root=str(root_path),
            archive=str(archive_path),
            games_path=str(games) if games is not None else None,
            entries=tuple(entries),
            missing=tuple(missing),
            conflicts=tuple(conflicts),
        )

    def apply_restore(
        self,
        plan: RestorePlan,
        *,
        approved: bool = False,
        context=None,
    ) -> RepairResult:
        if not isinstance(plan, RestorePlan):
            raise ValidationError("Se requiere un plan de restauración válido.")
        if approved is not True:
            raise ValidationError("La reparación requiere autorización explícita.")
        if context is not None:
            context.check_cancel()

        # Revalidar el archivo y los destinos justo antes de modificar nada.
        current = self.plan_restore(
            plan.archive, plan.root, games_path=plan.games_path
        )
        if current.entries != plan.entries:
            raise ValidationError("El respaldo cambió desde la vista previa; genere un plan nuevo.")
        if current.conflicts != plan.conflicts or current.missing != plan.missing:
            raise ValidationError("La instalación cambió desde la vista previa; genere un plan nuevo.")

        safety_backup = None
        if current.conflicts:
            if context is not None:
                context.check_cancel()
            existing = [Path(current.root) / PurePosixPath(name) for name in current.conflicts]
            safety_backup = self.backups.backup(
                current.root,
                existing,
                games_path=current.games_path,
                context=context,
            )

        if context is not None:
            context.check_cancel()
        restored = self.backups.restore(
            current.archive,
            current.root,
            overwrite=True,
            games_path=current.games_path,
            context=context,
        )
        if context is not None:
            context.log(
                "Reparar instalación desde respaldo",
                "Restauración aprobada por el usuario tras revisar la vista previa",
                revert=(
                    f"Restaurar el respaldo de seguridad {safety_backup}"
                    if safety_backup else
                    "No se sobrescribieron archivos existentes; los archivos restaurados pueden retirarse manualmente."
                ),
                details={"archive": current.archive, "files": len(restored)},
            )
        return RepairResult(
            restored=tuple(path.relative_to(Path(current.root)).as_posix() for path in restored),
            safety_backup=str(safety_backup) if safety_backup else None,
        )
