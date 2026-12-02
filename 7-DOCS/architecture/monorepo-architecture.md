# Neko Project II Bento — Arquitectura del monorepo

## Qué es Bento

Neko Project II Bento es el **monorepo del producto completo**: emulador PC-98,
frontend de biblioteca, capa de efectos CRT/overlay y el Auditor/instalador.
Reúne en un solo repositorio código que antes vivía repartido en cuatro
repositorios independientes, **sin cambiar el comportamiento de ningún
componente**.

## Organización

```
Neko-Project-II-Bento/
├── 1-FRONTEND/      Frontend de biblioteca + shell Electron
│   ├── electron/        main.js, preload.js, package.json (ventana, arranque)
│   └── frontend/        iniciar_pc98.bat (servidor Python + UI web), config, overlay
├── 2-AUDITOR/       Auditor de instalación (Python, solo lectura; fase 1)
├── 3-EMULATOR/      NP2kai (fork np2kai-altb) — motor de emulación
├── 4-OVERLAY/       GamingOverlayHost — contenedor, capa CRT D3D11, panel WebView2
├── 5-SHARED/        Contratos y esquemas comunes (ver componente)
├── 6-TOOLS/         Scripts de compilación y utilidades de desarrollo
├── 7-DOCS/          Documentación técnica y de arquitectura
├── 8-TESTS/         Pruebas manuales, de integración y harness de verificación
│   ├── manual/         scripts probar-*.ps1 / medir-*.ps1
│   └── opencode/       harness automatizado de verificación
├── .github/workflows/   CI heredada de los repos de origen
└── manifest/        bento.manifest.json — procedencia, versiones, dependencias
```

## Responsabilidad de cada módulo

| Módulo | Responsabilidad | Tecnología |
|---|---|---|
| `1-FRONTEND` | Biblioteca de juegos, lanzamiento del emulador, panel CRT en el navegador | Python embebido en `.bat` + HTML/JS; shell Electron |
| `2-AUDITOR` | Diagnosticar instalaciones de Bento (fase 1: solo lectura) | Python + pytest |
| `3-EMULATOR` | Emular PC-98; exporta su fotograma por textura compartida D3D9Ex | C/C++ + CMake + MSVC |
| `4-OVERLAY` | Dibujar el fotograma con efectos CRT (3 pasadas D3D11), panel de opciones,热点 y título oscuro | C++ + CMake + WebView2 + DirectComposition |
| `5-SHARED` | Contratos que cruzan módulos (rutas, mensajes, esquemas) | Documentación + JSON |
| `6-TOOLS` | Compilar, empaquetado, utilidades de diagnóstico | PowerShell, CMD |
| `7-DOCS` | Arquitectura, compilación, pruebas, migración | Markdown, PDF |
| `8-TESTS` | Verificación manual y automatizada de los módulos | PowerShell, Python |

## Flujo de datos

```
Usuario → 1-FRONTEND (biblioteca)
        → lanza 3-EMULATOR (NP21kai_windows.exe) como ventana hija
        → 4-OVERLAY lo contiene, lee su textura compartida y aplica el shader CRT
        → 1-FRONTEND controla CRT/Shader Plus vía crt_control.json (polling 500 ms)
        → 2-AUDITOR diagnostifica la instalación completa (solo lectura)
```

## Cómo compilar

Ver `7-DOCS/development/build-instructions.md`. Resumen:

```powershell
# Overlay
cmake -S 4-OVERLAY -B 4-OVERLAY/build-bento -A x64
cmake --build 4-OVERLAY/build-bento --config Release

# Emulador (requiere vcpkg + pkg-config)
$env:VCPKG_ROOT = 'C:\vcpkg'
cmake -S 3-EMULATOR -B 3-EMULATOR/build-bento -A x64 `
  -DCMAKE_BUILD_TYPE=RelWithDebInfo `
  -DCMAKE_TOOLCHAIN_FILE=C:/vcpkg/scripts/buildsystems/vcpkg.cmake `
  -DVCPKG_TARGET_TRIPLET=x64-windows-static `
  -DBUILD_I286=OFF -DPKG_CONFIG_EXECUTABLE=<ruta>/pkg-config.exe
cmake --build 3-EMULATOR/build-bento --config Release --target NP21kai_windows

# Frontend Electron
cd 1-FRONTEND/electron && npm install && npm run pack

# Tests del Auditor
cd 2-AUDITOR && python -m pytest tests
```

## Cómo ejecutar pruebas

Ver `7-DOCS/development/testing.md`.

## Cómo preparar una distribución

1. Rellenar `manifest/bento.manifest.json` (versión, canal, hashes).
2. Empaquetar cada módulo según `build-instructions.md`.
3. El Auditor valida la instalación resultante antes de darla por buena.

## Reglas de la integración

- **Los repositorios originales no se modifican** (verificado por hash).
- **No se reescriben los componentes** para que la estructura "se vea mejor".
- **No se inventan números de versión**.
- **Sin push ni publicación** sin autorización explícita.
