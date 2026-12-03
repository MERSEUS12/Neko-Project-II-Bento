"""Pruebas del gestor de descargas sin acceso de red."""
import hashlib
import io
import tempfile
import unittest
from pathlib import Path

from core.downloads import DownloadManager
from core.versioning import VersionCandidate
from engine.errors import CancelledError, ValidationError


PAYLOAD = b"artifact-content"


def candidate(*, asset_name="component.zip", digest=None):
    return VersionCandidate(
        component_id="emulator",
        version="1.2.0",
        channel="stable",
        source="github_releases",
        repository="MERSEUS12/NP2kai",
        asset_name=asset_name,
        download_url="https://github.com/example/repo/releases/download/v1.2.0/component.zip",
        sha256=digest or hashlib.sha256(PAYLOAD).hexdigest(),
    )


class FakeResponse:
    def __init__(self, payload, content_length=None):
        self._stream = io.BytesIO(payload)
        self.headers = {}
        if content_length is not None:
            self.headers["Content-Length"] = str(content_length)

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        self._stream.close()

    def read(self, size=-1):
        return self._stream.read(size)


class FakeContext:
    def __init__(self, cancel_after=None):
        self.calls = 0
        self.cancel_after = cancel_after
        self.progress = []

    def check_cancel(self):
        self.calls += 1
        if self.cancel_after is not None and self.calls > self.cancel_after:
            raise CancelledError("cancelled")

    def step(self, message, *, current=None, total=None):
        self.progress.append((message, current, total))


class DownloadManagerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.destination = Path(self.temp.name)
        self.open_calls = []

    def tearDown(self):
        self.temp.cleanup()

    def manager(self, payload=PAYLOAD, content_length=None):
        def opener(request, timeout):
            self.open_calls.append((request.full_url, timeout))
            return FakeResponse(payload, content_length)
        return DownloadManager(opener=opener, chunk_size=4)

    def test_downloads_and_verifies_before_publishing_file(self):
        manager = self.manager(content_length=len(PAYLOAD))
        result = manager.download(candidate(), self.destination)

        self.assertEqual(result.read_bytes(), PAYLOAD)
        self.assertEqual(result.name, "component.zip")
        self.assertEqual(len(self.open_calls), 1)
        self.assertEqual(list(self.destination.glob("*.part")), [])

    def test_hash_mismatch_removes_temporary_file(self):
        manager = self.manager()
        with self.assertRaises(ValidationError):
            manager.download(candidate(digest="0" * 64), self.destination)

        self.assertFalse((self.destination / "component.zip").exists())
        self.assertEqual(list(self.destination.iterdir()), [])

    def test_incomplete_content_length_is_rejected(self):
        manager = self.manager(content_length=len(PAYLOAD) + 10)
        with self.assertRaises(ValidationError):
            manager.download(candidate(), self.destination)

        self.assertEqual(list(self.destination.iterdir()), [])

    def test_unsafe_asset_name_is_rejected_before_network_access(self):
        manager = self.manager()
        with self.assertRaises(ValidationError):
            manager.download(candidate(asset_name="../outside.zip"), self.destination)

        self.assertEqual(self.open_calls, [])
        self.assertEqual(list(self.destination.iterdir()), [])

    def test_existing_file_is_never_overwritten(self):
        target = self.destination / "component.zip"
        target.write_bytes(b"user-data")
        manager = self.manager()

        with self.assertRaises(FileExistsError):
            manager.download(candidate(), self.destination)

        self.assertEqual(target.read_bytes(), b"user-data")
        self.assertEqual(self.open_calls, [])

    def test_cancellation_removes_partial_download(self):
        manager = self.manager()
        context = FakeContext(cancel_after=1)

        with self.assertRaises(CancelledError):
            manager.download(candidate(), self.destination, context=context)

        self.assertEqual(list(self.destination.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
