# Carga temporal de juegos HDI desde GamingOverlayHost

> **Estado:** procedimiento implementado en la rama `test/temporary-np2-controls` y validado manualmente por el usuario. Esta documentación se conserva en `main` como referencia técnica; no significa que los controles temporales estén integrados en el código de `main`.

## Objetivo

Permitir seleccionar y arrancar una imagen de disco PC-98 `.HDI` desde el menú de GamingOverlayHost mientras NP2kai se ejecuta como ventana hija dentro del contenedor.

La solución reutiliza los manejadores nativos de NP2kai. El host no implementa un segundo sistema de montaje de discos ni transfiere la imagen mediante un protocolo HDD propio.

## Flujo de usuario validado

1. Iniciar `GamingOverlayHost.exe` con NP2kai integrado.
2. Abrir **Juego → Cargar juego (.HDI)…** en el menú temporal del host.
3. NP2kai recibe la orden de abrir el selector nativo de disco SCSI #0.
4. Seleccionar la imagen `.HDI` en el diálogo de NP2kai y completar el montaje.
5. Abrir **Juego → Reset (iniciar juego)**.
6. NP2kai ejecuta su procedimiento nativo de Reset y arranca desde el disco montado.

**Validación funcional:** el usuario confirmó que la selección/carga del `.HDI`, el Reset y el arranque del juego dentro del emulador integrado funcionaron correctamente.

## Implementación técnica

En la implementación temporal de `GamingOverlayHost/src/main.cpp`:

- `Juego → Cargar juego (.HDI)…` usa el identificador de menú del host `kMenuLoadHdi = 0x5105`.
- El host localiza el HWND hijo de NP2kai dentro del viewport mediante `FindEmulatorChildWindow`.
- `PostEmulatorCommand` envía `WM_COMMAND` al HWND de NP2kai.
- La carga invoca `IDM_SCSI0OPEN = 40421` (`kNp2CommandLoadScsi0`), que abre el diálogo nativo **SCSI #0 → Open**.
- `Juego → Reset (iniciar juego)` usa `kMenuResetGame = 0x5106` y envía `IDM_RESET = 40101` (`kNp2CommandReset`) al mismo HWND hijo.
- El Reset se ejecuta en NP2kai; el host no reinicia directamente el proceso ni emula la lógica de arranque.

El envío se realiza con:

```cpp
PostMessageW(emulator, WM_COMMAND, MAKEWPARAM(commandId, 0), 0);
```

Los controles del host son un puente temporal hacia los comandos existentes del emulador.

## Por qué se descartó la ruta HDD IPC anterior

La implementación previa intentaba transferir la solicitud de montaje desde el host mediante una ruta propia de `WM_COPYDATA` (identificador `PC98`). Esa ruta se retiró. La solución validada evita duplicar el montaje y delega la selección y apertura de la imagen al manejador SCSI nativo de NP2kai.

El canal `WM_COPYDATA` para volumen/frontend es independiente y no forma parte de este flujo de carga HDI.

## Menú temporal

La rama de pruebas añade:

- **Juego**
  - Cargar juego (.HDI)…
  - Reset (iniciar juego)
- **Pantalla**
  - Modo ventana
  - Pantalla completa
  - Opciones de pantalla…

Los controles de pantalla son independientes del flujo HDI. Esta documentación no autoriza a recuperar el antiguo menú HDD/Reset del contenedor ni a modificar el frontend/CSS.

## Dependencias y límites

- GamingOverlayHost y NP2kai deben ejecutarse en el mismo paquete integrado.
- NP2kai debe estar disponible como ventana hija del viewport para que el host encuentre su HWND.
- El selector de archivo es el diálogo nativo de NP2kai.
- El montaje se realiza en SCSI #0.
- El Reset se envía después de montar el disco; si NP2kai muestra su confirmación nativa, debe aceptarse.
- Este procedimiento documenta el flujo manual probado. No afirma que exista automatización del selector de archivos ni que el host detecte por sí mismo cuándo terminó el montaje.

## Historial de implementación y validación

- Rama del host: `test/temporary-np2-controls`.
- Commit de carga HDI mediante diálogo nativo: `14ffd3958732c09dc3803ca18369043aa21cd06f`.
- Commit de restauración del Reset nativo: `ceb8781426f486dc3fb05d7dde8aa5562e028a97`.
- Compilación Release x64 del paquete con Reset: GitHub Actions run `44954787323`.
- **Prueba manual confirmada por el usuario:** carga HDI + Reset + arranque dentro de NP2kai integrado.

## Posible reutilización futura

Este patrón puede reutilizarse para exponer otras operaciones nativas de NP2kai desde el host: localizar la ventana hija y enviar un `WM_COMMAND` existente, siempre que se comprueben el identificador, el contexto de ventana y el comportamiento del manejador en modo integrado.

Antes de convertirlo en funcionalidad permanente, revisar si conviene mantener el menú temporal, integrarlo en un menú definitivo o conectarlo al launcher. No reintroducir el protocolo HDD IPC retirado sin una necesidad técnica demostrada.
