# Informe de migración — Neko Project II Bento

Fecha: 2026-12-02 · Estado: **integración local validada; SIN git init,
SIN commit, SIN push (esperando autorización)**

## 1. Fase 1 — Inventario

| Módulo origen | Rama | HEAD | Commits | Mods locales | Git remoto |
|---|---|---|---|---|---|
| `GamingOverlayHost` | `main` | `e44afeb` | 90 | 0 (limpio) | `MERSEUS12/GamingOverlayHost` |
| `np2kai-altb` | `feature/alternative-b-child-window` | `aaa2ccf8` | 1284 | **7** (d_disk, np2, np2arg.*, np2embed.h+, scrnmng, scrnmng_d3d) | `MERSEUS12/NP2kai-v2` |
| `frontend-overlay` | `feature/gaming-overlay-integration` | `3384a3e` | 68 | **7** (config/datos/bat/overlay×3...) | `MERSEUS12/Neko-Project-II-Frontend` |
| `prueba-local/frontend-electron` | — | sin git | — | — | — |
| `prueba-local/frontend` | — | sin git | — | — | — |
| `herramientas` | — | sin git | — | — | — |

Tecnologías: MSVC+CMake (3, 4), Python 3.11+pytest (2, backend 1),
Electron 45+packager (1), WebView2/D3D11/DComp (4).
Tests: pytest (2-AUDITOR), workflow de sintaxis (1), smoke HWND (3, CI),
scripts manuales (8-TESTS). Licencias: ver `7-DOCS/licencias.md`.
Submódulos: solo en `np2kai-altb` (4 declarados, 1 poblado: `cmake/FindWDK`).

## 2. Fase 2 — Clasificación

Ver `7-DOCS/architecture/component-classification.md`.
Obligatorios: 1, 3, 4. Independientes (NP2Debug Next, Vulkan, Macross Delta,
ImHex): **no incluidos** — ni siquiera existen en el disco de origen.

## 3. Fase 3–4 — Copia de integración y organización

