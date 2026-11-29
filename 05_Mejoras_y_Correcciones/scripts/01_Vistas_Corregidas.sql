-- =====================================================================
-- EA4 - Proyecto integrador Jardinería
-- Script 05-01: Capa corregida (vistas) sobre el data mart
-- Base de datos: calidad_jardineria      Usuario: analista_calidad
-- ---------------------------------------------------------------------
-- Las correcciones se implementan como VISTAS: no copian datos y no
-- modifican jardineria, staging ni dm_jardineria. Cada vista conserva el
-- valor original junto al valor corregido para que la corrección sea
-- trazable.
--
--  Regla   Prueba(s)              Corrección
--  COR-01  DQ-C02                 Costo 0 = costo desconocido (NULL); no se
--                                 calcula margen con un costo inexistente.
--  COR-02  DQ-U02                 Renumeración consecutiva de las líneas de
--                                 cada pedido.
--  COR-03  DQ-N01..N05            Fecha de entrega imposible -> NULL y marca
--                                 de revisión para estados y fechas
--                                 contradictorios.
--  COR-04  DQ-C01                 Vista de pedidos que incluye los pedidos
--                                 sin líneas de detalle.
--  COR-05  DQ-V08                 Teléfonos inválidos marcados como
--                                 "Requiere verificación".
--  COR-06  DQ-N08, DQ-N09         Cartera por cliente: ventas, pagos, saldo
--                                 y alerta de exceso de crédito.
--  COR-07  DQ-N12                 Clasificación del precio cobrado
--                                 (Lista / Descuento / Recargo).
--  COR-08  DQ-N06                 Alerta de venta por debajo del costo.
--  COR-09  DQ-N13                 Precio atípico (< 50 % o > 150 % del de
--                                 lista): se marca y se excluye del análisis
--                                 de margen hasta verificarlo.
-- =====================================================================

SET NAMES utf8mb4 COLLATE utf8mb4_spanish_ci;   -- colación común para comparar textos de las tres bases
USE calidad_jardineria;

-- ---------------------------------------------------------------------
-- COR-01. Productos con costo conocido / desconocido
-- ---------------------------------------------------------------------
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_dim_producto_corregido AS
SELECT p.id_producto,
       p.id_producto_origen,
       p.codigo_producto,
       p.nombre_producto,
       p.nombre_categoria,
       p.proveedor,
       p.dimensiones,
       p.precio_venta_lista,
       p.precio_proveedor                               AS precio_proveedor_original,
       NULLIF(p.precio_proveedor, 0)                    AS precio_proveedor,
       (p.precio_proveedor > 0)                         AS costo_conocido,
       IF(p.precio_proveedor > 0, p.margen_unitario, NULL)   AS margen_unitario,
       IF(p.precio_proveedor > 0, p.margen_porcentaje, NULL) AS margen_porcentaje,
       p.rango_precio
FROM dm_jardineria.dim_producto p;

-- ---------------------------------------------------------------------
-- COR-05. Clientes: estado del teléfono
-- ---------------------------------------------------------------------
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_dim_cliente_corregido AS
SELECT c.id_cliente,
       c.id_cliente_origen,
       c.nombre_cliente,
       c.nombre_contacto,
       c.telefono,
       c.telefono_valido,
       IF(c.telefono_valido, 'Válido', 'Requiere verificación') AS telefono_estado,
       c.ciudad,
       c.region,
       c.pais,
       c.zona_comercial,
       c.mercado,
       c.limite_credito,
       c.segmento_credito,
       c.posible_duplicado,
       c.id_cliente_consolidado_origen
FROM dm_jardineria.dim_cliente c;

