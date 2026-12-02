"""Historial de operaciones: qué, cuándo, por qué y cómo revertir.

Requisito de la especificación (punto 4): toda operación debe registrar
qué hizo, cuándo, por qué y cómo revertirla. Append-only (JSONL): nunca
reescribe ni borra entradas.
"""
from __future__ import annotations

import json
import threading
from datetime import datetime, timezone
from pathlib import Path


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


class HistoryLog:
    """Historial append-only. Con path=None vive solo en memoria (tests)."""

    def __init__(self, path: Path | None = None) -> None:
        self._path = Path(path) if path is not None else None
        self._records: list[dict] = []
        self._lock = threading.Lock()

    @property
    def path(self) -> Path | None:
        return self._path

    def append(self, what: str, why: str, *, revert: str | None = None,
               result: str = "ok", details=None) -> dict:
        record = {
            "when": _now(),
            "what": what,
            "why": why,
            "revert": revert,
            "result": result,
            "details": details,
        }
        with self._lock:
            self._records.append(record)
            if self._path is not None:
                try:
                    self._path.parent.mkdir(parents=True, exist_ok=True)
                    with self._path.open("a", encoding="utf-8", newline="\n") as stream:
                        stream.write(json.dumps(record, ensure_ascii=False) + "\n")
                except OSError:
                    # El historial nunca rompe la operación principal.
                    pass
        return record

    def tail(self, count: int = 50) -> list[dict]:
        with self._lock:
            return list(self._records[-count:])
