import json
import os
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
SOURCE_LAUNCHER = ROOT / "frontend" / "iniciar_pc98.bat"


class FrontendRuntimeTests(unittest.TestCase):
    def load_backend(self, frontend_dir, data_dir):
        launcher = frontend_dir / "iniciar_pc98.bat"
        shutil.copy2(SOURCE_LAUNCHER, launcher)
        source = launcher.read_text(encoding="utf-8")
        python_source = "\n".join(source.splitlines()[1:])
        namespace = {"__name__": "frontend_backend_test", "__file__": str(launcher)}
        with patch.dict(os.environ, {"PC98_DATA_DIR": str(data_dir)}):
            exec(compile(python_source, str(launcher), "exec"), namespace)
        return namespace

    def test_existing_writable_data_is_migrated_to_user_profile(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            frontend = root / "frontend"
            frontend.mkdir()
            (frontend / "datos.json").write_text('{"fav":["legacy-game"]}', encoding="utf-8")
            (frontend / "crt_control.json").write_text('{"brightness":125}', encoding="utf-8")
            runtime = frontend / "runtime"
            runtime.mkdir()
            (runtime / "np2-fps.json").write_text('{"fps":60}', encoding="utf-8")
            data_dir = root / "user-data"

            ns = self.load_backend(frontend, data_dir)

            self.assertEqual(Path(ns["DB_PATH"]).parent, data_dir)
            self.assertEqual(json.loads(Path(ns["DB_PATH"]).read_text(encoding="utf-8"))["fav"], ["legacy-game"])
            self.assertEqual(json.loads(Path(ns["CRT_CONTROL_PATH"]).read_text(encoding="utf-8"))["brightness"], 125)
            self.assertEqual(json.loads(Path(ns["FPS_STATS_PATH"]).read_text(encoding="utf-8"))["fps"], 60)
            self.assertTrue((frontend / "datos.json").exists(), "Migration must preserve the original file")


    def test_port_selection_skips_an_already_used_port(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            frontend = root / "frontend"
            frontend.mkdir()
            ns = self.load_backend(frontend, root / "user-data")

            class FakeServer:
                def __init__(self, address, handler):
                    if address[1] == 8098:
                        raise OSError(10048, "address already in use")
                    self.server_address = address

            with patch.dict(ns, {"ThreadingHTTPServer": FakeServer}):
                server, port = ns["create_local_server"](object(), 8098)

            self.assertEqual(port, 8099)
            self.assertEqual(server.server_address, ("127.0.0.1", 8099))

    def test_port_selection_skips_a_denied_configured_port(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            frontend = root / "frontend"
            frontend.mkdir()
            ns = self.load_backend(frontend, root / "user-data")

            class FakeServer:
                def __init__(self, address, handler):
                    if address[1] == 8098:
                        raise PermissionError(13, "access denied")
                    self.server_address = address

            with patch.dict(ns, {"ThreadingHTTPServer": FakeServer}):
                server, port = ns["create_local_server"](object(), 8098)

            self.assertEqual(port, 8099)
            self.assertEqual(server.server_address, ("127.0.0.1", 8099))


if __name__ == "__main__":
    unittest.main()
