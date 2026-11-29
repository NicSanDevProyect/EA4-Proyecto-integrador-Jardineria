-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Script 00: Preparación. Revisión del modelo estrella y verificación
--            de la disponibilidad y consistencia de la base staging
-- Motor: MySQL 8.4 (ejecutar en MySQL Workbench)
-- Este script es de solo lectura: no modifica ningún dato.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Disponibilidad de las bases de datos del proyecto
--    Se esperan: jardineria (origen) y staging (EA2).
--    dm_jardineria (destino) se crea en el script 04.
-- ---------------------------------------------------------------------
SELECT s.schema_name                AS base_datos,
       s.default_character_set_name AS juego_caracteres,
       s.default_collation_name     AS colacion,
       (SELECT COUNT(*) FROM information_schema.tables t
         WHERE t.table_schema = s.schema_name)  AS tablas
FROM information_schema.schemata s
WHERE s.schema_name IN ('jardineria', 'staging', 'dm_jardineria')
ORDER BY s.schema_name;

-- ---------------------------------------------------------------------
-- 2. Estructura de staging: tablas, filas y columnas
-- ---------------------------------------------------------------------
SELECT t.table_name    AS tabla,
       t.table_comment AS descripcion,
       (SELECT COUNT(*) FROM information_schema.columns c
         WHERE c.table_schema = t.table_schema
           AND c.table_name   = t.table_name) AS columnas
FROM information_schema.tables t
WHERE t.table_schema = 'staging'
  AND t.table_name LIKE 'stg\_%'
ORDER BY t.table_name;

-- ---------------------------------------------------------------------
-- 3. Consistencia de volumen: origen vs. staging (conteo exacto)
-- ---------------------------------------------------------------------
SELECT v.tabla, v.origen, v.staging, v.origen - v.staging AS diferencia,
       IF(v.origen = v.staging, 'OK', 'REVISAR') AS resultado
FROM (
  SELECT 'oficina' AS tabla,
         (SELECT COUNT(*) FROM jardineria.oficina) AS origen,
         (SELECT COUNT(*) FROM staging.stg_oficina) AS staging
  UNION ALL SELECT 'empleado',
         (SELECT COUNT(*) FROM jardineria.empleado), (SELECT COUNT(*) FROM staging.stg_empleado)
  UNION ALL SELECT 'Categoria_producto',
         (SELECT COUNT(*) FROM jardineria.Categoria_producto), (SELECT COUNT(*) FROM staging.stg_categoria_producto)
  UNION ALL SELECT 'producto',
         (SELECT COUNT(*) FROM jardineria.producto), (SELECT COUNT(*) FROM staging.stg_producto)
  UNION ALL SELECT 'cliente',
         (SELECT COUNT(*) FROM jardineria.cliente), (SELECT COUNT(*) FROM staging.stg_cliente)
  UNION ALL SELECT 'pedido',
         (SELECT COUNT(*) FROM jardineria.pedido), (SELECT COUNT(*) FROM staging.stg_pedido)
  UNION ALL SELECT 'detalle_pedido',
         (SELECT COUNT(*) FROM jardineria.detalle_pedido), (SELECT COUNT(*) FROM staging.stg_detalle_pedido)
  UNION ALL SELECT 'pago',
         (SELECT COUNT(*) FROM jardineria.pago), (SELECT COUNT(*) FROM staging.stg_pago)
) AS v;

-- ---------------------------------------------------------------------
-- 4. Consistencia de valores: totales de control origen vs. staging
-- ---------------------------------------------------------------------
SELECT 'Unidades vendidas' AS indicador,
       (SELECT SUM(cantidad) FROM jardineria.detalle_pedido) AS origen,
       (SELECT SUM(cantidad) FROM staging.stg_detalle_pedido) AS staging
UNION ALL
SELECT 'Importe de ventas',
       (SELECT SUM(cantidad * precio_unidad) FROM jardineria.detalle_pedido),
       (SELECT SUM(importe) FROM staging.stg_detalle_pedido)
UNION ALL
SELECT 'Total pagado',
       (SELECT SUM(total) FROM jardineria.pago),
       (SELECT SUM(total) FROM staging.stg_pago);

