"""Registro tipado de los componentes administrados por Auditor."""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Iterable

from engine.errors import ValidationError


@dataclass(frozen=True)
class ComponentDescriptor:
    """Identidad y dependencias declarativas de un componente.

    La procedencia y los artefactos se resuelven en VersionResolver; el
    registro no consulta GitHub ni inicia instalaciones.
    """

    id: str
    display_name: str
    repository: str | None = None
    dependencies: tuple[str, ...] = field(default_factory=tuple)

    def __post_init__(self) -> None:
        if not isinstance(self.id, str) or not self.id.strip():
            raise ValidationError("El identificador del componente es obligatorio.")
        if not isinstance(self.display_name, str) or not self.display_name.strip():
            raise ValidationError("El nombre visible del componente es obligatorio.")
        if self.repository is not None and (
            not isinstance(self.repository, str)
            or self.repository.count("/") != 1
            or any(not part.strip() for part in self.repository.split("/"))
        ):
            raise ValidationError(
                "El repositorio debe usar el formato propietario/repositorio."
            )
        if isinstance(self.dependencies, str):
            raise ValidationError("dependencies debe ser una colección de identificadores.")
        normalized = tuple(self.dependencies)
        if any(not isinstance(item, str) or not item.strip() for item in normalized):
            raise ValidationError("Las dependencias deben ser identificadores no vacíos.")
        if self.id in normalized:
            raise ValidationError(f"El componente {self.id!r} no puede depender de sí mismo.")
        if len(set(normalized)) != len(normalized):
            raise ValidationError(f"El componente {self.id!r} repite dependencias.")
        object.__setattr__(self, "dependencies", normalized)


class ComponentRegistry:
    """Registro en memoria con validación de referencias y ciclos."""

    def __init__(self, components: Iterable[ComponentDescriptor] = ()) -> None:
        self._components: dict[str, ComponentDescriptor] = {}
        for component in components:
            if not isinstance(component, ComponentDescriptor):
                raise ValidationError("Solo se pueden registrar ComponentDescriptor.")
            if component.id in self._components:
                raise ValidationError(f"El componente {component.id!r} ya está registrado.")
            self._components[component.id] = component
        self.validate_dependencies()

    def register(self, component: ComponentDescriptor) -> None:
        if not isinstance(component, ComponentDescriptor):
            raise ValidationError("Solo se pueden registrar ComponentDescriptor.")
        if component.id in self._components:
            raise ValidationError(f"El componente {component.id!r} ya está registrado.")
        self._components[component.id] = component
        try:
            self.validate_dependencies()
        except Exception:
            del self._components[component.id]
            raise

    def get(self, component_id: str) -> ComponentDescriptor | None:
        return self._components.get(component_id)

    def require(self, component_id: str) -> ComponentDescriptor:
        component = self.get(component_id)
        if component is None:
            raise ValidationError(f"Componente desconocido: {component_id!r}.")
        return component

    def list(self) -> tuple[ComponentDescriptor, ...]:
        return tuple(self._components[key] for key in sorted(self._components))

    def dependency_order(self, component_ids: Iterable[str] | None = None) -> tuple[str, ...]:
        """Devuelve el cierre de dependencias, con dependencias antes del consumidor."""
        selected = set(component_ids if component_ids is not None else self._components)
        unknown = selected.difference(self._components)
        if unknown:
            raise ValidationError("Componentes desconocidos: " + ", ".join(sorted(unknown)))

        ordered: list[str] = []
        visiting: set[str] = set()
        visited: set[str] = set()

        def visit(component_id: str) -> None:
            if component_id in visited:
                return
            if component_id in visiting:
                raise ValidationError(f"Se detectó un ciclo de dependencias en {component_id!r}.")
            visiting.add(component_id)
            component = self._components[component_id]
            for dependency in component.dependencies:
                if dependency not in self._components:
                    raise ValidationError(
                        f"{component_id!r} depende del componente no registrado {dependency!r}."
                    )
                visit(dependency)
            visiting.remove(component_id)
            visited.add(component_id)
            ordered.append(component_id)

        for component_id in sorted(selected):
            visit(component_id)
        return tuple(ordered)

    def validate_dependencies(self) -> None:
        self.dependency_order()
