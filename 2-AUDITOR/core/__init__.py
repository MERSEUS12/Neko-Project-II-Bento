"""Núcleo administrativo de Auditor.

Este paquete reúne el registro de componentes, el estado de instalación,
la coordinación de operaciones, el diagnóstico y la resolución de versiones.
"""
from .registry import ComponentDescriptor, ComponentRegistry
from .state import InstallationState
from .operations import OperationManager
from .diagnostics import DiagnosticManager\nfrom .github_releases import GitHubReleaseProvider, NoActionsProvider, default_component_registry
from .configuration import InstallationConfigurator
from .backups import BackupManager
from .repairs import RepairManager, RepairResult, RestorePlan
from .downloads import DownloadManager
from .versioning import (
    ComponentInstallPlan,
    ExperimentalConsentRequired,
    InstallPlan,
    VersionCandidate,
    VersionResolver,
)

__all__ = [
    "ComponentDescriptor",
    "ComponentRegistry",
    "InstallationState",
    "OperationManager",
    "DiagnosticManager",\n    "GitHubReleaseProvider",\n    "NoActionsProvider",\n    "default_component_registry",
    "InstallationConfigurator",
    "BackupManager",
    "RepairManager",
    "RepairResult",
    "RestorePlan",
    "DownloadManager",
    "ComponentInstallPlan",
    "ExperimentalConsentRequired",
    "InstallPlan",
    "VersionCandidate",
    "VersionResolver",
]