-- ---------------------------------------------------------------------
-- COR-03 y COR-04. Pedidos con su diagnóstico de calidad
--   Incluye todos los pedidos (también los que no tienen líneas) y marca
--   los que incumplen alguna regla de fechas o de estado.
-- ---------------------------------------------------------------------
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_pedido_calidad AS
SELECT p.id_pedido,
       p.id_cliente                                     AS id_cliente_origen,
       p.fecha_pedido,
       p.fecha_esperada,
       p.fecha_entrega                                  AS fecha_entrega_original,
       IF(p.fecha_entrega < p.fecha_pedido, NULL, p.fecha_entrega) AS fecha_entrega_valida,
       p.estado,
       (p.estado <> 'Rechazado')                        AS es_venta_efectiva,
       COALESCE(d.lineas, 0)                            AS lineas,
       COALESCE(d.unidades, 0)                          AS unidades,
       COALESCE(d.importe, 0)                           AS importe,
       (COALESCE(d.lineas, 0) > 0)                      AS tiene_detalle,
       CASE
         WHEN p.fecha_entrega < p.fecha_pedido               THEN 'Entrega anterior al pedido'
         WHEN p.fecha_esperada < p.fecha_pedido              THEN 'Fecha esperada anterior al pedido'
         WHEN p.estado = 'Entregado' AND p.fecha_entrega IS NULL THEN 'Entregado sin fecha de entrega'
         WHEN p.estado = 'Pendiente' AND p.fecha_entrega IS NOT NULL THEN 'Pendiente con fecha de entrega'
         WHEN p.estado = 'Rechazado' AND p.fecha_entrega IS NOT NULL THEN 'Rechazado con fecha de entrega'
         WHEN COALESCE(d.lineas, 0) = 0                      THEN 'Pedido sin líneas de detalle'
       END                                              AS regla_incumplida,
       (p.fecha_entrega < p.fecha_pedido
        OR p.fecha_esperada < p.fecha_pedido
        OR (p.estado = 'Entregado' AND p.fecha_entrega IS NULL)
        OR (p.estado IN ('Pendiente', 'Rechazado') AND p.fecha_entrega IS NOT NULL)
        OR COALESCE(d.lineas, 0) = 0) IS TRUE           AS requiere_revision
FROM staging.stg_pedido p
LEFT JOIN (SELECT id_pedido, COUNT(*) AS lineas, SUM(cantidad) AS unidades, SUM(importe) AS importe
             FROM staging.stg_detalle_pedido
            WHERE NOT es_duplicado
            GROUP BY id_pedido) d ON d.id_pedido = p.id_pedido;

-- ---------------------------------------------------------------------
-- COR-01, COR-02, COR-03, COR-07, COR-08 y COR-09. Hechos de ventas corregidos
-- ---------------------------------------------------------------------
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_hechos_ventas_corregido AS
SELECT h.id_venta,
       h.id_detalle_pedido_origen,
       h.id_pedido,
       s.numero_linea                                   AS numero_linea_original,
       ROW_NUMBER() OVER (PARTITION BY h.id_pedido
                          ORDER BY s.numero_linea, h.id_detalle_pedido_origen) AS numero_linea_corregido,
       h.id_tiempo, h.id_producto, h.id_cliente, h.id_empleado, h.id_oficina, h.id_estado,
       e.es_venta_efectiva,
       h.cantidad,
       h.precio_unitario,
       h.precio_lista,
       CASE WHEN h.precio_unitario < h.precio_lista THEN 'Descuento'
            WHEN h.precio_unitario > h.precio_lista THEN 'Recargo'
            ELSE 'Precio de lista' END                  AS tipo_precio,
       h.importe_venta,
       h.descuento,
       p.costo_conocido,
       h.costo_total                                    AS costo_total_original,
       IF(p.costo_conocido, h.costo_total, NULL)        AS costo_total_corregido,
       h.margen_bruto                                   AS margen_bruto_original,
       IF(p.costo_conocido, h.margen_bruto, NULL)       AS margen_bruto_corregido,
       (p.costo_conocido AND h.margen_bruto < 0)        AS venta_bajo_costo,
       (h.precio_unitario < 0.5 * h.precio_lista
        OR h.precio_unitario > 1.5 * h.precio_lista)    AS precio_atipico,
       (p.costo_conocido
        AND h.precio_unitario BETWEEN 0.5 * h.precio_lista AND 1.5 * h.precio_lista) AS incluir_en_margen,
       h.dias_entrega                                   AS dias_entrega_original,
       IF(v.fecha_entrega_valida IS NULL, NULL, h.dias_entrega)       AS dias_entrega_corregido,
       IF(v.fecha_entrega_valida IS NULL, NULL, h.entregado_a_tiempo) AS entregado_a_tiempo_corregido,
       v.requiere_revision                              AS pedido_requiere_revision,
       v.regla_incumplida
