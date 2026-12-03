"""Motor de tareas, diagnóstico y configuración de Neko Project II Bento.

Uso desde la UI:

    from engine import recognize_installation, configure_games_library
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
from .frontend_config import configure_games_library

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
    "configure_games_library",
]
