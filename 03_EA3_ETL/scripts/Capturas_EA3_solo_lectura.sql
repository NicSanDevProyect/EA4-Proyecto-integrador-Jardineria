-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Consultas de evidencia (solo lectura)
-- Reúne las consultas de verificación y análisis de los scripts 00, 06
-- y 07 para mostrar los resultados de la ejecución 1 del proceso ETL
-- sin volver a ejecutarlo. No crea, borra ni modifica datos.
-- =====================================================================

-- script 00, consulta 3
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

-- script 00, consulta 5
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

-- script 00, consulta 7.1
SELECT id_cliente, nombre_cliente, pais, telefono
FROM staging.stg_cliente
WHERE telefono REGEXP '[^0-9]'
   OR CHAR_LENGTH(telefono) NOT IN (9, 10)
ORDER BY pais, id_cliente;

-- script 00, consulta 7.2
SELECT id_cliente, nombre_cliente, ciudad, region, pais
FROM staging.stg_cliente
WHERE region IS NULL
   OR region IN ('Fuenlabrada', 'Canarias', 'Cadiz', 'Barcelona')
   OR ciudad IN ('Canarias', 'Santa cruz de Tenerife', 'Montornes del valles')
ORDER BY id_cliente;

-- Resumen de la ejecución 1
SELECT id_ejecucion, fecha_inicio, fecha_fin, estado, usuario, mensaje
FROM staging.etl_ejecucion
WHERE id_ejecucion = 1;

-- Bitácora de la ejecución 1
SELECT etapa, objeto, filas_leidas, filas_escritas, filas_rechazadas, estado, mensaje
FROM staging.etl_bitacora
WHERE id_ejecucion = 1
ORDER BY id_bitacora;

-- script 06, consulta 2
SELECT prueba, esperado, obtenido, resultado
FROM staging.etl_validacion
WHERE id_ejecucion = 1
ORDER BY id_validacion;

-- script 06, consulta 3
SELECT 'Productos' AS entidad,
       (SELECT COUNT(*) FROM jardineria.producto)        AS origen,
       (SELECT COUNT(*) FROM staging.stg_producto)       AS staging,
       (SELECT COUNT(*) FROM staging.tr_dim_producto)    AS transformacion,
       (SELECT COUNT(*) FROM dm_jardineria.dim_producto) AS data_mart
UNION ALL SELECT 'Clientes',
       (SELECT COUNT(*) FROM jardineria.cliente), (SELECT COUNT(*) FROM staging.stg_cliente),
       (SELECT COUNT(*) FROM staging.tr_dim_cliente), (SELECT COUNT(*) FROM dm_jardineria.dim_cliente)
UNION ALL SELECT 'Empleados',
       (SELECT COUNT(*) FROM jardineria.empleado), (SELECT COUNT(*) FROM staging.stg_empleado),
       (SELECT COUNT(*) FROM staging.tr_dim_empleado), (SELECT COUNT(*) FROM dm_jardineria.dim_empleado)
UNION ALL SELECT 'Oficinas',
       (SELECT COUNT(*) FROM jardineria.oficina), (SELECT COUNT(*) FROM staging.stg_oficina),
       (SELECT COUNT(*) FROM staging.tr_dim_oficina), (SELECT COUNT(*) FROM dm_jardineria.dim_oficina)
UNION ALL SELECT 'Estados de pedido',
       (SELECT COUNT(DISTINCT estado) FROM jardineria.pedido),
       (SELECT COUNT(DISTINCT estado) FROM staging.stg_pedido),
       (SELECT COUNT(*) FROM staging.tr_dim_estado_pedido),
       (SELECT COUNT(*) FROM dm_jardineria.dim_estado_pedido)
UNION ALL SELECT 'Líneas de pedido (hechos)',
       (SELECT COUNT(*) FROM jardineria.detalle_pedido), (SELECT COUNT(*) FROM staging.stg_detalle_pedido),
       (SELECT COUNT(*) FROM staging.tr_hechos_ventas), (SELECT COUNT(*) FROM dm_jardineria.hechos_ventas)
