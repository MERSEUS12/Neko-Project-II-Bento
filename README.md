# Neko Project II Bento

Monorepo local del producto completo **NEC PC-98 Emulador**: emulador
PC-98 (NP2kai), frontend de biblioteca (Electron + backend Python), capa de
efectos CRT/overlay (GamingOverlayHost) y el Auditor de instalación.

> **Estado:** integración local validada el 2026-12-02.
> **Sin git init, sin commits, sin push, sin release** — pendiente de
> autorización. Los repositorios originales quedaron intactos
> (verificado por hash MD5).

## Estructura

```
Neko-Project-II-Bento/
├── 1-FRONTEND/        Biblioteca de juegos + shell Electron
│   ├── electron/         main.js, preload.js, package.json, icono.ico
│   └── frontend/         iniciar_pc98.bat (servidor Python + UI), overlay/, config
├── 2-AUDITOR/         Auditor de instalación (Python; fase 1, solo lectura)
├── 3-EMULATOR/        NP2kai (fork np2kai-altb) — C/C++ + CMake + Ninja
├── 4-OVERLAY/         GamingOverlayHost — CRT D3D11 + panel WebView2
├── 5-SHARED/          Contratos verificados entre módulos
├── 6-TOOLS/           Scripts de compilación y utilidades
├── 7-DOCS/            Arquitectura, builds, pruebas, licencias, informe
├── 8-TESTS/           Pruebas manuales (manual/) y harness (opencode/)
├── .github/workflows/ CI heredada de los repos de origen
└── manifest/          Procedencia, dependencias y versiones
```

## Arranque rápido

```powershell
# Backend + biblioteca (desarrollo)
# Primera vez: crear la config local a partir de la plantilla
copy 1-FRONTEND\frontend\config.example.json 1-FRONTEND\frontend\config.json
cd 1-FRONTEND\electron
npm install
npm start

# Compilar overlay
cmake -S 4-OVERLAY -B 4-OVERLAY\build-bento -A x64
cmake --build 4-OVERLAY\build-bento --config Release

# Compilar emulador (usa Ninja — ver 7-DOCS/development/build-instructions.md)
cmd /c 6-TOOLS\compilar-np2kai.cmd   # adaptado: ver build-instructions

# Tests del Auditor
cd 2-AUDITOR
python -m pytest tests
```

## Documentación

| Quiero... | Ver |
|---|---|
| Entender la arquitectura | `7-DOCS/architecture/monorepo-architecture.md` |
| Ver dependencias/conflictos | `7-DOCS/architecture/component-dependencies.md` |
| Saber qué entra y qué no | `7-DOCS/architecture/component-classification.md` |
| Compilar algo | `7-DOCS/development/build-instructions.md` |
| Ejecutar pruebas | `7-DOCS/development/testing.md` |
| Ver procedencia y resultados de la integración | `7-DOCS/migration-report.md` |
| Licencias | `7-DOCS/licencias.md` |
| Contratos entre módulos | `5-SHARED/contracts.md` |

## Licencias

Ver `7-DOCS/licencias.md`. Atención: **4-OVERLAY no tiene LICENSE** en su
repo de origen (decidir antes de publicar).
