"""Coordinador de operaciones basado en el motor Task existente."""
from __future__ import annotations

import threading
from typing import Callable, Any

from engine.tasks import Task, TaskContext, TaskRecord, TaskState
from engine.errors import ValidationError


class OperationManager:
    """Conserva y controla operaciones; no crea un segundo motor de tareas."""

    def __init__(self, *, history=None) -> None:
        self._history = history
        self._operations: dict[str, Task] = {}
        self._lock = threading.RLock()

    def submit(
        self,
        name: str,
        function: Callable[[TaskContext], Any],
        *,
        on_update=None,
        start: bool = False,
    ) -> Task:
        if not isinstance(name, str) or not name.strip():
            raise ValidationError("La operación necesita un nombre.")
        if not callable(function):
            raise ValidationError("La operación necesita una función ejecutable.")
        task = Task(name, function, on_update=on_update, history=self._history)
        with self._lock:
            self._operations[task.record.id] = task
        if start:
            task.start()
        return task

    def get(self, operation_id: str) -> Task | None:
        with self._lock:
            return self._operations.get(operation_id)

    def cancel(self, operation_id: str) -> bool:
        with self._lock:
            task = self._operations.get(operation_id)
        if task is None or task.state in (
            TaskState.SUCCEEDED, TaskState.FAILED, TaskState.CANCELLED
        ):
            return False
        task.cancel()
        return True

    def list(self) -> tuple[TaskRecord, ...]:
        with self._lock:
            tasks = tuple(self._operations.values())
        return tuple(task.record for task in tasks)

    def run(self, operation_id: str) -> TaskRecord:
        task = self.get(operation_id)
        if task is None:
            raise ValidationError(f"Operación desconocida: {operation_id!r}.")
        if task.state is not TaskState.PENDING:
            raise ValidationError("La operación ya fue iniciada.")
        return task.run()
