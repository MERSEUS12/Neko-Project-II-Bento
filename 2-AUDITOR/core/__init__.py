"""Núcleo administrativo de Auditor.

Este paquete reúne el registro de componentes, el estado de instalación y
la coordinación de operaciones. No realiza descargas ni modifica archivos.
"""
from .registry import ComponentDescriptor, ComponentRegistry
from .state import InstallationState
from .operations import OperationManager

__all__ = [
    "ComponentDescriptor",
    "ComponentRegistry",
    "InstallationState",
    "OperationManager",
]
