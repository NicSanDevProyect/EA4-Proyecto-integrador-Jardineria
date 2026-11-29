# EA4. Proyecto integrador - Jardinería

**Repositorio de todas las actividades del curso Bases de Datos II**
Institución Universitaria Digital de Antioquia (IU Digital)

| | |
|---|---|
| **Estudiante** | Nicolás A. Santa Ochoa |
| **Docente** | Carolina Márquez Narváez |
| **Fecha** | Noviembre de 2026 |
| **Motor** | MySQL 8.4 (MySQL Workbench) |

## Objetivo

Unificar en un solo repositorio de Git todo el trabajo desarrollado en las evidencias
de aprendizaje EA1, EA2 y EA3 (modelo estrella, base de datos *staging* y proceso ETL
del data mart de ventas de la empresa Jardinería) e incorporar un conjunto de
**pruebas de verificación de calidad de datos** sobre las tres capas del proyecto.

## Estructura del repositorio

```
.
├── 01_EA1_Modelo_Estrella/        EA1: modelo estrella del data mart
│   ├── docs/                      Informe entregado (PDF)
│   ├── scripts/                   Base origen jardineria y data mart inicial
│   └── diagramas/                 Modelo relacional y modelo estrella (Mermaid + PNG)
├── 02_EA2_Staging/                EA2: base de datos staging
│   ├── docs/                      Informe entregado (PDF)
│   ├── scripts/                   Perfilamiento, creación, carga, validación y backups
│   └── backups/                   BK_jardineria.sql y BK_staging.sql
├── 03_EA3_ETL/                    EA3: transformación y carga del data mart final
│   ├── docs/                      Informe entregado (PDF)
│   ├── scripts/                   Scripts 00 a 08 del proceso ETL
│   ├── backups/                   BK de jardineria, staging y dm_jardineria
│   └── img/                       Evidencias (capturas) de la ejecución
├── 04_Pruebas_Calidad_Datos/      EA4: pruebas de verificación de calidad de datos
│   ├── scripts/                   Scripts SQL de las pruebas
│   ├── resultados/                Resultados exportados de cada ejecución
│   └── evidencias/                Capturas de MySQL Workbench
├── 05_Mejoras_y_Correcciones/     EA4: correcciones sin alterar los datos originales
│   └── scripts/
└── 06_Documento_EA4/              Informe final del proyecto integrador (PDF)
```

> Los scripts originales de EA1, EA2 y EA3 se conservan **tal como se entregaron**.
> Todas las correcciones y mejoras se implementan en scripts nuevos de EA4.

## Etiquetas (tags)

| Etiqueta | Contenido |
|---|---|
| `v1-EA1` | Modelo estrella del data mart |
| `v2-EA2` | Base de datos staging |
| `v3-EA3` | Proceso ETL y data mart final |
| `v4-EA4` | Proyecto integrador con pruebas de calidad de datos |
