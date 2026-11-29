-- =====================================================================
-- EA2 - Creación de una base de datos Staging para Jardinería
-- Script 04: Construcción y verificación de los backups (BK)
-- Motor: MySQL Workbench
-- =====================================================================
-- Los backups se generan con la utilidad mysqldump, que es la misma
-- herramienta que usa MySQL Workbench en Server > Data Export.
--
-- OPCIÓN A. MySQL Workbench (interfaz gráfica)
--   1. Menú Server > Data Export.
--   2. Marcar el esquema jardineria (y luego, en otra exportación, staging).
--   3. En "Objects to Export" marcar Dump Stored Procedures and Functions,
--      Dump Events y Dump Triggers.
--   4. Elegir "Export to Self-Contained File" e indicar el nombre:
--        BK_jardineria.sql   /   BK_staging.sql
--   5. Marcar "Include Create Schema" y pulsar Start Export.
-- Verificación posterior a la restauración: conteo exacto de registros
-- (debe coincidir con la bitácora de la carga y con el origen)
SELECT 'jardineria' AS base_datos,
       (SELECT COUNT(*) FROM jardineria.oficina)            AS oficinas,
       (SELECT COUNT(*) FROM jardineria.empleado)           AS empleados,
       (SELECT COUNT(*) FROM jardineria.Categoria_producto) AS categorias,
       (SELECT COUNT(*) FROM jardineria.producto)           AS productos,
       (SELECT COUNT(*) FROM jardineria.cliente)            AS clientes,
       (SELECT COUNT(*) FROM jardineria.pedido)             AS pedidos,
       (SELECT COUNT(*) FROM jardineria.detalle_pedido)     AS lineas,
       (SELECT COUNT(*) FROM jardineria.pago)               AS pagos
UNION ALL
SELECT 'staging' AS base_datos,
       (SELECT COUNT(*) FROM staging.stg_oficina)            AS oficinas,
       (SELECT COUNT(*) FROM staging.stg_empleado)           AS empleados,
       (SELECT COUNT(*) FROM staging.stg_categoria_producto) AS categorias,
       (SELECT COUNT(*) FROM staging.stg_producto)           AS productos,
       (SELECT COUNT(*) FROM staging.stg_cliente)            AS clientes,
       (SELECT COUNT(*) FROM staging.stg_pedido)             AS pedidos,
       (SELECT COUNT(*) FROM staging.stg_detalle_pedido)     AS lineas,
       (SELECT COUNT(*) FROM staging.stg_pago)               AS pagos;