UNION ALL SELECT 'Unidades vendidas',
       (SELECT SUM(cantidad) FROM jardineria.detalle_pedido),
       (SELECT SUM(cantidad) FROM staging.stg_detalle_pedido),
       (SELECT SUM(cantidad) FROM staging.tr_hechos_ventas),
       (SELECT SUM(cantidad) FROM dm_jardineria.hechos_ventas)
UNION ALL SELECT 'Importe de ventas',
       (SELECT SUM(cantidad * precio_unidad) FROM jardineria.detalle_pedido),
       (SELECT SUM(importe) FROM staging.stg_detalle_pedido),
       (SELECT SUM(importe_venta) FROM staging.tr_hechos_ventas),
       (SELECT SUM(importe_venta) FROM dm_jardineria.hechos_ventas);

-- script 06, consulta 4
SELECT r.tabla_origen, r.id_registro, r.motivo, d.id_pedido, d.id_producto,
       d.cantidad, d.precio_unidad, d.importe
FROM staging.etl_rechazo r
JOIN staging.stg_detalle_pedido d ON d.id_detalle_pedido = r.id_registro
WHERE r.id_ejecucion = 1;

-- script 06, consulta 5.1
SELECT s.id_cliente, s.nombre_cliente AS nombre_antes, d.nombre_cliente AS nombre_despues,
       s.telefono AS telefono_antes, d.telefono AS telefono_despues, d.telefono_valido,
       CONCAT(s.ciudad, ' / ', COALESCE(s.region, 'NULL')) AS ubicacion_antes,
       CONCAT(d.ciudad, ' / ', d.region) AS ubicacion_despues
FROM staging.stg_cliente s
JOIN dm_jardineria.dim_cliente d ON d.id_cliente_origen = s.id_cliente
WHERE BINARY s.nombre_cliente <> BINARY d.nombre_cliente
   OR s.ciudad <> d.ciudad
   OR NOT (s.region <=> d.region)
   OR d.telefono_valido = 0
   OR s.telefono REGEXP '[^0-9]'
ORDER BY s.id_cliente;

-- script 06, consulta 5.2
SELECT s.codigo_oficina, s.ciudad AS ciudad_antes, d.ciudad AS ciudad_despues,
       s.region AS region_antes, d.region AS region_despues, d.zona_comercial,
       s.codigo_postal AS cp_antes, d.codigo_postal AS cp_despues
FROM staging.stg_oficina s
JOIN dm_jardineria.dim_oficina d ON d.id_oficina_origen = s.id_oficina;

-- script 06, consulta 5.3
SELECT s.nombre_producto AS nombre_antes, d.nombre_producto AS nombre_despues,
       d.nombre_categoria, d.rango_precio, d.margen_porcentaje
FROM staging.stg_producto s
JOIN dm_jardineria.dim_producto d ON d.id_producto_origen = s.id_producto
WHERE s.nombre_producto <> d.nombre_producto;

-- script 06, consulta 5.4
SELECT nivel_jerarquico, puesto, COUNT(*) AS empleados
FROM dm_jardineria.dim_empleado
GROUP BY nivel_jerarquico, puesto
ORDER BY nivel_jerarquico, puesto;

-- script 06, consulta 5.5
SELECT h.id_pedido, t.fecha, p.nombre_producto, c.nombre_cliente, h.cantidad,
       h.precio_unitario, h.precio_lista, h.importe_venta, h.descuento,
       h.margen_bruto, h.dias_entrega, h.entregado_a_tiempo
FROM dm_jardineria.hechos_ventas h
JOIN dm_jardineria.dim_tiempo   t ON t.id_tiempo   = h.id_tiempo
JOIN dm_jardineria.dim_producto p ON p.id_producto = h.id_producto
JOIN dm_jardineria.dim_cliente  c ON c.id_cliente  = h.id_cliente
ORDER BY h.id_detalle_pedido_origen
LIMIT 10;

-- script 07, consulta 1
SELECT RANK() OVER (ORDER BY unidades_vendidas DESC) AS puesto,
       codigo_producto, nombre_producto, nombre_categoria,
       pedidos, unidades_vendidas, importe_total, margen_total
