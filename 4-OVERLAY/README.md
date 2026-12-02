# GamingOverlayHost — Alternativa B

Contenedor Win32 x64 para ejecutar NP2kai como ventana hija y mostrar el overlay real del frontend mediante WebView2. El frontend y su CSS permanecen fuera de este repositorio y no se modifican.

## Arquitectura actual de esta rama

- GamingOverlayHost.exe crea una ventana principal normal, redimensionable.
- Dentro crea un viewport Win32 hijo que ocupa el área cliente.
- Lanza NP21kai_windows.exe como proceso separado, pasando el HWND del viewport mediante /parenthwnd:<decimal>.
- NP2kai crea su ventana principal con WS_CHILD dentro del viewport; D3D9 se fuerza a modo windowed cuando detecta un parent.
- WebView2 se crea sobre la ventana contenedora y carga los archivos estáticos desde la carpeta local overlay/ mediante SetVirtualHostNameToFolderMapping; no abre Microsoft Edge como navegador externo ni necesita un servidor HTTP para HTML/CSS/JS.
- Las llamadas dinámicas /api/shader, /api/audio y /api/proc siguen necesitando el backend funcional. Esta entrega localiza los recursos del frontend, pero no simula esas API ni declara completada su integración.
- Ctrl+F1 alterna la visibilidad del WebView2 sin ocultar el emulador.
- Al cerrar el contenedor, se solicita el cierre de NP2kai; si no responde en cinco segundos, se termina el proceso para evitar dejarlo huérfano.
- Si NP2kai termina por su cuenta, el host detecta la salida del proceso y cierra el contenedor.

## Distribución esperada para la primera prueba

Colocar los dos ejecutables en la misma carpeta:

```text
GameContainer/
  GamingOverlayHost.exe
  NP21kai_windows.exe
  overlay/
    index.html
    app.js
    styles.css
```

Requisitos:
- Windows x64.
- Microsoft WebView2 Runtime.
- Los archivos overlay/index.html, overlay/app.js y overlay/styles.css deben estar junto al host (el workflow los empaqueta automáticamente).
- El backend de las API dinámicas todavía no está integrado; los controles CRT, audio y telemetría mostrarán estado sin conexión hasta completar esa fase.
- Ambos ejecutables de la misma arquitectura (x64).

El host busca el emulador con el nombre fijo NP21kai_windows.exe junto a sí mismo.

## Referencia: carga temporal de juegos HDI

Se documentó en `docs/temporary-hdi-loading.md` el procedimiento probado desde la rama `test/temporary-np2-controls`: **Juego → Cargar juego (.HDI)… → seleccionar el disco en el diálogo nativo SCSI #0 → Juego → Reset**. El usuario confirmó que el juego arranca dentro del emulador integrado.

**Importante:** la documentación se conserva en `main` como referencia técnica para reutilización futura. Los controles de menú descritos pertenecen a la rama temporal de pruebas y no deben considerarse integrados en el código de esta rama por el solo hecho de que la documentación esté aquí.

## Argumentos para el launcher

El contenedor acepta parámetros para que el frontend/backend pueda iniciar el juego sin modificar este ejecutable:

```text
GamingOverlayHost.exe --emulator "C:\\Ruta\\NP21kai_windows.exe" --disk "C:\\Juegos\\Macross.hdi" --ini "C:\\Juegos\\np2.ini"
```

- `--emulator`: ruta del ejecutable; si se omite, busca NP21kai_windows.exe junto al host.
- `--disk`: ruta de disco. Se puede repetir hasta cuatro veces.
- `--ini`: configuración INI que se pasa a NP2kai.

Las rutas con espacios se admiten. El host valida que el ejecutable, los discos y el INI existan antes de lanzar NP2kai.

## Estado de validación

- [x] Host Win32 + WebView2 compila en Windows x64 mediante GitHub Actions.
- [x] NP2kai compila en Windows x64 con soporte de argumento parent HWND y modo D3D9 windowed en ventana hija.
- [ ] Arranque conjunto real en Windows y verificación de que NP2kai aparece dentro del viewport.
- [ ] Validación visual de WebView2 transparente sobre D3D9.
- [ ] Implementación y conexión real de /api/shader, /api/audio y /api/proc.
- [ ] Validación de resize, entrada de teclado/ratón y cierre coordinado.
- [ ] Integración del ciclo de vida con el launcher/backend sin doble lanzamiento.

La carga HDI y Reset descritos en la referencia anterior sí cuentan con una prueba funcional manual confirmada en la rama temporal. Esto no sustituye las validaciones de composición, entrada y ciclo de vida enumeradas aquí.

Importante: un build correcto no demuestra todavía que D3D9 y WebView2 compongan correctamente en tiempo de ejecución. Esa prueba conjunta sigue pendiente.

## Diagnóstico

Log del host:
```text
%LOCALAPPDATA%\\GamingOverlayHost\\host.log
```

Datos de WebView2:
```text
%LOCALAPPDATA%\\GamingOverlayHost\\WebView2
```
