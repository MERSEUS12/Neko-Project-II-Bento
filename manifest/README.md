# Manifiestos — Neko Project II Bento

Este directorio distingue **dos cosas diferentes** que no deben confundirse:

## 1. Manifiesto de distribución (`bento.manifest.json`)

Describe **qué contiene esta integración**: versión global (aún sin asignar),
procedencia de cada componente (repo, rama, commit, modificaciones locales
incorporadas), dependencias de compilación, plataforma y hashes de artefactos.

- Se actualiza **al preparar una distribución**, no en cada ejecución.
- **No inventa números de versión**: `bento_version` queda `null` hasta que se
  decida el canal y la versión.
- Distingue explícitamente el `schema_version` del Auditor (1) de la versión
  del producto.

## 2. Configuración local de cada instalación (NO está aquí)

Son los archivos que cambian en cada equipo y **no forman parte del manifiesto**:

| Archivo | Módulo | Contenido |
|---|---|---|
| `1-FRONTEND/frontend/config.json` | frontend | Rutas absolutas (carpeta de juegos, emulador, contenedor) |
| `1-FRONTEND/frontend/datos.json` | frontend | Biblioteca del usuario: jugados, recientes, favoritos |
| `3-EMULATOR/config.json` | emulador | Copia de configuración con rutas locales |
| `crt_control.json` | frontend↔overlay | Estado CRT compartido (runtime) |

> Esos archivos contienen **rutas absolutas de este equipo**. En una
> distribución se entregan como plantilla y los completa el instalador/Auditor.

## Esquema de `bento.manifest.json`

```
schema_version      Esquema del propio manifiesto (entero)
product             Nombre del producto
bento_version       Versión global (null = sin decidir)
channel             estable | experimental (null = sin decidir)
platform            os, arch, toolchain, mínimo de Windows
provenance          fecha y método de integración; confirma que los
                    originales no se modificaron
components[]        id, path, source_repo, branch, commit,
                    local_modifications_incorporated, build_system,
                    tests, license
dependencies        external_build_time / runtime
artifact_hashes     hashes SHA-256 de los artefactos (al publicar)
```
