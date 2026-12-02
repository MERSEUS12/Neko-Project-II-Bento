# Dependencias entre componentes

## Grafo

```
1-FRONTEND ──lanza──▶ 3-EMULATOR
     │                    │
     │  crt_control.json  │ textura compartida D3D9Ex
     │  (polling 500ms)   │ (metadatos en memoria compartida)
     ▼                    ▼
  4-OVERLAY ◀────lee──────┘
     │
     │  mensajes WebView2 (crt|, shaderplus|, savestate|, ...)
     ▼
  1-FRONTEND (panel del overlay)

2-AUDITOR ──lee──▶ 1-FRONTEND, 3-EMULATOR, 4-OVERLAY  (diagnóstico, solo lectura)
```

## Dependencias por componente

### 1-FRONTEND
- **Runtime**: Python 3.11 (el `.bat` se ejecuta con `python -x`).
- **Arranca**: `3-EMULATOR/NP21kai_windows.exe` (ruta en `config.json` → clave `emulador`).
- **Arranca**: `4-OVERLAY/GamingOverlayHost.exe` (ruta en `config.json` → clave `contenedor`).
- **Electron** (`electron/`): arranca el mismo `.bat` como backend sin ventana de
  consola (`PC98_NO_BROWSER=1`) y sirve `http://127.0.0.1:8098` en una ventana propia.
- **Backend**: servidor HTTP en el puerto **8098** (biblioteca, portadas, lanzar juego).

### 2-AUDITOR
- **Runtime**: Python 3.11 estándar (sin dependencias externas en fase 1).
- **Lee** (no modifica): `1-FRONTED/iniciar_pc98.bat`, `config.json`,
  ejecutables PE del emulador, `np21.ini`.
- **No** depende de 3 ni de 4 en tiempo de ejecución: diagnostifica por estructura.

### 3-EMULATOR (NP2kai)
- **Compilación**: MSVC, CMake ≥3.10, **vcpkg** (`VCPKG_ROOT`) con
  `libpng:x64-windows-static`, **pkg-config** (el `find_package(PkgConfig REQUIRED)`
  falla sin él; en este equipo vive dentro de los downloads de vcpkg).
- **Submódulos**: `cmake/FindWDK` requerido por CI Windows; `vst3sdk` y
  `cmake/vst3_cmake` solo para VST (vacíos aquí); `cmake/sdl2-cmake-modules`
  declarado pero ausente (solo afecta a SDL2, que está `OFF`).
- **Exporta**: ventana hija `NP2-MainWindow` + textura compartida que lee 4-OVERLAY.
- **Sin dependencia** de 1 ni de 4: corre solo si se le lanza directamente.

### 4-OVERLAY (GamingOverlayHost)
- **Compilación**: MSVC + CMake, SDK de WebView2, `uxtheme` (título oscuro).
- **Runtime**: WebView2 Runtime instalado; DirectComposition (Windows 10+).
- **Hijo de**: ventana de NP2kai (la contiene como HWND hijo del viewport).
- **Lee**: estado CRT desde `crt_control.json` (escrito por 1-FRONTEND).

### 5-SHARED
- Sin código: solo contratos documentados. No compila ni se ejecuta.

### 6-TOOLS
- Scripts que invocan los builds de 3 y 4; no se importan desde otros módulos.

### 8-TESTS
- Scripts que lanzan 3+4 y miden (brillo, geometría, hotkeys). Se ejecutan a mano.

## Conflictos y advertencias

| Conflicto | Detalle | Estado |
|---|---|---|
| Puerto 8098 | Lo usan frontend (HTTP) y el overlay (puente `np2local` → `127.0.0.1:8098`) | Compatible: mismo proceso backend |
| `config.json` duplicado | Existe en `1-FRONTEND/frontend/`, `3-EMULATOR/` (herencia del fork) | Son archivos distintos con el mismo nombre; el canónico es el de 1-FRONTEND |
| Rutas absolutas | `config.json` apunta a `E:\...` de este equipo | Esperado: es configuración local, no manifiesto |
| DLLs de recursos NP2kai | `NP2kai_windows_936/950/1252/932` no enlazan con el generador MSVC (`_DllMainCRTStartup`); el build original Ninja tampoco las produjo | El target real es `NP21kai_windows`; documentado en build-instructions |
| Git requerido | El CMake de NP2kai exige `git` y un tag (o `NP2KAI_VERSION`) | Resuelto: hay tag `0.86.0.22` en el árbol copiado |
