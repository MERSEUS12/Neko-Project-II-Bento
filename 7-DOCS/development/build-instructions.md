# Instrucciones de compilación — Neko Project II Bento

Todas las rutas son relativas a la raíz del monorepo
(`E:\LABORATORIA IA\CONTENEDOR OVERLEY\Neko-Project-II-Bento` en este equipo).

## Requisitos previos

| Herramienta | Versión probada | Uso |
|---|---|---|
| Visual Studio 2022 BuildTools (MSVC 14.44) | instalado | C/C++ de 3-EMULATOR y 4-OVERLAY |
| CMake | 3.31 (el que trae VS) | todos los proyectos C++ |
| Ninja | el que trae VS (`...\Microsoft\CMake\Ninja`) | **generador obligatorio de 3-EMULATOR** |
| vcpkg | en `C:\vcpkg` con `libpng:x64-windows-static` | 3-EMULATOR |
| pkg-config | `C:\vcpkg\downloads\tools\msys2\...\bin\pkg-config.exe` | 3-EMULATOR (`find_package(PkgConfig REQUIRED)`) |
| Python | 3.11 | backend del frontend, tests del Auditor |
| Node.js + npm | 26 / 11 | solo para empaquetar el frontend Electron |
| Git | cualquiera | **lo exige el CMake de NP2kai** (versión/tag) |
| WebView2 Runtime | cualquiera | runtime de 4-OVERLAY |

---

## 3-EMULATOR (NP2kai → `NP21kai_windows.exe`)

> **Importante:** este proyecto **debe** generarse con **Ninja**, no con el
> generador "Visual Studio 17 2022". El CMakeLists fuerza la inclusión de
> `windows/compiler.h` en todo archivo C con
> `target_compile_options(... $<$<COMPILE_LANGUAGE:C>:/FI...>)`; el generador
> VS de CMake pierde esa flag (queda sin resolver `UINT` en `commng.h`),
> mientras que Ninja la emite correctamente. Este fue el único fallo real
> encontrado al validar la integración.

Receta oficial (idéntica a `6-TOOLS/compilar-np2kai.cmd` y `build-np2kai.cmd`):

```bat
@echo off
set "VS=C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools"
set "CMAKE=%VS%\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
set "NINJA=%VS%\Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja"
set "SRC=<raiz>\3-EMULATOR"

call "%VS%\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
set "PATH=%NINJA%;%PATH%"

"%CMAKE%" -S "%SRC%" -B "%SRC%\build-bento" -G Ninja ^
  -DCMAKE_BUILD_TYPE=RelWithDebInfo ^
  -DCMAKE_TOOLCHAIN_FILE=C:/vcpkg/scripts/buildsystems/vcpkg.cmake ^
  -DVCPKG_TARGET_TRIPLET=x64-windows-static ^
  -DPKG_CONFIG_EXECUTABLE=C:/vcpkg/downloads/tools/msys2/d5586eb050429df1/mingw64/bin/pkg-config.exe ^
  -DCMAKE_C_FLAGS=/D_WINDOWS ^
  -DCMAKE_CXX_FLAGS=/D_WINDOWS ^
  -DBUILD_I286=OFF ^
  -DUSE_SDL2=OFF

"%CMAKE%" --build "%SRC%\build-bento" --target NP21kai_windows --parallel
```

Salida: `3-EMULATOR\build-bento\NP21kai_windows.exe`.

### Notas

- **Target correcto:** `NP21kai_windows`. El target `ALL_BUILD` también intenta
  compilar las DLLs de recursos `NP2kai_windows_932/936/950/1252`, que fallan
  con `_DllMainCRTStartup` sin resolver bajo el generador MSVC; el build
  original (Ninja) tampoco las producía. No son necesarias para el exe.
- `VCPKG_ROOT` debe estar definido si se configura sin toolchain directo
  (el CMakeLists lo comprueba en la línea 76).
- Los submódulos: solo `cmake/FindWDK` está poblado y es el requerido por CI.
  `vst3sdk`, `cmake/vst3_cmake` están vacíos (solo afectan a VST) y
  `cmake/sdl2-cmake-modules` no existe (solo afecta a SDL2, que va `OFF`).
- El CMake exige `git` y un tag; si no lo encuentra usa la versión del
  `project()` (`0.86.0.22`).

---

## 4-OVERLAY (GamingOverlayHost.exe)

```powershell
$cm = 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
& $cm -S <raiz>\4-OVERLAY -B <raiz>\4-OVERLAY\build-bento -A x64
& $cm --build <raiz>\4-OVERLAY\build-bento --config Release
```

Salida: `4-OVERLAY\build-bento\bin\Release\GamingOverlayHost.exe` (junto al
directorio `overlay\` de assets WebView2, copiado por el propio build).

- **Matar antes** cualquier `GamingOverlayHost` en ejecución si se vuelve a
  compilar (LNK1104 si el exe está en uso).
- Requiere SDK de WebView2 y `uxtheme` (título oscuro) — ya enlazados en el
  `CMakeLists.txt`.
- Sin dependencias de vcpkg ni de NP2kai.

---

## 1-FRONTEND

### Backend (Python embebido en el .bat)

No compila: `frontend\iniciar_pc98.bat` lleva el servidor Python embebido
(línea 1 = `@echo off`, el resto es Python invocado con `python -x`).
Requiere Python 3.11 en el destino. El servidor escucha en `127.0.0.1:8098`.

### Shell Electron

```powershell
cd <raiz>\1-FRONTEND\electron
npm install
npm start          # desarrollo
npm run pack       # empaqueta en dist\ con icono.ico (electron-packager)
```

- `main.js` arranca `..\frontend\iniciar_pc98.bat` como backend sin consola
  (`PC98_NO_BROWSER=1`) y carga `http://127.0.0.1:8098` en la ventana.
- En desarrollo usa `..\frontend` relativo; empaquetado usa
  `resources\frontend` (con copia a `userData` si no es escribible).

---

## 2-AUDITOR

```powershell
cd <raiz>\2-AUDITOR
python -m pytest tests          # tests (6, solo lectura)
.\build_windows.ps1             # empaquetado PyInstaller (requirements-build.txt)
```

---

## 8-TESTS

- `8-TESTS\manual\` — scripts `probar-*.ps1`, `medir-*.ps1`, `capturar-*.ps1`
  de la sesión de desarrollo (requieren el emulador+overlay en ejecución).
- `8-TESTS\opencode\` — harness automatizado de verificación de esta sesión
  (`test-ejecucion.ps1`, `test-overlay-hotkey.ps1`, `test-cycle.ps1`, ...).

Ambos se ejecutan a mano con PowerShell; no hay runner unificado (limitación
documentada en `migration-report.md`).