- Destino: `E:\LABORATORIA IA\CONTENEDOR OVERLEY\Neko-Project-II-Bento\`.
- Método: `robocopy` excluyendo `.git`, `build-local`, `node_modules`,
  `dist`, `runtime`, el `.exe` empaquetado (239 MB) y el zip de referencia.
- **Verificación por hash MD5 archivo-archivoo vs. origen:**
  - 1-FRONTEND/electron: 5/5 iguales
  - 1-FRONTEND/frontend: 8/8 iguales (1 "faltante" = `.exe` excluido a propósito)
  - 2-AUDITOR: 6/6 iguales
  - 3-EMULATOR: **2228/2228 iguales** (incluye los 7 cambios locales)
  - 4-OVERLAY: 12/12 iguales
  - **0 diferencias. Los originales no se tocaron.**
- `6-TOOLS`: 13 scripts de `herramientas`; los `probar-*/medir-*/muestreo-*`
  se movieron a `8-TESTS/manual/` por función.
- `8-TESTS/opencode`: 46 scripts de verificación de la sesión.
- `7-DOCS`: PDF `Documentacion_Auditor_Neko_Project_II_Bento.pdf` + docs
  nuevos escritos en esta fase.
- `5-SHARED`: contratos verificados contra el código (`contracts.md`).

## 4. Fase 5/8 — Builds y pruebas (ejecutados de verdad)

| Qué | Resultado |
|---|---|
| `pytest 2-AUDITOR` | **6/6 PASAN** (0.17 s) |
| Configure+build `4-OVERLAY` Release (VS generator) | **OK** → `build-bento\bin\Release\GamingOverlayHost.exe` (0.28 MB) |
| Configure `3-EMULATOR` con toolchain vcpkg + pkg-config | OK (tras limpiar la caché del primer intento fallido sin toolchain) |
| Build `3-EMULATOR` intento 1 (VS generator) | **FALLA** `error C2061: UINT` en `commng.h` (vía `printif.c`) |
| Build `3-EMULATOR` intento 2 (Ninja, receta original) | **OK** → `build-bento\NP21kai_windows.exe` (4.9 MB, PE32+ x64, sha256 `3015424F65FC3AC8`), `[705/705]`, solo warnings heredados |

### El único fallo real encontrado (y su causa)

El `CMakeLists.txt` de NP2kai fuerza `windows/compiler.h` como primer
include de todo archivo C:

```cmake
target_compile_options(NP2kai_bbase INTERFACE $<$<COMPILE_LANGUAGE:C>:/FI${NP2kai_SOURCE_DIR}/windows/compiler.h>)
```

- Con el generador **"Visual Studio 17 2022"** esa flag **no llega** al
  `.vcxproj` (verificado: 0 coincidencias de `/FI`, `ForcedIncludeFiles` ni
  `compiler.h`), y al no incluirse `compiler.h` falla `UINT` en `commng.h`.
- Con el generador **Ninja** (el del build original, receta en
  `6-TOOLS/build-np2kai.cmd`) la flag se emite correctamente y compila.
- **Solución: no tocar fuentes; usar Ninja** — documentado en
  `7-DOCS/development/build-instructions.md`.

### Otras observaciones de build (heredadas, no introducidas aquí)

- DLLs de recursos `NP2kai_windows_932/936/950/1252` no enlazan con el
  generador MSVC (`_DllMainCRTStartup`); el target correcto es
  `NP21kai_windows`. El build original Ninja tampoco las producía.
- Warnings C4828 (UTF-8/Shift-JIS en headers JP), C4113/C4133 en
  `cirrus_vga.c`, C4700 en `wab.c` — idénticos a los del build original.
- `git-filter-repo` **no está instalado** (relevante para la Fase 6 si se
  elige esa vía).

## 5. Fase 6 — Estrategia de historia de git (PRESENTADA, NO EJECUTADA)

Los originales conservan su `.git` intacto. Opciones para el Bento:

| Opción | Qué implica | Riesgo |
|---|---|---|
| **A. Snapshot único** (commit inicial del árbol actual) | Un commit por módulo o uno global; historia anterior queda en los repos originales (referenciados en `manifest/`) | Pierde la trazabilidad dentro del Bento; los originales la siguen teniendo |
| **B. `git filter-repo --subdirectory-filter`** | Migrar la historia de cada repo hacia su carpeta del Bento (`3-EMULATOR/` ← `np2kai-altb`, etc.) | Reescribe hashes; requiere `git-filter-repo` (no instalado); hacer **solo** con autorización |
| **C. `git subtree`** | Añadir cada repo como subtree preservando historia | Historia mezclada; más pesado; requiere autorización |
| **D. Submódulos** | El Bento referencia los commits originales | Los originales seguirían siendo la fuente de verdad; menos "bento" |

**Recomendación:** **A ahora** (validar el Bento completo) y valorar **B**
después, con autorización explícita. En ningún caso se reemplaza la historia
por un commit único sin autorización, y en ningún caso se toca el `.git` de
los originales.

Estado actual: **ninguna opción ejecutada** — el Bento ni siquiera tiene
`.git` todavía (ver `.gitignore` ya preparado).

## 6. Fase 7 — Manifiestos

- `manifest/bento.manifest.json`: procedencia (repo/rama/commit/4 módulos),
  modificaciones locales incorporadas, dependencias, plataforma.
  `bento_version: null` y `channel: null` **a propósito** (no se inventan
  números de versión).
- `manifest/README.md`: qué es manifiesto y qué es configuración local.

## 7. Fase 9 — Documentación escrita

| Archivo | Contenido |
|---|---|
| `README.md` (raíz) | índice del monorepo |
| `7-DOCS/architecture/monorepo-architecture.md` | arquitectura y flujo |
| `7-DOCS/architecture/component-dependencies.md` | grafo de dependencias + conflictos |
| `7-DOCS/architecture/component-classification.md` | Fase 2 |
| `7-DOCS/development/build-instructions.md` | builds reales ejecutados |
| `7-DOCS/development/testing.md` | suites y resultados |
| `7-DOCS/migration-report.md` | este informe |
| `7-DOCS/licencias.md` | inventario de licencias |
| `5-SHARED/contracts.md` | contratos verificados |

## 8. Fase 10 — Entrega (resumen ejecutivo)

1. **Cambios realizados:** solo creación de `Neko-Project-II-Bento\` +
   scripts en `%TEMP%\opencode`. Cero escrituras en los repos originales
   (verificado por hash).
2. **Archivos modificados en originales:** ninguno.
3. **Funciones completadas:** inventario, clasificación, copia verificada,
   organización, 2 builds reales, 1 suite de tests real, manifiestos,
   documentación.
4. **Tests + resultados:** 6/6 pytest; overlay build OK; emulador build OK
   (tras detectar y documentar el problema del generador VS vs Ninja).
5. **Límites pendientes:** ver apartado 9.
6. **Pruebas manuales pendientes:** ver apartado 10.
7. **Historia de git:** no migrada (opciones en Fase 6, esperando decisión).
8. **Push/commit/release:** NO realizados — esperando autorización explícita.
9. **Workflows CI:** copiados con prefijo (`overlay-`, `frontend-`,
   `emulator-`); apuntan a ramas de los repos de origen — habrá que
   reajustarlos si el Bento se convierte en repo propio (pendiente).
10. **Pendientes de la Auditoría completa** (spec del instalador/updater):
    fuera del alcance de esta integración; `2-AUDITOR` queda en fase 1.

## 9. Límites conocidos (no se intentó / no se pudo)

- `npm run pack` del frontend: no se ejecutó para no sobrescribir el
  `.exe` instalado del usuario.
- `build_windows.ps1` del Auditor (PyInstaller): solo se corrieron los tests.
- Suite del emulador con libcheck: sin infraestructura (heredado).
- Suites manuales de `8-TESTS`: requieren el emulador en ejecución y
  coordinación con el usuario.
- Submódulos `vst3sdk`/`vst3_cmake` vacíos (no necesarios para Windows);
  `cmake/sdl2-cmake-modules` ausente (solo SDL2, `OFF`).
- Tamaño: el Bento sin builds pesa ~37 MB; con ambos builds ~45 MB;
  en E: quedan ~24.4 GB libres.

## 10. Pasos de prueba manual sugeridos

1. Lanzar `1-FRONTEND/electron` con `npm start` → debe abrir la ventana
   "NEC PC-98 Emulador", arrancar el backend en 8098 y cargar la biblioteca.
2. Jugar algo → el overlay debe aparecer con el CRT configurado.
3. Ctrl+F11 (fullscreen) → overlay visible por defecto; Ctrl+F1 lo alterna.
4. Volver a ventana → overlay oculto; Ctrl+F1 sin efecto (deshabilitado).
5. Save State: guardar en ranura 3 desde el frontend y cargarla desde el
   overlay (o al revés) → debe usar el mismo `.S03`.
6. Ejecutar `2-AUDITOR\auditor.py` contra una instalación → diagnóstico
   solo lectura sin modificar nada.
7. Ejecutar `8-TESTS\opencode\test-ejecucion.ps1` → todo verde.

## 11. Siguiente paso

Esperar **autorización explícita** para: (a) `git init` + commit inicial en
el Bento, (b) migración de historia (opción B/C, si se elige), (c)
cualquier push/publicación. Ninguna se hará sin ella.
