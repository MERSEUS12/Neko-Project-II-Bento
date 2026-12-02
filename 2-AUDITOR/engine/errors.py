"""Errores tipados del motor de Auditor.

Todo error que sale del motor tiene código, mensaje y detalle para que la
interfaz (Electron, en F2) pueda mostrarlo sin interpretar texto libre.
"""
from __future__ import annotations


class AuditorError(Exception):
    """Base de todos los errores del motor."""

    code = "auditor_error"

    def __init__(self, message: str, *, detail=None):
        super().__init__(message)
        self.message = message
        self.detail = detail

    def to_dict(self) -> dict:
        return {"code": self.code, "message": self.message, "detail": self.detail}


class CancelledError(AuditorError):
    """El usuario canceló la operación de forma segura."""

    code = "cancelled"


class ValidationError(AuditorError):
    """Un documento (manifest.json / installation.json) no es válido.

    Nunca se escribe un documento inválido: la operación se aborta antes.
    """

    code = "validation"


class StorageError(AuditorError):
    """Fallo de lectura/escritura en disco (permisos, espacio, etc.)."""

    code = "storage"


class DetectionError(AuditorError):
    """La detección/diagnóstico no puede completarse."""

    code = "detection"
