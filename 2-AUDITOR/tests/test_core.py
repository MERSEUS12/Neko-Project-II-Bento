"""Pruebas del núcleo administrativo de Auditor."""
import unittest
from pathlib import Path
from unittest.mock import patch

from core import (
    ComponentDescriptor,
    ComponentRegistry,
    DiagnosticManager,
    InstallationState,
    OperationManager,
)
from engine.errors import ValidationError
from engine.tasks import TaskState


class ComponentRegistryTests(unittest.TestCase):
    def test_dependency_order_places_dependencies_first(self):
        registry = ComponentRegistry([
            ComponentDescriptor("frontend", "Frontend", dependencies=("shared",)),
            ComponentDescriptor("shared", "Shared"),
            ComponentDescriptor("emulator", "Emulator", dependencies=("shared",)),
        ])
        self.assertEqual(
            registry.dependency_order(("frontend", "emulator")),
            ("shared", "emulator", "frontend"),
        )

    def test_missing_dependency_is_rejected(self):
        with self.assertRaises(ValidationError):
            ComponentRegistry([
                ComponentDescriptor("frontend", "Frontend", dependencies=("missing",))
            ])

    def test_self_dependency_is_rejected(self):
        with self.assertRaises(ValidationError):
            ComponentDescriptor("base", "Base", dependencies=("base",))

    def test_duplicate_id_is_rejected(self):
        registry = ComponentRegistry([ComponentDescriptor("frontend", "Frontend")])
        with self.assertRaises(ValidationError):
            registry.register(ComponentDescriptor("frontend", "Another frontend"))


class InstallationStateTests(unittest.TestCase):
    def test_from_diagnosis_preserves_external_games_path(self):
        state = InstallationState.from_diagnosis({
            "root": "C:/Bento",
            "layout": "bento",
            "recognized": True,
            "status": "ready",
            "games_path": "D:/PC98/Games",
            "audit": {"components": {"emulator": {"status": "detected"}}},
            "manifest": {"components": []},
            "findings": [],
        })
        self.assertEqual(state.games_path, "D:/PC98/Games")
        self.assertEqual(state.components["emulator"]["status"], "detected")
        self.assertTrue(state.recognized)

    def test_invalid_state_is_rejected(self):
        with self.assertRaises(ValidationError):
            InstallationState(root="C:/Bento", status="installing")


class DiagnosticManagerTests(unittest.TestCase):
    @patch("core.diagnostics.recognize_installation")
    def test_inspect_adapts_real_diagnosis_and_preserves_game_path(self, recognize):
        recognize.return_value = {
            "root": "C:/Bento",
            "layout": "bento",
            "recognized": True,
            "status": "ready",
            "games_path": "D:/PC98/Games",
            "audit": {"components": {"emulator": {"status": "detected"}}},
            "manifest": {"components": []},
            "findings": [],
        }

        state = DiagnosticManager().inspect("C:/Bento")

        recognize.assert_called_once()
        self.assertEqual(state.root, str(Path("C:/Bento")) )
        self.assertEqual(state.games_path, "D:/PC98/Games")
        self.assertEqual(state.components["emulator"]["status"], "detected")

    def test_empty_root_is_rejected(self):
        with self.assertRaises(ValidationError):
            DiagnosticManager().inspect("   ")


class OperationManagerTests(unittest.TestCase):
    def test_runs_existing_task_engine_and_records_result(self):
        manager = OperationManager()
        task = manager.submit("diagnóstico", lambda ctx: ctx.step("Comprobando"))
        record = manager.run(task.record.id)
        self.assertEqual(record.state, TaskState.SUCCEEDED)
        self.assertIsNone(manager.get(task.record.id).result)

    def test_unknown_operation_is_rejected(self):
        manager = OperationManager()
        with self.assertRaises(ValidationError):
            manager.run("does-not-exist")

    def test_cancel_pending_operation(self):
        manager = OperationManager()
        task = manager.submit("pendiente", lambda ctx: "no ejecutar")
        self.assertTrue(manager.cancel(task.record.id))
        record = task.run()
        self.assertEqual(record.state, TaskState.CANCELLED)


if __name__ == "__main__":
    unittest.main()
