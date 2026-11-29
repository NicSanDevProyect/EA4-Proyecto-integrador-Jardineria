-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Script 06: Ejecución del proceso ETL y verificación de la carga
-- Requisitos: scripts 01 a 05 ejecutados.
-- =====================================================================

USE staging;

-- ---------------------------------------------------------------------
-- 1. Ejecución del proceso completo (extracción -> transformación ->
--    carga -> validación). Devuelve el resumen de la ejecución y la
--    bitácora de cada paso.
-- ---------------------------------------------------------------------
CALL sp_etl_ejecutar();

-- ---------------------------------------------------------------------
-- 2. Resultado de las 14 pruebas de validación de la última ejecución
-- ---------------------------------------------------------------------
SELECT prueba, esperado, obtenido, resultado
FROM etl_validacion
WHERE id_ejecucion = (SELECT MAX(id_ejecucion) FROM etl_ejecucion)
ORDER BY id_validacion;

-- ---------------------------------------------------------------------
-- 3. Conciliación de registros entre las capas
--    origen -> staging (stg_) -> transformación (tr_) -> data mart
-- ---------------------------------------------------------------------
SELECT 'Productos' AS entidad,
       (SELECT COUNT(*) FROM jardineria.producto)        AS origen,
       (SELECT COUNT(*) FROM stg_producto)               AS staging,
       (SELECT COUNT(*) FROM tr_dim_producto)            AS transformacion,
       (SELECT COUNT(*) FROM dm_jardineria.dim_producto) AS data_mart
UNION ALL SELECT 'Clientes',
       (SELECT COUNT(*) FROM jardineria.cliente), (SELECT COUNT(*) FROM stg_cliente),
       (SELECT COUNT(*) FROM tr_dim_cliente), (SELECT COUNT(*) FROM dm_jardineria.dim_cliente)
UNION ALL SELECT 'Empleados',
       (SELECT COUNT(*) FROM jardineria.empleado), (SELECT COUNT(*) FROM stg_empleado),
       (SELECT COUNT(*) FROM tr_dim_empleado), (SELECT COUNT(*) FROM dm_jardineria.dim_empleado)
UNION ALL SELECT 'Oficinas',
       (SELECT COUNT(*) FROM jardineria.oficina), (SELECT COUNT(*) FROM stg_oficina),
       (SELECT COUNT(*) FROM tr_dim_oficina), (SELECT COUNT(*) FROM dm_jardineria.dim_oficina)
UNION ALL SELECT 'Estados de pedido',
       (SELECT COUNT(DISTINCT estado) FROM jardineria.pedido),
       (SELECT COUNT(DISTINCT estado) FROM stg_pedido),
       (SELECT COUNT(*) FROM tr_dim_estado_pedido),
       (SELECT COUNT(*) FROM dm_jardineria.dim_estado_pedido)
UNION ALL SELECT 'Líneas de pedido (hechos)',
       (SELECT COUNT(*) FROM jardineria.detalle_pedido), (SELECT COUNT(*) FROM stg_detalle_pedido),
       (SELECT COUNT(*) FROM tr_hechos_ventas), (SELECT COUNT(*) FROM dm_jardineria.hechos_ventas)
UNION ALL SELECT 'Unidades vendidas',
       (SELECT SUM(cantidad) FROM jardineria.detalle_pedido),
       (SELECT SUM(cantidad) FROM stg_detalle_pedido),
       (SELECT SUM(cantidad) FROM tr_hechos_ventas),
       (SELECT SUM(cantidad) FROM dm_jardineria.hechos_ventas)
UNION ALL SELECT 'Importe de ventas',
       (SELECT SUM(cantidad * precio_unidad) FROM jardineria.detalle_pedido),
       (SELECT SUM(importe) FROM stg_detalle_pedido),
       (SELECT SUM(importe_venta) FROM tr_hechos_ventas),
       (SELECT SUM(importe_venta) FROM dm_jardineria.hechos_ventas);

