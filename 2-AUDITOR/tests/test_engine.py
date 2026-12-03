"""Tests de la Fase 1 del motor de Auditor.

Cubre los criterios de la especificación:
- Instalación incompleta → diagnostica (sin modificar nada).
- Reiniciar Auditor → reconoce la instalación existente.
- Juegos externos → conserva la ruta original.
- manifest.json corrupto/inválido → hallazgo, nunca excepción ni escritura.
- Tareas: éxito, fallo tipado y cancelación segura.
- Historial: qué / cuándo / por qué / cómo revertir.
"""
import json
import struct
import tempfile
import threading
import time
import unittest
from pathlib import Path

from engine import (
    AuditorError,
    HistoryLog,
    Task,
    TaskState,
    ValidationError,
    detect_layout,
    recognize_installation,
    read_manifest,
    summary_lines,
    validate_manifest,
    write_installation,
    write_manifest,
)


def write_pe(path: Path) -> None:
    """Archivo mínimo con firmas MZ/PE (misma técnica que test_auditor.py)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    data = bytearray(0x100)
    data[0:2] = b"MZ"
    struct.pack_into("<I", data, 0x3C, 0x40)
    data[0x40:0x44] = b"PE\0\0"
    path.write_bytes(data)


def snapshot(root: Path) -> list[str]:
    return sorted(str(p.relative_to(root)) for p in root.rglob("*"))


class EngineTestCase(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name) / "Bento"
        self.root.mkdir(parents=True)
        self.external = Path(tempfile.mkdtemp())  # carpeta de juegos externa

    def tearDown(self):
        self.temp.cleanup()
        import shutil
        shutil.rmtree(self.external, ignore_errors=True)

    def make_legacy_install(self, games: Path | None = None) -> dict:
        """Instalación legacy completa: Emulador + 1-FRONTED + config."""
        games = games if games is not None else self.external
        emulator = self.root / "Emulador" / "NP21kai_windows.exe"
        write_pe(emulator)
        (emulator.parent / "np21.ini").write_text("[NekoProjectII]\n", encoding="utf-8")
        frontend = self.root / "1-FRONTED"
        frontend.mkdir(parents=True, exist_ok=True)
        (frontend / "iniciar_pc98.bat").write_text("@echo off\n", encoding="utf-8")
        (frontend / "config.json").write_text(
            json.dumps({"emulador": str(emulator), "carpeta_juegos": str(games)}),
            encoding="utf-8",
        )
        if not games.is_dir():
            games.mkdir(parents=True, exist_ok=True)
        return {"emulator": emulator, "frontend": frontend, "games": games}

    @staticmethod
    def valid_manifest() -> dict:
        return {
            "schema_version": 1,
            "components": [
                {
                    "id": "emulator",
                    "version": "0.86.0.22",
                    "channel": "stable",
                    "repository": "https://github.com/MERSEUS12/NP2kai-v2.git",
                    "hash": "sha256:" + "0" * 64,
                    "dependencies": [],
                    "installed_at": "2026-12-02T00:00:00+00:00",
                    "origin": "local",
                }
            ],
        }

    @staticmethod
    def valid_installation(root: Path, games: Path, emulator: Path, entry: Path) -> dict:
        return {
            "schema_version": 1,
            "root": str(root),
            "games_path": str(games),
            "emulator_executable": str(emulator),
            "frontend_entry": str(entry),
            "layout": "legacy",
            "preferences": {},
            "created_at": "2026-12-02T00:00:00+00:00",
        }


class RecognitionTests(EngineTestCase):
    def test_empty_root_is_not_installed_and_unchanged(self):
        before = snapshot(self.root)
        diagnosis = recognize_installation(self.root)
        self.assertEqual(diagnosis.status, "not_installed")
        self.assertFalse(diagnosis.recognized)
        self.assertEqual(before, snapshot(self.root))
        self.assertTrue(diagnosis.read_only)

    def test_missing_root_is_error_not_crash(self):
        diagnosis = recognize_installation(self.root / "no-existe")
        self.assertEqual(diagnosis.status, "error")
        self.assertTrue(any(f["level"] == "error" for f in diagnosis.findings))

    def test_incomplete_installation_is_diagnosed(self):
        frontend = self.root / "1-FRONTED"
        frontend.mkdir()
        (frontend / "iniciar_pc98.bat").write_text("@echo off\n", encoding="utf-8")
        before = snapshot(self.root)
        diagnosis = recognize_installation(self.root)
        self.assertEqual(diagnosis.status, "incomplete")
        self.assertFalse(diagnosis.recognized)
        # Diagnóstico concreto: falta el emulador.
        self.assertTrue(any("NP21" in f["message"] or "emulador" in f["message"].lower()
                            for f in diagnosis.findings))
        # Solo lectura: nada cambió en disco.
        self.assertEqual(before, snapshot(self.root))

    def test_restart_recognizes_existing_installation(self):
        paths = self.make_legacy_install()
        write_manifest(self.root, self.valid_manifest())
        write_installation(
            self.root,
            self.valid_installation(self.root, paths["games"],
                                    paths["emulator"],
                                    paths["frontend"] / "iniciar_pc98.bat"),
        )
        # "Reinicio": diagnóstico nuevo, sin estado en memoria.
        diagnosis = recognize_installation(self.root)
        self.assertTrue(diagnosis.recognized)
        self.assertIn(diagnosis.status, ("ready", "ready_with_warnings"))
        self.assertEqual(diagnosis.manifest["components"][0]["id"], "emulator")
        self.assertEqual(diagnosis.installation["layout"], "legacy")

    def test_external_games_path_is_preserved(self):
        paths = self.make_legacy_install(games=self.external)
        write_manifest(self.root, self.valid_manifest())
        write_installation(
            self.root,
            self.valid_installation(self.root, paths["games"],
                                    paths["emulator"],
                                    paths["frontend"] / "iniciar_pc98.bat"),
        )
        diagnosis = recognize_installation(self.root)
        # La ruta externa se conserva tal cual (fuera de la raíz).
        self.assertEqual(diagnosis.games_path, str(self.external))
        self.assertFalse(str(self.external).startswith(str(self.root)))

    def test_corrupt_manifest_is_finding_not_crash(self):
        paths = self.make_legacy_install()
        (self.root / "manifest.json").write_text("{invalid", encoding="utf-8")
        write_installation(
            self.root,
            self.valid_installation(self.root, paths["games"],
                                    paths["emulator"],
                                    paths["frontend"] / "iniciar_pc98.bat"),
        )
        diagnosis = recognize_installation(self.root)
        self.assertFalse(diagnosis.recognized)
        self.assertIsNone(diagnosis.manifest)
        self.assertTrue(any("manifest.json" in f["message"] for f in diagnosis.findings))

    def test_summary_lists_expected_blocks(self):
        self.make_legacy_install()
        lines = summary_lines(recognize_installation(self.root))
        joined = "\n".join(lines)
        for expected in ("Frontend", "Emulador", "Configuración INI",
                         "Biblioteca de juegos", "Instalación preparada"):
            self.assertIn(expected, joined)


class LayoutTests(EngineTestCase):
    def test_detects_bento_layout(self):
        entry = self.root / "1-FRONTEND" / "frontend" / "iniciar_pc98.bat"
        entry.parent.mkdir(parents=True)
        entry.write_text("@echo off\n", encoding="utf-8")
        (self.root / "3-EMULATOR").mkdir()
        layout = detect_layout(self.root)
        self.assertEqual(layout["kind"], "bento")
        self.assertEqual(layout["frontend_entry"], entry)

    def test_detects_legacy_layout(self):
        self.make_legacy_install()
        layout = detect_layout(self.root)
        self.assertEqual(layout["kind"], "legacy")

    def test_detects_packaged_electron_frontend_layout(self):
        entry = self.root / "1-FRONTEND" / "resources" / "frontend" / "iniciar_pc98.bat"
        entry.parent.mkdir(parents=True)
        entry.write_text("@echo off\\n", encoding="utf-8")
        layout = detect_layout(self.root)
        self.assertEqual(layout["kind"], "bento")
        self.assertEqual(layout["frontend_entry"], entry)

    def test_unknown_layout(self):
        layout = detect_layout(self.root)
        self.assertEqual(layout["kind"], "unknown")


class StorageTests(EngineTestCase):
    def test_invalid_manifest_is_rejected_without_writing(self):
        bad = self.valid_manifest()
        bad["components"][0]["channel"] = "beta"
        with self.assertRaises(ValidationError):
            write_manifest(self.root, bad)
        self.assertFalse((self.root / "manifest.json").exists())

    def test_manifest_validation_lists_errors(self):
        errors = validate_manifest({"schema_version": 2, "components": []})
        self.assertTrue(any("schema_version" in e for e in errors))

    def test_write_manifest_creates_backup_on_rewrite(self):
        write_manifest(self.root, self.valid_manifest())
        changed = self.valid_manifest()
        changed["components"][0]["version"] = "0.87.0"
        write_manifest(self.root, changed)
        backups = list(self.root.glob("manifest.json.bak-*"))
        self.assertEqual(len(backups), 1)
        # El backup conserva la versión anterior.
        old = json.loads(backups[0].read_text(encoding="utf-8"))
        self.assertEqual(old["components"][0]["version"], "0.86.0.22")
        # Y el archivo vigente tiene la nueva.
        current = read_manifest(self.root)["data"]
        self.assertEqual(current["components"][0]["version"], "0.87.0")


class TaskTests(unittest.TestCase):
    def test_task_succeeds_and_reports_progress(self):
        seen = []
        task = Task("demo", lambda ctx: [ctx.step(f"paso {i}", current=i + 1, total=3)
                                         for i in range(3)],
                    on_update=seen.append)
        record = task.run()
        self.assertEqual(record.state, TaskState.SUCCEEDED)
        self.assertEqual(record.progress.current, 3)
        self.assertEqual(record.progress.total, 3)
        self.assertIsNone(record.error)
        self.assertTrue(seen)  # la UI recibió actualizaciones

    def test_task_cancel_mid_run_is_safe(self):
        started = threading.Event()
        proceeded = threading.Event()

        def work(ctx):
            ctx.step("iniciando", current=0, total=10)
            started.set()
            for i in range(1000):
                ctx.check_cancel()          # paso cooperativo
                proceeded.set()
                time.sleep(0.01)
            ctx.step("terminado", current=10, total=10)

        task = Task("largo", work)
        task.start()
        self.assertTrue(started.wait(timeout=5))
        task.cancel()
        self.assertTrue(task.join(timeout=5))
        self.assertEqual(task.state, TaskState.CANCELLED)
        self.assertEqual(task.record.error["code"], "cancelled")
        self.assertIsNotNone(task.record.finished_at)

    def test_task_failure_captures_typed_error(self):
        def boom(ctx):
            raise AuditorError("fallo controlado", detail="x")

        record = Task("fallo", boom).run()
        self.assertEqual(record.state, TaskState.FAILED)
        self.assertEqual(record.error["code"], "auditor_error")

    def test_unexpected_exception_becomes_failed_state(self):
        record = Task("raro", lambda ctx: 1 / 0).run()
        self.assertEqual(record.state, TaskState.FAILED)
        self.assertEqual(record.error["code"], "unexpected")
        self.assertEqual(record.error["detail"], "ZeroDivisionError")

    def test_record_is_serializable_for_the_ui(self):
        record = Task("json", lambda ctx: ctx.step("ok")).run()
        payload = json.dumps(record.to_dict())
        self.assertIn("succeeded", payload)


class HistoryTests(unittest.TestCase):
    def test_records_what_when_why_revert(self):
        log = HistoryLog(None)
        record = log.append(
            "respaldo de np21.ini",
            "antes de integrar la instalación manual",
            revert="copiar np21.ini.bak de vuelta",
        )
        self.assertEqual(record["what"], "respaldo de np21.ini")
        self.assertIn("when", record)
        self.assertEqual(record["why"], "antes de integrar la instalación manual")
        self.assertEqual(record["revert"], "copiar np21.ini.bak de vuelta")
        self.assertEqual(log.tail(1)[0]["result"], "ok")

    def test_history_persists_as_jsonl(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "logs" / "operations.jsonl"
            log = HistoryLog(path)
            log.append("creación de manifest.json", "instalación automática")
            lines = path.read_text(encoding="utf-8").strip().splitlines()
            self.assertEqual(len(lines), 1)
            parsed = json.loads(lines[0])
            self.assertEqual(parsed["what"], "creación de manifest.json")


if __name__ == "__main__":
    unittest.main()
