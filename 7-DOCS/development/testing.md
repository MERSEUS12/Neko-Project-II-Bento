# Pruebas — Neko Project II Bento

## Estado resumido (validación 2026-12-02)

| Suite | Módulo | Resultado |
|---|---|---|
| `python -m pytest tests` (6 tests) | 2-AUDITOR | **6/6 PASAN** |
| CMake configure + build `4-OVERLAY` (Release) | 4-OVERLAY | **OK** (`GamingOverlayHost.exe` generado) |
| CMake configure + build `NP21kai_windows` (Ninja) | 3-EMULATOR | ver `migration-report.md` |
| Sintaxis JS/Python del frontend | 1-FRONTEND | workflow heredado `validate-overlay-backend.yml` |
| Suite del emulador (`tests/test_invariant_i286c.c`) | 3-EMULATOR | **no conectada** al build (requiere libcheck) — limitación conocida |
| Harness manual/opencode | 8-TESTS | scripts listos; se ejecutan a mano |

## Cómo ejecutar cada suite

### 2-AUDITOR (automática)

```powershell
cd 2-AUDITOR
python -m pytest tests -v
```

Cubre: config corrupta reportada como error, carpeta vacía incompleta e
inalterada, detección de INI por nombre de ejecutable, INI ausente =
advertencia (no reparación automática), múltiples candidatos = selección
manual, emulador único + INI convencional detectados.

### 1-FRONTEND (sintaxis)

Sin runner local; el CI heredado valida:

```bash
node --check 1-FRONTED/overlay/app.js
python -c "compile(open('1-FRONTED/iniciar_pc98.bat', encoding='utf-8').read().splitlines()[1] ...)"  # Python embebido
```

(Ver `.github/workflows/validate-overlay-backend.yml` copiado en la raíz.)

### 3-EMULATOR

- Build smoke: configurar con Ninja y compilar `NP21kai_windows`
  (ver `build-instructions.md`).
- `tests/test_invariant_i286c.c` usa `libcheck` y **no tiene punto de
  entrada de build** en este repositorio (limitación heredada del upstream).
- CI heredada: `build-windows.yml` incluye un smoke-test de HWND del niño
  embebido.

### 4-OVERLAY + integración (manual / semi-automática)

Scripts en `8-TESTS\`:

| Script | Qué verifica |
|---|---|
| `test-ejecucion.ps1` | arranque desde el frontend, sin menú nativo, título oscuro, overlay oculto en ventana, Ctrl+F1, textura 642x402 al salir de fullscreen |
| `test-overlay-hotkey.ps1` | Ctrl+F1 (0x4756) solo en fullscreen; Ctrl+F11 (0x4757) alterna fullscreen |
| `test-overlay-deploy.ps1` | los binarios desplegados (`ejecucion\`, `prueba-local\`) coinciden por hash con `build-local\bin\Release\` |
| `test-cycle.ps1` | ciclos ventana↔fullscreen midiendo brillo (ventana ≈28–72, fullscreen ≈62, negro ≈13–17) |
| `test-recover.ps1` | recuperación tras fallo |
| `medir-*.ps1`, `probar-*.ps1` | mediciones puntuales (geometría, sliders, arranque/cierre, resize del hijo) |

**Umbrales de salud** (capturas con verificación de ventana de primer plano,
`[FG-FAIL]` si falla):

- Brillo de la textura NP2: ventana ≈ 28–72; fullscreen ≈ 62; pantalla negra ≈ 13–17.
- Píxeles verdes del panel (`verdesPanel`): ventana ≈ 284; fullscreen ≈ 1066;
  overlay oculto = 0.
- Geometría base: ventana 658x441, cliente 642x402.

> Los scripts lanzan y matan procesos (`GamingOverlayHost`,
> `NP21kai_windows`). Coordinar con el usuario si está probando la ventana.

## Pruebas pendientes (no ejecutadas en esta validación)

1. Build completo de 1-FRONTEND con `npm run pack` (no se reempaquetó el
   .exe para no sobrescribir la instalación del usuario).
2. `build_windows.ps1` del Auditor (PyInstaller) — solo se corrieron los tests.
3. Suites manuales de 8-TESTS que requieren el emulador en ejecución.
4. Suite del emulador con libcheck (sin infraestructura).
