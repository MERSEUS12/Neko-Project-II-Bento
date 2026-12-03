# 2-auditor

Gestor y Auditor de Instalación independiente de Neko Project II.

## Distribución e instalación

La distribución final consta de tres descargas independientes: **Auditor**, **Frontend** y **Emulador**. El Auditor se ejecuta primero y permite seleccionar la carpeta raíz donde se encuentran o se instalarán los componentes.

**El PC de destino no necesita tener Python instalado.** El usuario final ejecutará `Auditor.exe`, generado en Windows x64 con PyInstaller e incluyendo el runtime de Python y las dependencias necesarias. Python 3.11 y PyInstaller se utilizan únicamente en el entorno de desarrollo/compilación.

> El ejecutable todavía no se considera una publicación estable hasta que la compilación de GitHub Actions y la prueba en Windows se completen correctamente. La versión de código fuente se puede ejecutar desde un entorno de desarrollo con Python.

## Primera versión: diagnóstico de solo lectura

- `auditor.py`: abre un selector de carpetas y analiza la instalación elegida sin modificarla.
- `engine/frontend_config.py`: guarda la ruta absoluta de la biblioteca seleccionada en `config.json`, conserva el resto de opciones y respalda la configuración anterior. La función está implementada y probada, pero aún falta conectarla a las pantallas automática y manual.
- `ARQUITECTURA.md`: decisiones, evidencias inspeccionadas, modelo de manifiesto y fases de desarrollo.
- `build_windows.ps1`: genera `dist/Auditor.exe` en un equipo Windows de desarrollo.
- `requirements-build.txt`: fija la versión de PyInstaller usada para compilar.
- `.github/workflows/build-auditor-windows.yml`: prueba y compila Auditor para Windows x64, genera `Auditor-Windows-x64.zip` y `SHA256SUMS.txt` como artefactos de Actions. Al ejecutar manualmente el workflow con `publish_release=true`, publica un GitHub Release independiente de Auditor y lo marca como el Release más reciente del repositorio.

Para ejecutar el código fuente desde un entorno de desarrollo con Python 3.11 y Tkinter:

```powershell
py -3.11 auditor.py
```

Para compilar el ejecutable autónomo en Windows, desde PowerShell:

```powershell
.\build_windows.ps1
```

El resultado se genera en `dist/Auditor.exe`. El ejecutable actual conserva una consola para mostrar el informe y los errores; se prioriza que el diagnóstico sea visible mientras validamos el comportamiento real del empaquetado. Una interfaz de resultados completamente gráfica se abordará después, sin ocultar errores durante esta fase.

El flujo de diagnóstico de esta primera versión es estrictamente de solo lectura. La función independiente de configuración de biblioteca sí escribe únicamente `carpeta_juegos` en `config.json` cuando la invoque el futuro flujo de instalación; crea una copia de seguridad y no mueve ni reorganiza los juegos. Todavía no está conectada a una interfaz de instalación automática o manual. Las rutas ambiguas o ausentes se informan; no se elige un ejecutable al azar.

## Próximas fases

1. Ejecutar la compilación y validar `Auditor.exe` en Windows x64 sin Python instalado.
2. Completar las pruebas automatizadas y validar la detección en instalaciones reales.
3. Conectar la selección de carpeta de juegos a los recorridos automático y manual, y verificar el valor guardado en `1-FRONTEND/frontend/config.json`.
3. Generar manifiesto versionado con rutas relativas y respaldo.
4. Organizar carpetas mediante vista previa, confirmación y rollback.
5. Adaptar el frontend para consumir el manifiesto sin alterar el flujo de lanzamiento.
6. Añadir actualización independiente para las tres descargas.

Consulta [ARQUITECTURA.md](ARQUITECTURA.md) para conocer las reglas de seguridad y los detalles técnicos.


## Interfaz gráfica Electron (integración en curso)

La interfaz aprobada de dos modalidades ya está incorporada en `electron/`:
- **Instalación automática**: solicita raíz Bento y biblioteca de juegos.
- **Instalación manual**: además solicita EXE e INI y permite marcar Frontend, emulador y GamingOverlayHost.
- Los selectores usan diálogos nativos de Windows; el renderer no tiene acceso directo al sistema de archivos.
- Al guardar, se conserva la ruta absoluta de la biblioteca en `config.json` y se registra la selección en `installation.json`, con respaldo de los documentos anteriores.

Esta entrega implementa la interfaz y el guardado de rutas/selecciones. **Todavía no descarga ni instala los tres componentes**; esa conexión se completará en la siguiente etapa. Los shaders CRT siguen siendo parte del paquete base y no son un componente descargable separado.

El workflow de Windows compila el núcleo Python y empaqueta la interfaz Electron como aplicación Windows x64. El artefacto se considera validado únicamente cuando ese workflow termine correctamente y la aplicación se pruebe en Windows.

La publicación de GitHub Releases está reservada a Auditor: el paquete descargable incluye únicamente la aplicación Auditor y su ejecutable auxiliar integrado, acompañado de su SHA-256. No empaqueta Frontend, NP2kai ni GamingOverlayHost. Las compilaciones automáticas por cambios en `main` generan artefactos de Actions; la publicación del Release se realiza mediante ejecución manual del workflow para evitar crear Releases en cada commit.


### Catálogo de versiones estables

`core/github_releases.py` consulta los Releases del monorepo y resuelve los tres artefactos publicados:
- `frontend-windows-x64.zip` → Frontend.
- `emulator-windows-x64.zip` → NP2kai.
- `overlay-windows-x64.zip` → GamingOverlayHost.

Solo acepta Releases no marcados como borrador o prerelease, y exige el SHA-256 publicado por GitHub antes de permitir que el gestor de descargas valide el archivo. La detección reconoce el Frontend Electron empaquetado en `1-FRONTEND/resources/frontend`, además de la estructura fuente y la estructura antigua.
