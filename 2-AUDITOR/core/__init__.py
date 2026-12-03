"""Núcleo administrativo de Auditor.

Reúne el registro de componentes, descargas verificadas, instalación segura,
respaldos, diagnóstico y resolución de versiones.
"""
from .registry import ComponentDescriptor, ComponentRegistry
from .state import InstallationState
from .operations import OperationManager
from .diagnostics import DiagnosticManager
from .github_releases import GitHubReleaseProvider, NoActionsProvider, default_component_registry
from .configuration import InstallationConfigurator
from .backups import BackupManager
from .repairs import RepairManager, RepairResult, RestorePlan
from .downloads import DownloadManager
from .installer import ComponentInstaller
from .versioning import (
    ComponentInstallPlan, ExperimentalConsentRequired, InstallPlan,
    VersionCandidate, VersionResolver,
)

__all__ = [
    "ComponentDescriptor", "ComponentRegistry", "InstallationState",
    "OperationManager", "DiagnosticManager", "GitHubReleaseProvider",
    "NoActionsProvider", "default_component_registry", "InstallationConfigurator",
    "BackupManager", "RepairManager", "RepairResult", "RestorePlan",
    "DownloadManager", "ComponentInstaller", "ComponentInstallPlan",
    "ExperimentalConsentRequired", "InstallPlan", "VersionCandidate",
    "VersionResolver",
]
