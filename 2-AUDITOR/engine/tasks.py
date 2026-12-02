"""Motor de tareas: estados, progreso, cancelación segura y errores.

Diseño cooperativo: cada paso de una tarea llama a ctx.step(...), que
comprueba la cancelación antes de avanzar. Cancelar a mitad deja el sistema
en un estado conocido (CANCELLED), nunca en RUNNING a medias.

La interfaz Electron (F2) ejecutará estas tareas en un hilo/subproceso y
escuchará on_update para pintar progreso.
"""
from __future__ import annotations

import threading
import uuid
from dataclasses import dataclass, field
from datetime import datetime, timezone
from enum import Enum
from typing import Any, Callable

from .errors import AuditorError, CancelledError


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


class TaskState(str, Enum):
    PENDING = "pending"
    RUNNING = "running"
    SUCCEEDED = "succeeded"
    FAILED = "failed"
    CANCELLED = "cancelled"


@dataclass
class TaskProgress:
    current: int = 0
    total: int = 0
    message: str = ""


@dataclass
class TaskRecord:
    """Estado serializable de una tarea (lo consume la UI)."""

    id: str
    name: str
    state: TaskState = TaskState.PENDING
    progress: TaskProgress = field(default_factory=TaskProgress)
    error: dict | None = None
    created_at: str = field(default_factory=_now)
    started_at: str | None = None
    finished_at: str | None = None
    updated_at: str | None = None

    def to_dict(self) -> dict:
        return {
            "id": self.id,
            "name": self.name,
            "state": self.state.value,
            "progress": {
                "current": self.progress.current,
                "total": self.progress.total,
                "message": self.progress.message,
            },
            "error": self.error,
            "created_at": self.created_at,
            "started_at": self.started_at,
            "finished_at": self.finished_at,
            "updated_at": self.updated_at,
        }


class CancelToken:
    """Token de cancelación compartido entre la UI y la tarea."""

    def __init__(self) -> None:
        self._event = threading.Event()

    def cancel(self) -> None:
        self._event.set()

    @property
    def cancelled(self) -> bool:
        return self._event.is_set()

    def raise_if_cancelled(self) -> None:
        if self._event.is_set():
            raise CancelledError("Operación cancelada por el usuario.")


class TaskContext:
    """Lo que cada paso de la tarea puede hacer: avanzar, cancelar y registrar."""

    def __init__(self, record: TaskRecord, token: CancelToken,
                 on_update=None, history=None) -> None:
        self._record = record
        self.token = token
        self._on_update = on_update
        self._history = history

    def step(self, message: str = "", *, current: int | None = None,
             total: int | None = None) -> None:
        """Avanza un paso. Lanza CancelledError si se pidió cancelar."""
        self.token.raise_if_cancelled()
        if current is not None:
            self._record.progress.current = current
        if total is not None:
            self._record.progress.total = total
        if message:
            self._record.progress.message = message
        self._record.updated_at = _now()
        if self._on_update is not None:
            self._on_update(self._record)

    def check_cancel(self) -> None:
        self.token.raise_if_cancelled()

    def log(self, what: str, why: str, *, revert: str | None = None,
            result: str = "ok", details=None):
        """Registra la operación en el historial (qué, cuándo, por qué, cómo revertir)."""
        if self._history is None:
            return None
        return self._history.append(what, why, revert=revert, result=result,
                                    details=details)


class Task:
    """Una unidad de trabajo con estados y cancelación segura."""

    def __init__(self, name: str, fn: Callable[[TaskContext], Any], *,
                 on_update=None, history=None) -> None:
        self.record = TaskRecord(id=uuid.uuid4().hex, name=name)
        self._fn = fn
        self._token = CancelToken()
        self._on_update = on_update
        self._history = history
        self._thread: threading.Thread | None = None
        self.result: Any = None

    @property
    def state(self) -> TaskState:
        return self.record.state

    @property
    def token(self) -> CancelToken:
        return self._token

    def cancel(self) -> None:
        """Cancelación segura: cooperativa, entre pasos."""
        self._token.cancel()

    def _notify(self) -> None:
        if self._on_update is not None:
            self._on_update(self.record)

    def run(self) -> TaskRecord:
        """Ejecuta la tarea de forma síncrona. Nunca lanza: el estado queda en el registro."""
        self.record.state = TaskState.RUNNING
        self.record.started_at = _now()
        self.record.updated_at = self.record.started_at
        self._notify()

        ctx = TaskContext(self.record, self._token,
                          on_update=self._on_update, history=self._history)
        try:
            self.result = self._fn(ctx)
            # Si se pidió cancelar durante la ejecución, el resultado se descarta:
            # una cancelación siempre gana para no dejar efectos a medias.
            if self._token.cancelled:
                raise CancelledError("Operación cancelada por el usuario.")
            self.record.state = TaskState.SUCCEEDED
        except CancelledError as exc:
            self.result = None
            self.record.state = TaskState.CANCELLED
            self.record.error = exc.to_dict()
        except AuditorError as exc:
            self.result = None
            self.record.state = TaskState.FAILED
            self.record.error = exc.to_dict()
        except Exception as exc:  # noqa: BLE001 - el motor no debe reventar
            self.result = None
            self.record.state = TaskState.FAILED
            self.record.error = {
                "code": "unexpected",
                "message": str(exc),
                "detail": type(exc).__name__,
            }
        finally:
            self.record.finished_at = _now()
            self.record.updated_at = self.record.finished_at
            self._notify()
        return self.record

    def start(self) -> "Task":
        """Ejecuta la tarea en un hilo (la UI puede cancelar mientras corre)."""
        if self._thread is not None:
            raise RuntimeError("La tarea ya fue iniciada.")
        self._thread = threading.Thread(target=self.run, daemon=True)
        self._thread.start()
        return self

    def join(self, timeout: float | None = None) -> bool:
        if self._thread is None:
            return True
        self._thread.join(timeout)
        return not self._thread.is_alive()
