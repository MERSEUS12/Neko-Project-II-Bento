"""Descarga y verificación de artefactos; no instala ni modifica componentes."""
from __future__ import annotations

import hashlib
import os
import tempfile
from pathlib import Path
from typing import Callable
from urllib.request import Request, urlopen

from engine.errors import ValidationError

from .versioning import VersionCandidate


class DownloadManager:
    """Descarga un candidato a una carpeta de staging y valida su SHA-256.

    El archivo final solo aparece después de completar y verificar la descarga.
    No extrae ZIP, no reemplaza archivos existentes y no inicia instalaciones.
    """

    def __init__(
        self,
        *,
        opener: Callable = urlopen,
        timeout: float = 30.0,
        chunk_size: int = 1024 * 1024,
    ) -> None:
        if timeout <= 0:
            raise ValidationError("El timeout de descarga debe ser positivo.")
        if chunk_size <= 0:
            raise ValidationError("El tamaño de bloque debe ser positivo.")
        self._opener = opener
        self._timeout = timeout
        self._chunk_size = chunk_size

    @staticmethod
    def _safe_asset_name(candidate: VersionCandidate) -> str:
        if not isinstance(candidate, VersionCandidate):
            raise ValidationError("El candidato de descarga no es válido.")
        name = candidate.asset_name
        if (
            not isinstance(name, str)
            or not name.strip()
            or name in (".", "..")
            or "/" in name
            or "\\" in name
            or "\x00" in name
        ):
            raise ValidationError("El nombre del artefacto no es un nombre de archivo seguro.")
        return name

    @staticmethod
    def _check_cancel(context) -> None:
        if context is not None:
            context.check_cancel()

    def download(
        self,
        candidate: VersionCandidate,
        destination_dir: str | Path,
        *,
        context=None,
    ) -> Path:
        """Descarga y verifica el candidato; devuelve la ruta del archivo validado."""
        asset_name = self._safe_asset_name(candidate)
        destination = Path(destination_dir)
        destination.mkdir(parents=True, exist_ok=True)
        final_path = destination / asset_name
        if final_path.exists():
            raise FileExistsError(f"El archivo de destino ya existe: {final_path}")

        request = Request(
            candidate.download_url,
            headers={"User-Agent": "Neko-Project-II-Bento-Auditor"},
        )
        temporary_path: Path | None = None
        digest = hashlib.sha256()
        downloaded = 0

        try:
            with self._opener(request, timeout=self._timeout) as response:
                raw_length = response.headers.get("Content-Length")
                try:
                    expected_length = int(raw_length) if raw_length is not None else 0
                except (TypeError, ValueError):
                    expected_length = 0
                if expected_length < 0:
                    expected_length = 0

                with tempfile.NamedTemporaryFile(
                    mode="wb",
                    prefix=f".{asset_name}.",
                    suffix=".part",
                    dir=destination,
                    delete=False,
                ) as output:
                    temporary_path = Path(output.name)
                    while True:
                        self._check_cancel(context)
                        chunk = response.read(self._chunk_size)
                        if not chunk:
                            break
                        output.write(chunk)
                        digest.update(chunk)
                        downloaded += len(chunk)
                        if context is not None:
                            context.step(
                                "Descargando y verificando artefacto",
                                current=downloaded,
                                total=expected_length,
                            )
                    output.flush()
                    os.fsync(output.fileno())

            self._check_cancel(context)
            if expected_length and downloaded != expected_length:
                raise ValidationError(
                    "La descarga está incompleta: el tamaño recibido no coincide "
                    "con Content-Length."
                )
            if digest.hexdigest() != candidate.sha256:
                raise ValidationError("El SHA-256 del artefacto no coincide con el manifiesto.")

            # os.rename es atómico dentro del mismo directorio y en Windows no
            # reemplaza un destino que haya aparecido durante la descarga.
            os.rename(temporary_path, final_path)
            temporary_path = None
            return final_path
        finally:
            if temporary_path is not None:
                try:
                    temporary_path.unlink(missing_ok=True)
                except OSError:
                    pass
