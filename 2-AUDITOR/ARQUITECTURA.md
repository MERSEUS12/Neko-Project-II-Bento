# Arquitectura del Gestor y Auditor de Instalación

## Decisiones confirmadas

- Distribución: tres descargas independientes (Auditor, Frontend y Emulador).
- El Auditor se ejecuta primero y permite elegir la carpeta de instalación.
- El Auditor vive en `2-auditor/` dentro de este repositorio.
- El primer incremento es de solo lectura: detectar y diagnosticar. No moverá, renombrará, sobrescribirá ni eliminará archivos.
- No se modificará el mecanismo actual de lanzamiento del frontend ni la carga/cambio de discos del emulador durante esta fase.

## Evidencia inspeccionada en los repositorios

Frontend dentro del monorepo Bento (`1-FRONTEND/frontend/`):
- Entrada detectada: `1-FRONTEND/frontend/iniciar_pc98.bat`.
- El archivo contiene el servidor Python y el frontend web.
- `BASE` se calcula desde el directorio del propio archivo.
- Configuración: `1-FRONTEND/frontend/config.json`.
- La estructura antigua `1-FRONTED/` se mantiene como compatibilidad de detección, no como ruta principal.
- Datos de biblioteca/usuario: `1-FRONTED/datos.json`.
- La clave `emulador` de config.json contiene actualmente una ruta absoluta al ejecutable.
- El lanzamiento actual conserva el ejecutable y el disco como argumentos: `subprocess.Popen([exe, g["path"]], cwd=os.path.dirname(exe), env=env)`.
- El INI que el frontend espera se llama actualmente `np21.ini` y se busca junto al ejecutable configurado.
- La biblioteca admite múltiples formatos de imagen; el escaneo recorre subdirectorios.

Emulador, repositorio `MERSEUS12/NP2kai-v2`, rama `feature/d3d9-fps-telemetry`:
- El workflow Windows x64 compila el target CMake `NP21kai_windows`.
- El workflow publica `build/NP21kai_windows.exe` y los PDB.
- La documentación de compilación identifica también el ejecutable Windows NP21.
- La configuración actual del frontend muestra una instalación previa con `np21nt_x64.exe`. No se asumirá que ese nombre y el artefacto actual son intercambiables: el Auditor comprobará el archivo real.

## Componentes

1. **Selector y descubrimiento**: permite elegir una carpeta y localizar frontend, emulador y configuración.
2. **Motor de detección**: identifica componentes por estructura, contenido y referencias; los nombres son pistas, no prueba suficiente.
3. **Validador**: comprueba rutas, existencia, formato de configuración, ejecutable PE y archivos requeridos.
4. **Manifiesto**: registra rutas relativas a la raíz de instalación y versión de esquema. Se escribirá solo después de validar el diseño y con copia de seguridad.
5. **Organizador/reparador**: fase posterior, con vista previa, confirmación explícita, respaldo y rollback.
6. **Lanzador**: fase posterior. Solo arrancará el frontend cuando el manifiesto y las dependencias estén validados.

## Modelo de instalación objetivo

La raíz elegida por el usuario contendrá los tres componentes independientes. El Auditor no exigirá que las tres descargas se extraigan previamente en una estructura rígida: primero detectará lo que existe y mostrará qué falta. La organización de carpetas será una operación explícita y reversible.

El manifiesto usará rutas relativas, por ejemplo:
- `frontend.entry`: ruta real al archivo de entrada detectado.
- `frontend.config`: ruta real a config.json.
- `emulator.executable`: ruta real al EXE validado.
- `emulator.ini`: ruta real al INI detectado.
- `library.root`: carpeta de juegos elegida/configurada.
- `schema_version`, `installation_id`, fecha y estado de validación.

No se codificará como requisito un nombre fijo de EXE ni una ruta fija de instalación.

## Reglas de seguridad

- Nunca borrar archivos desconocidos.
- Nunca reemplazar config.json, datos.json, perfiles Shader, BIOS, discos o biblioteca sin respaldo y confirmación.
- No resolver ambigüedades escogiendo el primer resultado.
- No modificar argumentos, orden, directorio de trabajo ni entorno del lanzamiento actual.
- Las actualizaciones se prepararán en una carpeta temporal, se validarán y solo entonces se aplicarán; siempre habrá rollback.
- El manifiesto será la fuente de rutas para futuras versiones, pero durante la transición el frontend actual seguirá usando su config.json sin cambios.

## Fases de implementación

- Fase 1: auditor de solo lectura y reporte de detección.
- Fase 2: manifiesto versionado y migración controlada de rutas.
- Fase 3: organización de carpetas con vista previa y rollback.
- Fase 4: integración mínima del frontend con el manifiesto, preservando el flujo de lanzamiento.
- Fase 5: actualizador independiente para las tres descargas.
- Fase 6: empaquetado Windows x64 y pruebas de regresión.

## Estado de esta entrega

El diagnóstico de `auditor.py` sigue siendo de solo lectura. Incluye selector de carpeta, diagnóstico de frontend/configuración, validación de cabecera PE del emulador, detección de candidatos ambiguos, comprobación de `np21.ini` y revisión de la biblioteca configurada. El motor también incorpora `configure_games_library()`: guarda la ruta absoluta elegida en `config.json`, conserva las demás claves y crea una copia de seguridad antes de escribir. Esta función está cubierta por pruebas, pero todavía debe conectarse a los flujos gráfico automático y manual. No crea manifiesto, no repara y no inicia el frontend.

Se añadieron pruebas unitarias para carpeta vacía, configuración corrupta, emulador e INI válidos, candidatos múltiples e INI ausente. El workflow de Windows x64 ejecuta esas pruebas antes de empaquetar el ejecutable.

El paquete final previsto para el usuario es `Auditor.exe`, compilado con PyInstaller en Windows x64. El runtime de Python queda incluido; el PC de destino no necesita Python. La compilación aún debe completarse y probarse en Windows antes de declarar estable el binario. El empaquetado inicial conserva consola visible para no ocultar los diagnósticos.

**Pendiente de validar:** la ejecución de las pruebas más recientes en GitHub Actions, el arranque del EXE empaquetado en Windows, la detección sobre una instalación real y la integración de la selección de biblioteca en las interfaces automática y manual. No se considera terminada la interfaz gráfica de instalación hasta probar ambos recorridos.