-- ---------------------------------------------------------------------
-- 5. Integridad referencial dentro de staging (no tiene claves foráneas,
--    por eso se comprueba con consultas). Todas deben devolver 0.
-- ---------------------------------------------------------------------
SELECT 'Líneas sin pedido' AS regla, COUNT(*) AS huerfanos
FROM staging.stg_detalle_pedido d
LEFT JOIN staging.stg_pedido p ON p.id_pedido = d.id_pedido WHERE p.id_pedido IS NULL
UNION ALL
SELECT 'Líneas sin producto', COUNT(*)
FROM staging.stg_detalle_pedido d
LEFT JOIN staging.stg_producto p ON p.id_producto = d.id_producto WHERE p.id_producto IS NULL
UNION ALL
SELECT 'Pedidos sin cliente', COUNT(*)
FROM staging.stg_pedido p
LEFT JOIN staging.stg_cliente c ON c.id_cliente = p.id_cliente WHERE c.id_cliente IS NULL
UNION ALL
SELECT 'Clientes sin representante válido', COUNT(*)
FROM staging.stg_cliente c
LEFT JOIN staging.stg_empleado e ON e.id_empleado = c.id_empleado_rep_ventas WHERE e.id_empleado IS NULL
UNION ALL
SELECT 'Empleados sin oficina', COUNT(*)
FROM staging.stg_empleado e
LEFT JOIN staging.stg_oficina o ON o.id_oficina = e.id_oficina WHERE o.id_oficina IS NULL
UNION ALL
SELECT 'Productos sin categoría', COUNT(*)
FROM staging.stg_producto p
LEFT JOIN staging.stg_categoria_producto c ON c.id_categoria = p.id_categoria WHERE c.id_categoria IS NULL;

-- ---------------------------------------------------------------------
-- 6. Problemas de calidad ya marcados en staging (EA2) que la
--    transformación debe tratar antes de cargar el data mart
-- ---------------------------------------------------------------------
SELECT regla, tabla, COUNT(*) AS registros
FROM staging.stg_hallazgo_calidad
GROUP BY regla, tabla
ORDER BY registros DESC;

-- ---------------------------------------------------------------------
-- 7. Discrepancias adicionales detectadas en la revisión (EA3)
-- ---------------------------------------------------------------------
-- 7.1 Teléfonos de clientes con formatos distintos (paréntesis, guiones,
--     prefijo de país incluido o no)
SELECT id_cliente, nombre_cliente, pais, telefono
FROM staging.stg_cliente
WHERE telefono REGEXP '[^0-9]'
   OR CHAR_LENGTH(telefono) NOT IN (9, 10)
ORDER BY pais, id_cliente;

-- 7.2 Región nula, invertida con la ciudad o escrita de varias formas
SELECT id_cliente, nombre_cliente, ciudad, region, pais
FROM staging.stg_cliente
WHERE region IS NULL
   OR region IN ('Fuenlabrada', 'Canarias', 'Cadiz', 'Barcelona')
   OR ciudad IN ('Canarias', 'Santa cruz de Tenerife', 'Montornes del valles')
ORDER BY id_cliente;

-- 7.3 Oficinas cuya "región" es una zona comercial o una abreviatura
SELECT id_oficina, codigo_oficina, ciudad, region, codigo_postal
FROM staging.stg_oficina
WHERE region IN ('EMEA', 'APAC', 'MA', 'CA', 'Chiyoda-Ku')
   OR codigo_postal REGEXP '[A-Za-z]';

-- 7.4 Categorías escritas sin tilde y nombres de cliente en minúscula
SELECT id_categoria, nombre_categoria FROM staging.stg_categoria_producto;
SELECT id_cliente, nombre_cliente FROM staging.stg_cliente
WHERE BINARY nombre_cliente = BINARY LOWER(nombre_cliente);

-- 7.5 Productos con precio de venta en la línea distinto al de catálogo
SELECT COUNT(*) AS lineas_con_descuento_o_recargo
FROM staging.stg_detalle_pedido d
JOIN staging.stg_producto p ON p.id_producto = d.id_producto
WHERE d.precio_unidad <> p.precio_venta;