-- ---------------------------------------------------------------------
-- 4. Registros rechazados (no pasan al data mart) y su motivo
-- ---------------------------------------------------------------------
SELECT r.tabla_origen, r.id_registro, r.motivo, d.id_pedido, d.id_producto,
       d.cantidad, d.precio_unidad, d.importe
FROM etl_rechazo r
JOIN stg_detalle_pedido d ON d.id_detalle_pedido = r.id_registro
WHERE r.id_ejecucion = (SELECT MAX(id_ejecucion) FROM etl_ejecucion);

-- ---------------------------------------------------------------------
-- 5. Evidencia de las transformaciones (antes en staging / después en
--    el data mart)
-- ---------------------------------------------------------------------
-- 5.1 Clientes: nombre, teléfono, ciudad y región
SELECT s.id_cliente, s.nombre_cliente AS nombre_antes, d.nombre_cliente AS nombre_despues,
       s.telefono AS telefono_antes, d.telefono AS telefono_despues, d.telefono_valido,
       CONCAT(s.ciudad, ' / ', COALESCE(s.region, 'NULL')) AS ubicacion_antes,
       CONCAT(d.ciudad, ' / ', d.region) AS ubicacion_despues
FROM stg_cliente s
JOIN dm_jardineria.dim_cliente d ON d.id_cliente_origen = s.id_cliente
WHERE BINARY s.nombre_cliente <> BINARY d.nombre_cliente
   OR s.ciudad <> d.ciudad
   OR NOT (s.region <=> d.region)
   OR d.telefono_valido = 0
   OR s.telefono REGEXP '[^0-9]'
ORDER BY s.id_cliente;

-- 5.2 Oficinas: región administrativa, zona comercial y código postal
SELECT s.codigo_oficina, s.ciudad AS ciudad_antes, d.ciudad AS ciudad_despues,
       s.region AS region_antes, d.region AS region_despues, d.zona_comercial,
       s.codigo_postal AS cp_antes, d.codigo_postal AS cp_despues
FROM stg_oficina s
JOIN dm_jardineria.dim_oficina d ON d.id_oficina_origen = s.id_oficina;

-- 5.3 Productos y categorías
SELECT s.nombre_producto AS nombre_antes, d.nombre_producto AS nombre_despues,
       d.nombre_categoria, d.rango_precio, d.margen_porcentaje
FROM stg_producto s
JOIN dm_jardineria.dim_producto d ON d.id_producto_origen = s.id_producto
WHERE s.nombre_producto <> d.nombre_producto;

SELECT nombre_categoria, rango_precio, COUNT(*) AS productos
FROM dm_jardineria.dim_producto
GROUP BY nombre_categoria, rango_precio
ORDER BY nombre_categoria, FIELD(rango_precio, 'Bajo', 'Medio', 'Alto');

-- 5.4 Empleados: nivel jerárquico calculado con CTE recursiva
SELECT nivel_jerarquico, puesto, COUNT(*) AS empleados
FROM dm_jardineria.dim_empleado
GROUP BY nivel_jerarquico, puesto
ORDER BY nivel_jerarquico, puesto;

-- 5.5 Muestra de la tabla de hechos con sus medidas enriquecidas
SELECT h.id_pedido, t.fecha, p.nombre_producto, c.nombre_cliente, h.cantidad,
       h.precio_unitario, h.precio_lista, h.importe_venta, h.descuento,
       h.margen_bruto, h.dias_entrega, h.entregado_a_tiempo
FROM dm_jardineria.hechos_ventas h
JOIN dm_jardineria.dim_tiempo   t ON t.id_tiempo   = h.id_tiempo
JOIN dm_jardineria.dim_producto p ON p.id_producto = h.id_producto
JOIN dm_jardineria.dim_cliente  c ON c.id_cliente  = h.id_cliente
ORDER BY h.id_detalle_pedido_origen
LIMIT 10;

-- ---------------------------------------------------------------------
-- 6. Historial de ejecuciones del proceso
-- ---------------------------------------------------------------------
SELECT id_ejecucion, fecha_inicio, fecha_fin, estado, usuario, mensaje
FROM etl_ejecucion
ORDER BY id_ejecucion DESC;
