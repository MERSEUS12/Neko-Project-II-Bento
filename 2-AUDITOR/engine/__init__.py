"""Motor de Auditor: estados, tareas, detección, manifiestos e historial.

Uso desde la UI (F2) o desde scripts:

    from engine import recognize_installation, Task, TaskState

    diag = recognize_installation(Path("E:\\...\\Neko-Project-II-Bento"))
    print(diag.status, diag.recognized, diag.games_path)
"""
from .errors import (
    AuditorError,
    CancelledError,
    DetectionError,
    StorageError,
    ValidationError,
)
from .tasks import CancelToken, Task, TaskContext, TaskProgress, TaskRecord, TaskState
from .storage import (
    INSTALLATION_FILE,
    MANIFEST_FILE,
    load_document,
    read_installation,
    read_manifest,
    validate_installation,
    validate_manifest,
    write_installation,
    write_manifest,
)
from .layout import detect_layout
from .history import HistoryLog
from .diagnose import Diagnosis, recognize_installation, summary_lines

__all__ = [
    "AuditorError",
    "CancelledError",
    "DetectionError",
    "StorageError",
    "ValidationError",
    "CancelToken",
    "Task",
    "TaskContext",
    "TaskProgress",
    "TaskRecord",
    "TaskState",
    "INSTALLATION_FILE",
    "MANIFEST_FILE",
    "load_document",
    "read_installation",
    "read_manifest",
    "validate_installation",
    "validate_manifest",
    "write_installation",
    "write_manifest",
    "detect_layout",
    "HistoryLog",
    "Diagnosis",
    "recognize_installation",
    "summary_lines",
]
