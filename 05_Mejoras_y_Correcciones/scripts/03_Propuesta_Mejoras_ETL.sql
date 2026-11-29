-- =====================================================================
-- EA4 - Proyecto integrador Jardinería
-- Script 05-03: Propuesta de mejoras al código de EA1, EA2 y EA3
-- ---------------------------------------------------------------------
-- IMPORTANTE: este script NO modifica las bases de datos. Para respetar
-- el control de originalidad, las mejoras al código del ETL se dejan
-- documentadas (bloques de comentario /* ... */) para aplicarlas en una
-- próxima versión del proceso. Solo se ejecutan las consultas de
-- IMPACTO, que son de lectura y cuantifican cada problema.
-- =====================================================================

SET NAMES utf8mb4 COLLATE utf8mb4_spanish_ci;

-- =====================================================================
-- M-01 (EA2, script 02_Cargar_Staging.sql)
-- Problema: los TRUNCATE se ejecutan ANTES de START TRANSACTION. TRUNCATE
-- confirma implícitamente, así que si la carga falla staging queda vacío
-- y no se puede deshacer.
-- Mejora: limpiar con DELETE dentro de la transacción (como ya hace EA3).
-- =====================================================================
/*
START TRANSACTION;
  DELETE FROM stg_detalle_pedido;
  DELETE FROM stg_pedido;
  -- ... resto de tablas en orden inverso a sus dependencias ...
  INSERT INTO stg_oficina (...) SELECT ... FROM jardineria.oficina;
  -- ... resto de cargas ...
COMMIT;
*/

-- =====================================================================
-- M-02 (EA2, script 02_Cargar_Staging.sql)
-- Problema: el resultado de "la última carga" se filtra con
-- fecha_carga = MAX(fecha_carga). Si la carga cruza el cambio de segundo
-- quedan filas por fuera.
-- Mejora: agrupar cada carga con un identificador de lote.
-- =====================================================================
/*
ALTER TABLE stg_control_carga ADD COLUMN id_lote INT NOT NULL DEFAULT 0;
SET @lote = (SELECT COALESCE(MAX(id_lote), 0) + 1 FROM stg_control_carga);
-- INSERT INTO stg_control_carga (..., id_lote) SELECT ..., @lote ...;
SELECT * FROM stg_control_carga WHERE id_lote = @lote;
*/

-- =====================================================================
-- M-03 (EA3, script 05_Carga_DataMart.sql, sp_etl_validar, prueba 12)
-- Problema: la prueba de hechos huérfanos revisa 5 dimensiones y omite
-- dim_estado_pedido.
-- Mejora: incluir la sexta dimensión (ya cubierta por la prueba DQ-I01).
-- =====================================================================
/*
LEFT JOIN dm_jardineria.dim_estado_pedido s ON s.id_estado = h.id_estado
...
WHERE ... OR s.id_estado IS NULL
*/

-- =====================================================================
-- M-04 (EA3, sp_etl_ejecutar)
-- Problema: cada procedimiento (extraer, transformar, cargar) abre y
-- confirma su propia transacción. Si falla la carga, la extracción y la
-- transformación ya quedaron confirmadas: no hay atomicidad de punta a
-- punta.
-- Mejora: los subprocedimientos no confirman; el orquestador abre una
-- sola transacción y hace COMMIT o ROLLBACK de todo el proceso.
-- =====================================================================
/*
CREATE PROCEDURE sp_etl_ejecutar_v2()
BEGIN
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
  INSERT INTO etl_ejecucion (usuario) VALUES (CURRENT_USER());
  SET @id = LAST_INSERT_ID();
  START TRANSACTION;
    CALL sp_etl_extraer_v2(@id);      -- sin START TRANSACTION / COMMIT internos
    CALL sp_etl_transformar_v2(@id);
    CALL sp_etl_cargar_dm_v2(@id);
  COMMIT;
  CALL sp_etl_validar(@id);
END;
*/

-- =====================================================================
-- M-05 (EA1 y EA3, transformación de productos y hechos)
-- Problema: COALESCE(precio_proveedor, 0) y los precios de proveedor en 0
-- se usan como costo real. El costo queda en 0 y el margen en 100 %.
-- Mejora: tratar 0 y NULL como costo desconocido (como la vista
-- v_hechos_ventas_corregido, COR-01).
-- =====================================================================
/*
ALTER TABLE dm_jardineria.dim_producto
  MODIFY precio_proveedor DECIMAL(15,2) NULL,
  ADD COLUMN costo_conocido BOOLEAN NOT NULL DEFAULT TRUE;
-- en sp_etl_transformar:
--   NULLIF(p.precio_proveedor, 0)                       AS precio_proveedor,
--   IF(NULLIF(p.precio_proveedor, 0) IS NULL, NULL,
--      d.cantidad * (d.precio_unidad - p.precio_proveedor)) AS margen_bruto
*/

