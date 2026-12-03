"""Núcleo administrativo de Auditor.

Este paquete reúne el registro de componentes, el estado de instalación,
la coordinación de operaciones y el adaptador del diagnóstico existente.
"""
from .registry import ComponentDescriptor, ComponentRegistry
from .state import InstallationState
from .operations import OperationManager
from .diagnostics import DiagnosticManager

__all__ = [
    "ComponentDescriptor",
    "ComponentRegistry",
    "InstallationState",
    "OperationManager",
    "DiagnosticManager",
]
