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

## Pruebas de calidad de datos

Se diseñaron **64 pruebas** en 9 dimensiones de calidad (completitud, unicidad, validez,
consistencia, exactitud, integridad referencial, conciliación, oportunidad y originalidad)
aplicadas a las capas origen (`jardineria`), `staging` y data mart (`dm_jardineria`).

| Fase | Pruebas | OK | Advertencias | Fallas |
|---|---|---|---|---|
| Diagnóstico (antes de corregir) | 64 | 46 (71,9 %) | 10 | 8 |
| Post-corrección | 64 | 64 (100 %) | 0 | 0 |

Hallazgos principales: precios atípicos (producto OR-247 cobrado a 8 frente a 462 de lista),
10 productos con costo 0, 13 pedidos sin líneas de detalle, pagos superiores a las ventas en
7 clientes y pedidos con estados y fechas contradictorios. Con las correcciones, el margen
bruto pasa de **0,01 %** a **19,98 %** de las ventas.

### Control de originalidad

- Las pruebas se ejecutan con el usuario `analista_calidad`, que **solo puede leer** las bases
  originales y escribe únicamente en el esquema `calidad_jardineria`.
- Las correcciones son **vistas** (`v_*_corregido`): no copian ni modifican datos y conservan
  el valor original junto al corregido (bitácora `dq_correccion`, 162 registros).
- Una huella SHA-256 de cada tabla demuestra que las **41 tablas originales no cambiaron**.

### Orden de ejecución

1. `04_Pruebas_Calidad_Datos/scripts/00_Crear_Usuario_y_Esquema_Calidad.sql` (con root; cambie la contraseña de ejemplo).
2. Cree un archivo `.cnf` **fuera del repositorio** con las credenciales de `analista_calidad`.
3. Ejecute todo y exporte los resultados:

   ```powershell
   .\04_Pruebas_Calidad_Datos\Ejecutar_Pruebas_Calidad.ps1 -Cnf "C:\ruta\calidad.cnf"
   ```

   o, en MySQL Workbench y en este orden: scripts `01` a `04` de `04_Pruebas_Calidad_Datos`,
   `01` a `03` de `05_Mejoras_y_Correcciones` y `05_Ejecutar_Post_Correccion.sql`.
4. `06_Consultas_Evidencias.sql` muestra los resultados registrados (solo lectura).

Los resultados exportados están en `04_Pruebas_Calidad_Datos/resultados/` y el informe completo
en `06_Documento_EA4/`.

## Etiquetas (tags)

| Etiqueta | Contenido |
|---|---|
| `v1-EA1` | Modelo estrella del data mart |
| `v2-EA2` | Base de datos staging |
| `v3-EA3` | Proceso ETL y data mart final |
| `v4-EA4` | Proyecto integrador con pruebas de calidad de datos |
