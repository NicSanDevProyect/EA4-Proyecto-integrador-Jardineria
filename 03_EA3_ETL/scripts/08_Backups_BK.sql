-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Script 08: Copias de seguridad (BK) de las bases de datos trabajadas
-- =====================================================================
-- Los respaldos se generan con mysqldump (la utilidad que usa MySQL
-- Workbench en Server > Data Export). Se incluyen rutinas (--routines),
-- porque staging contiene los procedimientos del proceso ETL, y vistas.
--
-- Desde la consola (PowerShell o CMD), en la carpeta Backups:
--
--   mysqldump -u root -p --databases jardineria    --routines --events --triggers ^
--             --single-transaction --set-gtid-purged=OFF > BK_jardineria.sql
--   mysqldump -u root -p --databases staging       --routines --events --triggers ^
--             --single-transaction --set-gtid-purged=OFF > BK_staging.sql
--   mysqldump -u root -p --databases dm_jardineria --routines --events --triggers ^
--             --single-transaction --set-gtid-purged=OFF > BK_dm_jardineria.sql
--
-- La opción --databases agrega CREATE DATABASE y USE, de modo que cada
-- archivo restaura la base de datos completa. Las cláusulas DEFINER se
-- retiran del archivo para que la restauración funcione con cualquier
-- usuario administrador.
--
-- Restauración (en este orden, porque staging lee de jardineria y
-- el proceso ETL escribe en dm_jardineria):
--   mysql -u root -p < BK_jardineria.sql
--   mysql -u root -p < BK_staging.sql
--   mysql -u root -p < BK_dm_jardineria.sql
-- o en MySQL Workbench: File > Open SQL Script y ejecutar (rayo).
-- =====================================================================

-- Verificación posterior a la restauración: conteos del data mart
SELECT 'dim_tiempo' AS tabla, COUNT(*) AS filas FROM dm_jardineria.dim_tiempo
UNION ALL SELECT 'dim_producto',      COUNT(*) FROM dm_jardineria.dim_producto
UNION ALL SELECT 'dim_cliente',       COUNT(*) FROM dm_jardineria.dim_cliente
UNION ALL SELECT 'dim_empleado',      COUNT(*) FROM dm_jardineria.dim_empleado
UNION ALL SELECT 'dim_oficina',       COUNT(*) FROM dm_jardineria.dim_oficina
UNION ALL SELECT 'dim_estado_pedido', COUNT(*) FROM dm_jardineria.dim_estado_pedido
UNION ALL SELECT 'hechos_ventas',     COUNT(*) FROM dm_jardineria.hechos_ventas;

-- Rutinas del proceso ETL restauradas en staging (deben ser 6)
SELECT routine_name AS procedimiento, routine_type AS tipo
FROM information_schema.routines
WHERE routine_schema = 'staging'
ORDER BY routine_name;

-- Totales de control del data mart (deben coincidir con la Tabla de
-- validación del informe: 317 líneas, 8 530 unidades, 217 038 de importe)
SELECT COUNT(*) AS lineas, SUM(cantidad) AS unidades, SUM(importe_venta) AS importe
FROM dm_jardineria.hechos_ventas;