-- Impacto M-05: margen que se reporta sin costo real
SELECT COUNT(*)                         AS lineas_con_costo_desconocido,
       SUM(h.importe_venta)             AS importe_afectado,
       SUM(h.margen_bruto)              AS margen_reportado_sin_costo,
       ROUND(100 * SUM(h.margen_bruto) /
             (SELECT SUM(margen_bruto) FROM dm_jardineria.hechos_ventas), 2) AS porcentaje_del_margen_total
FROM dm_jardineria.hechos_ventas h
JOIN dm_jardineria.dim_producto p ON p.id_producto = h.id_producto
WHERE p.precio_proveedor = 0;

-- =====================================================================
-- M-06 (EA2 y EA3, reglas de calidad de stg_pedido)
-- Problema: las reglas de inconsistencia no detectan pedidos Pendiente o
-- Rechazado con fecha de entrega.
-- Mejora: ampliar la marca inconsistencia_fechas.
-- =====================================================================
/*
(fecha_esperada < fecha_pedido
 OR COALESCE(fecha_entrega < fecha_pedido, FALSE)
 OR (estado = 'Entregado' AND fecha_entrega IS NULL)
 OR (estado IN ('Pendiente', 'Rechazado') AND fecha_entrega IS NOT NULL))
*/

-- Impacto M-06
SELECT estado, COUNT(*) AS pedidos_con_fecha_de_entrega_contradictoria
FROM staging.stg_pedido
WHERE estado IN ('Pendiente', 'Rechazado') AND fecha_entrega IS NOT NULL
  AND inconsistencia_fechas = 0
GROUP BY estado;

-- =====================================================================
-- M-07 (EA1 y EA3, diseño del modelo)
-- Problema: el grano de hechos_ventas es la línea de pedido; los 13
-- pedidos sin líneas no existen en el data mart, y los pagos no están
-- modelados, por lo que no se puede analizar la cartera.
-- Mejora: agregar una tabla de hechos de pagos que comparte las
-- dimensiones de tiempo y cliente (constelación de hechos).
-- =====================================================================
/*
CREATE TABLE dm_jardineria.hechos_pagos (
  id_pago_dm      BIGINT        NOT NULL AUTO_INCREMENT,
  id_tiempo       INT           NOT NULL,
  id_cliente      INT           NOT NULL,
  id_pago_origen  INT           NOT NULL,
  forma_pago      VARCHAR(40)   NOT NULL,
  total           DECIMAL(15,2) NOT NULL,
  PRIMARY KEY (id_pago_dm),
  UNIQUE KEY uq_hechos_pagos_origen (id_pago_origen),
  FOREIGN KEY (id_tiempo)  REFERENCES dm_jardineria.dim_tiempo (id_tiempo),
  FOREIGN KEY (id_cliente) REFERENCES dm_jardineria.dim_cliente (id_cliente)
);
*/

-- Impacto M-07: pagos sin fecha en el calendario actual (dim_tiempo)
SELECT COUNT(*) AS pagos, SUM(t.id_tiempo IS NULL) AS pagos_fuera_del_calendario
FROM staging.stg_pago g
LEFT JOIN dm_jardineria.dim_tiempo t ON t.fecha = g.fecha_pago;

-- =====================================================================
-- M-08 (EA2, staging): unicidad del número de línea
-- Mejora: registrar en stg_hallazgo_calidad las líneas repetidas dentro
-- de un pedido y renumerarlas en la transformación (COR-02).
-- =====================================================================
/*
INSERT INTO stg_hallazgo_calidad (tabla, id_registro, regla, descripcion)
SELECT 'stg_detalle_pedido', d.id_detalle_pedido, 'Número de línea repetido',
       CONCAT('Pedido ', d.id_pedido, ', línea ', d.numero_linea)
FROM stg_detalle_pedido d
WHERE EXISTS (SELECT 1 FROM stg_detalle_pedido o
               WHERE o.id_pedido = d.id_pedido AND o.numero_linea = d.numero_linea
                 AND o.id_producto <> d.id_producto AND o.id_detalle_pedido < d.id_detalle_pedido);
*/

-- =====================================================================
-- M-09 (EA3, sp_etl_cargar_dm): claves subrogadas estables
-- Problema: DELETE + INSERT de hechos_ventas genera un id_venta nuevo en
-- cada ejecución.
-- Mejora: UPSERT por id_detalle_pedido_origen (clave única existente).
-- =====================================================================
/*
INSERT INTO dm_jardineria.hechos_ventas (...) SELECT ... FROM tr_hechos_ventas h ...
ON DUPLICATE KEY UPDATE cantidad = VALUES(cantidad), importe_venta = VALUES(importe_venta), ...;
DELETE FROM dm_jardineria.hechos_ventas
 WHERE id_detalle_pedido_origen NOT IN (SELECT id_detalle_pedido_origen FROM tr_hechos_ventas);
*/