FROM dm_jardineria.vw_ventas_producto
ORDER BY unidades_vendidas DESC
LIMIT 10;

-- script 07, consulta 3
SELECT nombre_categoria,
       COUNT(*)                AS productos_vendidos,
       SUM(unidades_vendidas)  AS unidades,
       SUM(importe_total)      AS importe,
       SUM(margen_total)       AS margen,
       ROUND(SUM(importe_total) * 100 / SUM(SUM(importe_total)) OVER (), 2) AS participacion_pct
FROM dm_jardineria.vw_ventas_producto
GROUP BY nombre_categoria
ORDER BY importe DESC;

-- script 07, consulta 4
SELECT anio,
       SUM(pedidos)       AS pedidos,
       SUM(unidades)      AS unidades,
       SUM(importe_total) AS importe,
       ROUND((SUM(importe_total) - LAG(SUM(importe_total)) OVER (ORDER BY anio)) * 100
             / LAG(SUM(importe_total)) OVER (ORDER BY anio), 2) AS crecimiento_pct
FROM dm_jardineria.vw_ventas_periodo
GROUP BY anio
ORDER BY anio;

-- script 07, consulta 5
SELECT zona_comercial, pais, mercado,
       SUM(clientes) AS clientes, SUM(pedidos) AS pedidos, SUM(importe_total) AS importe
FROM dm_jardineria.vw_ventas_geografia
GROUP BY zona_comercial, pais, mercado
ORDER BY importe DESC;

-- script 07, consulta 6
SELECT RANK() OVER (ORDER BY SUM(h.importe_venta) DESC) AS puesto,
       e.nombre_completo, o.codigo_oficina, o.ciudad,
       COUNT(DISTINCT h.id_cliente) AS clientes,
       COUNT(DISTINCT h.id_pedido)  AS pedidos,
       SUM(h.importe_venta)         AS importe
FROM dm_jardineria.hechos_ventas h
JOIN dm_jardineria.dim_empleado      e  ON e.id_empleado = h.id_empleado
JOIN dm_jardineria.dim_oficina       o  ON o.id_oficina  = h.id_oficina
JOIN dm_jardineria.dim_estado_pedido es ON es.id_estado  = h.id_estado
WHERE es.es_venta_efectiva
GROUP BY e.id_empleado, e.nombre_completo, o.codigo_oficina, o.ciudad
ORDER BY importe DESC;

-- script 07, consulta 8
SELECT t.anio,
       COUNT(DISTINCT h.id_pedido)                                     AS pedidos_entregados,
       COUNT(DISTINCT IF(h.entregado_a_tiempo = 1, h.id_pedido, NULL)) AS a_tiempo,
       COUNT(DISTINCT IF(h.entregado_a_tiempo = 0, h.id_pedido, NULL)) AS con_retraso,
       ROUND(AVG(h.dias_entrega), 1)                                   AS dias_promedio
FROM dm_jardineria.hechos_ventas h
JOIN dm_jardineria.dim_tiempo t ON t.id_tiempo = h.id_tiempo
WHERE h.entregado_a_tiempo IS NOT NULL
GROUP BY t.anio
ORDER BY t.anio;

-- script 07, consulta 10
SELECT h.id_pedido, p.nombre_producto, h.cantidad, h.precio_unitario,
       p.precio_proveedor, h.precio_lista, h.margen_bruto
FROM dm_jardineria.hechos_ventas h
JOIN dm_jardineria.dim_producto p ON p.id_producto = h.id_producto
WHERE h.margen_bruto < 0
ORDER BY h.margen_bruto;

-- script 07, consulta 11
SELECT e.estado, e.es_venta_efectiva,
       COUNT(DISTINCT h.id_pedido) AS pedidos,
       SUM(h.cantidad)             AS unidades,
       SUM(h.importe_venta)        AS importe
FROM dm_jardineria.hechos_ventas h
JOIN dm_jardineria.dim_estado_pedido e ON e.id_estado = h.id_estado
GROUP BY e.estado, e.es_venta_efectiva
ORDER BY importe DESC;
