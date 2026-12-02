# Licencias — Neko Project II Bento

Inventario real de los archivos de licencia presentes en la integración
(búsqueda 2026-12-02). **No se reescribió ni se relicenció nada.**

## Por módulo

| Módulo | Licencia | Archivos |
|---|---|---|
| `3-EMULATOR` (NP2kai) | ver texto | `LICENSE` + `LICENSES/` (13 licencias de componentes) |
| `1-FRONTEND` (frontend-overlay) | ver texto | `LICENSE` (raíz del repo de origen) |
| `2-AUDITOR` | hereda la del repo de origen | `frontend-overlay/LICENSE` |
| `4-OVERLAY` (GamingOverlayHost) | **sin LICENSE propio en el repo de origen** | — |
| `1-FRONTEND/electron` | `package.json` declara `MIT` | — |

## Licencias de componentes del emulador (`3-EMULATOR/LICENSES/`)

```
LICENSE.TXT          (principal NP2kai)
LICENSE-ZLIB.TXT     (zlib)
LICENSE-C86CTL.TXT
LICENSE-GA1280A.TXT
LICENSE-GD54XX.TXT
LICENSE-I386C.TXT    / LICENSE-I386C-FPU.TXT / LICENSE-I386C-SIMD.TXT
LICENSE-LGY98.TXT
LICENSE-LIO.TXT
LICENSE-SCCI.TXT
LICENSE-TGUI9680.TXT
```

## Advertencias

1. **`4-OVERLAY` no tiene LICENSE.** El repo de origen
   (`MERSEUS12/GamingOverlayHost`) no incluye uno. Antes de cualquier
   publicación hay que decidir la licencia con el propietario.
2. `prueba-local\NEC PC-98 FRONTED\` (app empaquetada, **no incluida** en el
   Bento) contiene `LICENSE` + `LICENSES.chromium.html` de Electron/Chromium
   — aplica solo al binario empaquetado.
3. El frontend `package.json` declara `MIT`; el texto completo está en el
   `LICENSE` del repo de origen (copiado en `1-FRONTEND/`).
4. Las rutas absolutas en `config.json` y el PDF de documentación no tienen
   licencia asociada (documentación propia).
