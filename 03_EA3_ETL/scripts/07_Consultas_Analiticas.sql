-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Script 07: Consultas analíticas sobre el data mart final
-- Base de datos: dm_jardineria
-- Responden a las preguntas de negocio de la EA1 (producto más vendido,
-- categoría, año) y a otras preguntas que habilita el enriquecimiento.
-- Salvo que se indique, se analizan solo ventas efectivas (se excluyen
-- los pedidos rechazados).
-- =====================================================================

USE dm_jardineria;

-- 1. Producto más vendido (top 10 por unidades)
SELECT RANK() OVER (ORDER BY unidades_vendidas DESC) AS puesto,
       codigo_producto, nombre_producto, nombre_categoria,
       pedidos, unidades_vendidas, importe_total, margen_total
FROM vw_ventas_producto
ORDER BY unidades_vendidas DESC
LIMIT 10;

-- 1.1 Comparación: producto más vendido incluyendo pedidos rechazados
--     (criterio usado en la EA1)
SELECT p.nombre_producto, SUM(h.cantidad) AS unidades_todas,
       SUM(IF(e.es_venta_efectiva, h.cantidad, 0)) AS unidades_efectivas
FROM hechos_ventas h
JOIN dim_producto      p ON p.id_producto = h.id_producto
JOIN dim_estado_pedido e ON e.id_estado   = h.id_estado
GROUP BY p.id_producto, p.nombre_producto
ORDER BY unidades_todas DESC
LIMIT 5;

-- 2. Productos con mayor importe de ventas (top 5)
SELECT nombre_producto, nombre_categoria, unidades_vendidas, importe_total, margen_total
FROM vw_ventas_producto
ORDER BY importe_total DESC
LIMIT 5;

-- 3. Ventas por categoría con participación porcentual
SELECT nombre_categoria,
       COUNT(*)                AS productos_vendidos,
       SUM(unidades_vendidas)  AS unidades,
       SUM(importe_total)      AS importe,
       SUM(margen_total)       AS margen,
       ROUND(SUM(importe_total) * 100 / SUM(SUM(importe_total)) OVER (), 2) AS participacion_pct
FROM vw_ventas_producto
GROUP BY nombre_categoria
ORDER BY importe DESC;

-- 4. Ventas por año con crecimiento frente al año anterior
SELECT anio,
       SUM(pedidos)       AS pedidos,
       SUM(unidades)      AS unidades,
       SUM(importe_total) AS importe,
       ROUND((SUM(importe_total) - LAG(SUM(importe_total)) OVER (ORDER BY anio)) * 100
             / LAG(SUM(importe_total)) OVER (ORDER BY anio), 2) AS crecimiento_pct
FROM vw_ventas_periodo
GROUP BY anio
ORDER BY anio;

-- 4.1 Ventas por trimestre
SELECT nombre_trimestre, pedidos, unidades, importe_total, margen_total
FROM vw_ventas_periodo
ORDER BY anio, trimestre;

-- 5. Ventas por zona comercial y país del cliente
SELECT zona_comercial, pais, mercado,
       SUM(clientes) AS clientes, SUM(pedidos) AS pedidos, SUM(importe_total) AS importe
FROM vw_ventas_geografia
GROUP BY zona_comercial, pais, mercado
ORDER BY importe DESC;

-- 6. Ranking de representantes de ventas
SELECT RANK() OVER (ORDER BY SUM(h.importe_venta) DESC) AS puesto,
       e.nombre_completo, o.codigo_oficina, o.ciudad,
       COUNT(DISTINCT h.id_cliente) AS clientes,
       COUNT(DISTINCT h.id_pedido)  AS pedidos,
       SUM(h.importe_venta)         AS importe
FROM hechos_ventas h
JOIN dim_empleado      e  ON e.id_empleado = h.id_empleado
JOIN dim_oficina       o  ON o.id_oficina  = h.id_oficina
JOIN dim_estado_pedido es ON es.id_estado  = h.id_estado
WHERE es.es_venta_efectiva
GROUP BY e.id_empleado, e.nombre_completo, o.codigo_oficina, o.ciudad
ORDER BY importe DESC;

-- 7. Clientes con mayor compra (consolidando el cliente duplicado)
SELECT c.id_cliente_consolidado_origen AS cliente,
       MIN(c.nombre_cliente)           AS nombre_cliente,
       COUNT(DISTINCT c.id_cliente)    AS registros_cliente,
       COUNT(DISTINCT h.id_pedido)     AS pedidos,
       SUM(h.importe_venta)            AS importe
FROM hechos_ventas h
JOIN dim_cliente       c  ON c.id_cliente = h.id_cliente
JOIN dim_estado_pedido es ON es.id_estado = h.id_estado
WHERE es.es_venta_efectiva
GROUP BY c.id_cliente_consolidado_origen
ORDER BY importe DESC
LIMIT 10;

-- 8. Cumplimiento de entregas por año (pedidos entregados)
SELECT t.anio,
       COUNT(DISTINCT h.id_pedido)                                     AS pedidos_entregados,
       COUNT(DISTINCT IF(h.entregado_a_tiempo = 1, h.id_pedido, NULL)) AS a_tiempo,
       COUNT(DISTINCT IF(h.entregado_a_tiempo = 0, h.id_pedido, NULL)) AS con_retraso,
       ROUND(AVG(h.dias_entrega), 1)                                   AS dias_promedio
FROM hechos_ventas h
JOIN dim_tiempo t ON t.id_tiempo = h.id_tiempo
WHERE h.entregado_a_tiempo IS NOT NULL
GROUP BY t.anio
ORDER BY t.anio;

-- 9. Ventas por rango de precio y margen
SELECT rango_precio,
       SUM(unidades_vendidas) AS unidades,
       SUM(importe_total)     AS importe,
       SUM(margen_total)      AS margen,
       ROUND(SUM(margen_total) * 100 / SUM(importe_total), 2) AS margen_pct
FROM vw_ventas_producto
GROUP BY rango_precio
ORDER BY FIELD(rango_precio, 'Bajo', 'Medio', 'Alto');

-- 10. Alertas para el negocio: líneas vendidas por debajo del costo
SELECT h.id_pedido, p.nombre_producto, h.cantidad, h.precio_unitario,
       p.precio_proveedor, h.precio_lista, h.margen_bruto
FROM hechos_ventas h
JOIN dim_producto p ON p.id_producto = h.id_producto
WHERE h.margen_bruto < 0
ORDER BY h.margen_bruto;

-- 11. Impacto de los pedidos rechazados
SELECT e.estado, e.es_venta_efectiva,
       COUNT(DISTINCT h.id_pedido) AS pedidos,
       SUM(h.cantidad)             AS unidades,
       SUM(h.importe_venta)        AS importe
FROM hechos_ventas h
JOIN dim_estado_pedido e ON e.id_estado = h.id_estado
GROUP BY e.estado, e.es_venta_efectiva
ORDER BY importe DESC;
