# 5-SHARED — Contratos entre módulos

Este directorio **no contiene código compilable**: contiene los contratos
reales que cruzan módulos, verificados contra el código fuente el
2026-12-02 (líneas indicadas). Si un contrato cambia, hay que actualizarlo
aquí y en `manifest/bento.manifest.json`.

## 1. Backend HTTP del frontend

| Campo | Valor | Dónde está definido |
|---|---|---|
| Host | `127.0.0.1` | `1-FRONTEND/electron/main.js:10` |
| Puerto | `8098` (override: env `PC98_PORT`) | `1-FRONTEND/electron/main.js:10` |
| Overlay lo consume vía proxy | `https://np2local/*` → `127.0.0.1:8098` (WinHTTP en el host, `WebResourceRequested`) | `4-OVERLAY/src/main.cpp` |

## 2. Lanzamiento frontend → emulador (frío)

- El frontend lanza `GamingOverlayHost.exe --disk <juego> --emulator <ruta>
  --crt <modo>`; el **host** decide el juego (no el frontend habla con NP2
  directamente en el arranque frío).

## 3. Mensaje de "jugar" (frontend → emulador)

| Campo | Valor | Dónde está definido |
|---|---|---|
| Mensaje | `WM_COPYDATA` | — |
| `dwData` | `0x50433938` (`"PC98"` en ASCII) | `3-EMULATOR/windows/np2.cpp:133` (`NP2_FRONTEND_PLAY_COPYDATA_ID`) |

## 4. Save State (10 ranuras, idénticas en frontend y overlay)

| Acción | ID de menú nativo NP2 | Fórmula |
|---|---|---|
| Guardar ranura *n* (0–9) | `IDM_FLAGSAVE0` = **40201** | `40201 + n` |
| Cargar ranura *n* (0–9) | `IDM_FLAGLOAD0` = **40251** | `40251 + n` |

Definidos en `3-EMULATOR/windows/resource.h:677-689`. Los archivos son
`.S00`–`.S09`. El frontend y el overlay envían estos IDs al emulador por la
misma vía de comandos (sin duplicar lógica).

## 5. Hotkeys del contenedor (solo overlay)

| Hotkey | ID | Comportamiento | Dónde está definido |
|---|---|---|---|
| Ctrl+F1 | `0x4756` (`kToggleHotkeyId`) | alterna panel overlay — **solo en fullscreen**; en ventana está deshabilitado | `4-OVERLAY/src/main.cpp:53,2675` |
| Ctrl+F11 | `0x4757` (`kFullscreenHotkeyId`) | alterna fullscreen del contenedor | `4-OVERLAY/src/main.cpp:54,2688` |

Visibilidad del overlay: en ventana arranca **oculto**; entrar en fullscreen
lo muestra; salir de fullscreen lo oculta. El botón "overlay-close" solo
funciona en fullscreen.

## 6. Estado CRT compartido (frontend ↔ overlay)

| Campo | Valor |
|---|---|
| Archivo | `crt_control.json` (en la carpeta del frontend) |
| Lectura | overlay, polling ≈ 500 ms |
| Escritura | frontend (pestañas CRT / Shader Plus) |
| Regla | la pestaña principal CRT y cada shader de Shader Plus son secciones **exclusivas**: activar una desactiva la otra |

## 7. Textura del emulador (emulador → overlay)

| Campo | Valor |
|---|---|
| API | D3D9Ex shared texture + metadatos en memoria compartida (abiertos en D3D11) |
| Geometría por defecto | cliente **642x402** (ventana 658x441) |
| Pipeline del host | 3 pasadas, un solo HLSL con ramificación por `mode` |
| Latencia añadida | ≤ ~1 fotograma |

## 8. Geometría del panel overlay

| Contexto | Ancho del panel |
|---|---|
| Ventana | ≈303 px (≈46% de la ventana) |
| Fullscreen | 490 px |

## 9. Rutas de configuración (locales, NO son manifiesto)

| Archivo | Claves relevantes |
|---|---|
| `1-FRONTEND/frontend/config.json` | `carpeta_juegos`, `emulador`, `contenedor`, `puerto`, `vigilar_descargas`, `caratulas_automaticas` |
| `3-EMULATOR/config.json` | copia con rutas locales del emulador (herencia del fork) |

> Contienen rutas absolutas de cada equipo; en una distribución se entregan
> como plantilla (ver `manifest/README.md`).