FROM dm_jardineria.hechos_ventas h
JOIN v_dim_producto_corregido        p ON p.id_producto       = h.id_producto
JOIN dm_jardineria.dim_estado_pedido e ON e.id_estado         = h.id_estado
JOIN staging.stg_detalle_pedido      s ON s.id_detalle_pedido = h.id_detalle_pedido_origen
JOIN v_pedido_calidad                v ON v.id_pedido         = h.id_pedido;

-- ---------------------------------------------------------------------
-- COR-06. Cartera por cliente: ventas efectivas, pagos y crédito
-- ---------------------------------------------------------------------
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_cartera_cliente AS
SELECT c.id_cliente,
       c.id_cliente_origen,
       c.nombre_cliente,
       c.limite_credito,
       COALESCE(v.total_vendido, 0)                     AS total_vendido,
       COALESCE(v.total_pendiente, 0)                   AS total_pendiente,
       COALESCE(v.total_rechazado, 0)                   AS total_rechazado,
       COALESCE(g.total_pagado, 0)                      AS total_pagado,
       COALESCE(v.total_vendido, 0) - COALESCE(g.total_pagado, 0) AS saldo,
       CASE
         WHEN COALESCE(v.total_vendido, 0) = 0 AND COALESCE(g.total_pagado, 0) = 0 THEN 'Sin movimientos'
         WHEN COALESCE(g.total_pagado, 0) > COALESCE(v.total_vendido, 0)           THEN 'Saldo a favor del cliente'
         WHEN COALESCE(g.total_pagado, 0) = COALESCE(v.total_vendido, 0)           THEN 'Al día'
         ELSE 'Saldo pendiente de pago'
       END                                              AS situacion,
       (COALESCE(v.total_pendiente, 0) > c.limite_credito) AS excede_credito
FROM dm_jardineria.dim_cliente c
LEFT JOIN (SELECT h.id_cliente,
                  SUM(IF(e.es_venta_efectiva, h.importe_venta, 0)) AS total_vendido,
                  SUM(IF(e.estado = 'Pendiente', h.importe_venta, 0)) AS total_pendiente,
                  SUM(IF(e.es_venta_efectiva, 0, h.importe_venta))  AS total_rechazado
             FROM dm_jardineria.hechos_ventas h
             JOIN dm_jardineria.dim_estado_pedido e ON e.id_estado = h.id_estado
            GROUP BY h.id_cliente) v ON v.id_cliente = c.id_cliente
LEFT JOIN (SELECT id_cliente, SUM(total) AS total_pagado
             FROM staging.stg_pago GROUP BY id_cliente) g ON g.id_cliente = c.id_cliente_origen;

-- ---------------------------------------------------------------------
-- COR-04. Resumen de pedidos por estado (incluye pedidos sin detalle,
--         que la tabla de hechos no puede contar)
-- ---------------------------------------------------------------------
CREATE OR REPLACE SQL SECURITY INVOKER VIEW v_resumen_pedidos_estado AS
SELECT v.estado,
       COUNT(*)                         AS pedidos_totales,
       SUM(v.tiene_detalle)             AS pedidos_con_detalle,
       SUM(NOT v.tiene_detalle)         AS pedidos_sin_detalle,
       SUM(v.requiere_revision)         AS pedidos_a_revisar,
       SUM(v.importe)                   AS importe
FROM v_pedido_calidad v
GROUP BY v.estado;

-- Verificación de las vistas creadas
SELECT table_name AS vista
FROM information_schema.views
WHERE table_schema = 'calidad_jardineria'
ORDER BY table_name;
