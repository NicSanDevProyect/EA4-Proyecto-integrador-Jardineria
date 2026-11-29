-- =====================================================================
-- EA4 - Proyecto integrador Jardinería
-- Script 05-02: Bitácora de las correcciones aplicadas en la capa corregida
-- Base de datos: calidad_jardineria      Usuario: analista_calidad
-- Requisito: script 05-01 (vistas corregidas).
-- ---------------------------------------------------------------------
-- sp_dq_registrar_correcciones documenta, registro por registro, cada
-- valor que la capa corregida cambia respecto al data mart original:
-- regla, prueba que lo detectó, campo, valor original y valor corregido.
-- La clave única (regla, objeto, registro, campo) impide duplicados: si
-- el procedimiento se ejecuta otra vez, solo actualiza la fila existente.
-- =====================================================================

SET NAMES utf8mb4 COLLATE utf8mb4_spanish_ci;   -- colación común para comparar textos de las tres bases
USE calidad_jardineria;

DROP PROCEDURE IF EXISTS sp_dq_registrar_correcciones;

DELIMITER $$

CREATE PROCEDURE sp_dq_registrar_correcciones()
SQL SECURITY INVOKER
BEGIN
  DECLARE v_mensaje VARCHAR(500);
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_mensaje = MESSAGE_TEXT;
    ROLLBACK;
    RESIGNAL;
  END;

  START TRANSACTION;

  INSERT INTO dq_correccion (codigo_regla, codigo_prueba, objeto, id_registro, campo,
                             valor_original, valor_corregido, regla)
  SELECT * FROM (
    -- COR-01: costo del proveedor 0 -> desconocido
    SELECT 'COR-01' AS codigo_regla, 'DQ-C02' AS codigo_prueba, 'v_dim_producto_corregido' AS objeto,
           CAST(id_producto_origen AS CHAR) AS id_registro, 'precio_proveedor' AS campo,
           CAST(precio_proveedor_original AS CHAR) AS valor_original, 'NULL' AS valor_corregido,
           'Costo 0 tratado como costo desconocido' AS regla
      FROM v_dim_producto_corregido WHERE costo_conocido = 0
    UNION ALL
    SELECT 'COR-01', 'DQ-C02', 'v_hechos_ventas_corregido', CAST(id_detalle_pedido_origen AS CHAR),
           'margen_bruto', CAST(margen_bruto_original AS CHAR), 'NULL',
           'Margen no calculable: el costo del producto es desconocido'
      FROM v_hechos_ventas_corregido WHERE costo_conocido = 0
    UNION ALL
    -- COR-02: renumeración de líneas
    SELECT 'COR-02', 'DQ-U02', 'v_hechos_ventas_corregido', CAST(id_detalle_pedido_origen AS CHAR),
           'numero_linea', CAST(numero_linea_original AS CHAR), CAST(numero_linea_corregido AS CHAR),
           'Número de línea consecutivo y único dentro del pedido'
      FROM v_hechos_ventas_corregido WHERE numero_linea_original <> numero_linea_corregido
    UNION ALL
    -- COR-03: fecha de entrega imposible
    SELECT 'COR-03', 'DQ-N02', 'v_pedido_calidad', CAST(id_pedido AS CHAR),
           'fecha_entrega', CAST(fecha_entrega_original AS CHAR), 'NULL',
           'Fecha de entrega anterior a la fecha del pedido'
      FROM v_pedido_calidad WHERE fecha_entrega_original < fecha_pedido
    UNION ALL
    -- COR-03: pedidos marcados para revisión por fechas o estados contradictorios
    SELECT 'COR-03',
           CASE regla_incumplida
             WHEN 'Entrega anterior al pedido'        THEN 'DQ-N02'
             WHEN 'Fecha esperada anterior al pedido' THEN 'DQ-N01'
             WHEN 'Entregado sin fecha de entrega'    THEN 'DQ-N03'
             WHEN 'Pendiente con fecha de entrega'    THEN 'DQ-N04'
             WHEN 'Rechazado con fecha de entrega'    THEN 'DQ-N05'
           END,
           'v_pedido_calidad', CAST(id_pedido AS CHAR), 'requiere_revision', '0', '1', regla_incumplida
      FROM v_pedido_calidad
     WHERE requiere_revision = 1 AND regla_incumplida <> 'Pedido sin líneas de detalle'
    UNION ALL
    -- COR-04: pedidos sin detalle incluidos en la vista de pedidos
    SELECT 'COR-04', 'DQ-C01', 'v_pedido_calidad', CAST(id_pedido AS CHAR),
           'tiene_detalle', 'Ausente del data mart', 'Incluido con 0 líneas',
           CONCAT('Pedido ', estado, ' sin líneas de detalle')
      FROM v_pedido_calidad WHERE tiene_detalle = 0
    UNION ALL
    -- COR-05: teléfonos inválidos
    SELECT 'COR-05', 'DQ-V08', 'v_dim_cliente_corregido', CAST(id_cliente_origen AS CHAR),
           'telefono_estado', telefono, telefono_estado,
           'Teléfono con longitud distinta a la del país'
      FROM v_dim_cliente_corregido WHERE telefono_valido = 0
    UNION ALL
    -- COR-06: clientes con saldo a favor
    SELECT 'COR-06', 'DQ-N09', 'v_cartera_cliente', CAST(id_cliente_origen AS CHAR),
           'situacion', CONCAT('Pagado ', total_pagado, ' / vendido ', total_vendido), situacion,
           'Pagos superiores a las ventas efectivas'
      FROM v_cartera_cliente WHERE situacion = 'Saldo a favor del cliente'
    UNION ALL
    -- COR-06: clientes que exceden su límite de crédito
    SELECT 'COR-06', 'DQ-N08', 'v_cartera_cliente', CAST(id_cliente_origen AS CHAR),
           'excede_credito', CONCAT('Pendiente ', total_pendiente, ' / límite ', limite_credito), '1',
           'Pedidos pendientes por encima del límite de crédito'
      FROM v_cartera_cliente WHERE excede_credito = 1
    UNION ALL
    -- COR-07: recargos sobre el precio de lista
    SELECT 'COR-07', 'DQ-N12', 'v_hechos_ventas_corregido', CAST(id_detalle_pedido_origen AS CHAR),
           'tipo_precio', CONCAT(precio_unitario, ' > ', precio_lista), tipo_precio,
           'Precio cobrado superior al de lista'
      FROM v_hechos_ventas_corregido WHERE tipo_precio = 'Recargo'
    UNION ALL
    -- COR-08: ventas por debajo del costo
    SELECT 'COR-08', 'DQ-N06', 'v_hechos_ventas_corregido', CAST(id_detalle_pedido_origen AS CHAR),
           'venta_bajo_costo', CAST(margen_bruto_original AS CHAR), '1',
           'Alerta: línea vendida por debajo del costo'
      FROM v_hechos_ventas_corregido WHERE venta_bajo_costo = 1
    UNION ALL
    -- COR-09: precio atípico excluido del análisis de margen
    SELECT 'COR-09', 'DQ-N13', 'v_hechos_ventas_corregido', CAST(id_detalle_pedido_origen AS CHAR),
           'incluir_en_margen', CONCAT('Cobrado ', precio_unitario, ' / lista ', precio_lista), '0',
           'Precio atípico: se excluye del margen hasta verificarlo'
      FROM v_hechos_ventas_corregido WHERE precio_atipico = 1
  ) AS c
  ON DUPLICATE KEY UPDATE
    codigo_prueba   = c.codigo_prueba,
    valor_original  = c.valor_original,
    valor_corregido = c.valor_corregido,
    regla           = c.regla;

  COMMIT;
END$$

DELIMITER ;

-- Ejecución
CALL sp_dq_registrar_correcciones();

-- Resumen de las correcciones por regla
SELECT codigo_regla, codigo_prueba, objeto, campo, COUNT(*) AS registros_corregidos
FROM dq_correccion
GROUP BY codigo_regla, codigo_prueba, objeto, campo
ORDER BY codigo_regla, codigo_prueba;

-- Detalle (valor original -> valor corregido)
SELECT codigo_regla, codigo_prueba, objeto, id_registro, campo, valor_original, valor_corregido, regla
FROM dq_correccion
ORDER BY codigo_regla, codigo_prueba, CAST(id_registro AS UNSIGNED);
