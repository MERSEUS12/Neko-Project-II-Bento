# Fase 2 — Clasificación de componentes

Fecha: 2026-12-02. Criterio: qué es **obligatorio** para que el producto
funcione, qué es **compartido**, y qué queda **fuera** (independiente).

## OBLIGATORIOS (el producto no funciona sin ellos)

| Componente | Por qué |
|---|---|
| `3-EMULATOR` (NP2kai fork) | motor de emulación; exporta la fotograma |
| `4-OVERLAY` (GamingOverlayHost) | contiene al emulador, aplica CRT, panel WebView2 |
| `1-FRONTEND/frontend` (biblioteca + backend Python) | lanzamiento de juegos, biblioteca, control CRT |
| `1-FRONTEND/electron` (shell) | ventana "NEC PC-98 Emulador" (packaging) |

## COMPARTIDOS (apoyan a los obligatorios)

| Componente | Por qué |
|---|---|
| `5-SHARED/contracts.md` | contratos verificados entre módulos |
| `6-TOOLS` | scripts de build heredados (`compilar-np2kai.cmd`, `construir-overlay.ps1`, ...) |
| `7-DOCS` | arquitectura, build, pruebas, licencias, PDF del Auditor |
| `8-TESTS` | harness manual + opencode |
| `manifest/` | procedencia y dependencias |
| `.github/workflows/` | CI heredada de los 3 repos con git |

## EN DESARROLLO (integrado, aún no es obligatorio)

| Componente | Estado |
|---|---|
| `2-AUDITOR` | fase 1 (solo lectura) funcional con 6/6 tests; la spec completa (instalador, updater, rollback) está pendiente |

## INDEPENDIENTES — **NO incluidos** (evaluación aparte, decisión del propietario)

| Proyecto | Motivo de la exclusión |
|---|---|
| NP2Debug Next | proyecto independiente; no automatizar su inclusión |
| Vulkan (experimental) | independiente; no automatizar su inclusión |
| Macross Delta | independiente; no automatizar su inclusión |
| ImHex | independiente; no automatizar su inclusión |

> No se encontró ninguno de estos proyectos dentro de
> `E:\LABORATORIA IA\CONTENEDOR OVERLEY` en el inventario (búsqueda por
> nombre: `np2debug|vulkan|macross|imhex|delta|debug` → 0 resultados), así
> que no había nada que integrar ni que excluir físicamente.

## Exclusiones materiales (copias, no fuentes)

| Excluido | Motivo |
|---|---|
| `NEC PC-98 Emulador.exe` (239 MB, empaquetado) | binario de distribución, no fuente |
| `evidencia\build-np2kai-*.log` (105/90/192 MB) | logs de builds viejos |
| `node_modules`, `dist`, `build-local`, `.git` | artefactos regenerables |
| `NP2kai-v2-wx_alpha_4.zip` | zip de referencia del fork |
| `vst3sdk`, `cmake/vst3_cmake` (submódulos vacíos) | solo afectan a VST; no se poblan |
| Runtime de Python del frontend (`frontend\runtime`) | instalación local, no fuente |
