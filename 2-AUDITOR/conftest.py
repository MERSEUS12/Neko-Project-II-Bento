"""Asegura que la raíz de 2-AUDITOR esté en sys.path para los tests.

Permite tanto `python -m pytest` como `pytest` desde cualquier sitio.
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
