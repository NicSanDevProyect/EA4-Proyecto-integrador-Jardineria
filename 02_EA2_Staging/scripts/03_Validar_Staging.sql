-- EA2 - Creación de una base de datos Staging para Jardinería
-- Script 03: Validación de los datos cargados en staging
-- Cada consulta indica el resultado esperado. Si todas lo cumplen, los
-- datos quedaron almacenados correctamente.

USE staging;

-- V1. Completitud: conteo origen vs. staging  (esperado: estado = OK)

SELECT tabla, origen, staging, IF(origen = staging, 'OK', 'ERROR') AS estado
FROM (
SELECT 'oficina' AS tabla,
       (SELECT COUNT(*) FROM jardineria.oficina) AS origen,
       (SELECT COUNT(*) FROM stg_oficina)        AS staging
UNION ALL SELECT 'empleado',
       (SELECT COUNT(*) FROM jardineria.empleado), (SELECT COUNT(*) FROM stg_empleado)
UNION ALL SELECT 'Categoria_producto',
       (SELECT COUNT(*) FROM jardineria.Categoria_producto), (SELECT COUNT(*) FROM stg_categoria_producto)
UNION ALL SELECT 'producto',
       (SELECT COUNT(*) FROM jardineria.producto), (SELECT COUNT(*) FROM stg_producto)
UNION ALL SELECT 'cliente',
       (SELECT COUNT(*) FROM jardineria.cliente), (SELECT COUNT(*) FROM stg_cliente)
UNION ALL SELECT 'pedido',
       (SELECT COUNT(*) FROM jardineria.pedido), (SELECT COUNT(*) FROM stg_pedido)
UNION ALL SELECT 'detalle_pedido',
       (SELECT COUNT(*) FROM jardineria.detalle_pedido), (SELECT COUNT(*) FROM stg_detalle_pedido)
UNION ALL SELECT 'pago',
       (SELECT COUNT(*) FROM jardineria.pago), (SELECT COUNT(*) FROM stg_pago)
) AS conteos;


-- V2. Exactitud: totales de control (esperado: diferencia = 0)

SELECT 'Importe total de líneas' AS control,
       (SELECT SUM(cantidad * precio_unidad) FROM jardineria.detalle_pedido) AS origen,
       (SELECT SUM(importe) FROM stg_detalle_pedido) AS staging,
       (SELECT SUM(importe) FROM stg_detalle_pedido)
     - (SELECT SUM(cantidad * precio_unidad) FROM jardineria.detalle_pedido) AS diferencia
UNION ALL
SELECT 'Unidades vendidas',
       (SELECT SUM(cantidad) FROM jardineria.detalle_pedido),
       (SELECT SUM(cantidad) FROM stg_detalle_pedido),
       (SELECT SUM(cantidad) FROM stg_detalle_pedido) - (SELECT SUM(cantidad) FROM jardineria.detalle_pedido)
UNION ALL
SELECT 'Total pagado',
       (SELECT SUM(total) FROM jardineria.pago),
       (SELECT SUM(total) FROM stg_pago),
       (SELECT SUM(total) FROM stg_pago) - (SELECT SUM(total) FROM jardineria.pago)
UNION ALL
SELECT 'Unidades en stock',
       (SELECT SUM(cantidad_en_stock) FROM jardineria.producto),
       (SELECT SUM(cantidad_en_stock) FROM stg_producto),
       (SELECT SUM(cantidad_en_stock) FROM stg_producto) - (SELECT SUM(cantidad_en_stock) FROM jardineria.producto)
UNION ALL
SELECT 'Límite de crédito total',
       (SELECT SUM(limite_credito) FROM jardineria.cliente),
       (SELECT SUM(limite_credito) FROM stg_cliente),
       (SELECT SUM(limite_credito) FROM stg_cliente) - (SELECT SUM(limite_credito) FROM jardineria.cliente);


-- V3. Exactitud fila a fila de las columnas que no se transforman
--     (EXCEPT devuelve las filas del origen que no están en staging;
--      esperado: 0 filas en cada consulta)

SELECT 'pago' AS tabla, COUNT(*) AS filas_distintas FROM (
  -- COLLATE iguala la colación del origen (utf8mb4_0900_ai_ci) con la de staging
  SELECT ID_pago, ID_cliente, id_transaccion COLLATE utf8mb4_spanish_ci, fecha_pago, total
  FROM jardineria.pago
  EXCEPT
  SELECT id_pago, id_cliente, id_transaccion, fecha_pago, total FROM stg_pago
) x
UNION ALL
SELECT 'detalle_pedido', COUNT(*) FROM (
  SELECT ID_detalle_pedido, ID_pedido, ID_producto, numero_linea, cantidad, precio_unidad
  FROM jardineria.detalle_pedido
  EXCEPT
  SELECT id_detalle_pedido, id_pedido, id_producto, numero_linea, cantidad, precio_unidad
  FROM stg_detalle_pedido
) x
UNION ALL
SELECT 'pedido', COUNT(*) FROM (
  SELECT ID_pedido, fecha_pedido, fecha_esperada, fecha_entrega, ID_cliente FROM jardineria.pedido
  EXCEPT
  SELECT id_pedido, fecha_pedido, fecha_esperada, fecha_entrega, id_cliente FROM stg_pedido
) x
UNION ALL
SELECT 'producto', COUNT(*) FROM (
  SELECT ID_producto, Categoria, cantidad_en_stock, precio_venta, precio_proveedor FROM jardineria.producto
  EXCEPT
  SELECT id_producto, id_categoria, cantidad_en_stock, precio_venta, precio_proveedor FROM stg_producto
) x
UNION ALL
SELECT 'cliente', COUNT(*) FROM (
  SELECT ID_cliente, ID_empleado_rep_ventas, limite_credito FROM jardineria.cliente
  EXCEPT
  SELECT id_cliente, id_empleado_rep_ventas, limite_credito FROM stg_cliente
) x
UNION ALL
SELECT 'empleado', COUNT(*) FROM (
  SELECT ID_empleado, ID_oficina, ID_jefe FROM jardineria.empleado
  EXCEPT
  SELECT id_empleado, id_oficina, id_jefe FROM stg_empleado
) x;


-- V4. Integridad referencial dentro de staging (esperado: 0 huérfanos)

SELECT 'Empleados con oficina inexistente' AS verificacion, COUNT(*) AS huerfanos
FROM stg_empleado e LEFT JOIN stg_oficina o ON o.id_oficina = e.id_oficina
WHERE o.id_oficina IS NULL
UNION ALL
SELECT 'Empleados con jefe inexistente', COUNT(*)
FROM stg_empleado e LEFT JOIN stg_empleado j ON j.id_empleado = e.id_jefe
WHERE e.id_jefe IS NOT NULL AND j.id_empleado IS NULL
UNION ALL
SELECT 'Productos con categoría inexistente', COUNT(*)
FROM stg_producto p LEFT JOIN stg_categoria_producto c ON c.id_categoria = p.id_categoria
WHERE c.id_categoria IS NULL
UNION ALL
SELECT 'Clientes con representante inexistente', COUNT(*)
FROM stg_cliente c LEFT JOIN stg_empleado e ON e.id_empleado = c.id_empleado_rep_ventas
WHERE c.id_empleado_rep_ventas IS NOT NULL AND e.id_empleado IS NULL
UNION ALL
SELECT 'Pedidos con cliente inexistente', COUNT(*)
FROM stg_pedido p LEFT JOIN stg_cliente c ON c.id_cliente = p.id_cliente
WHERE c.id_cliente IS NULL
UNION ALL
SELECT 'Líneas con pedido inexistente', COUNT(*)
FROM stg_detalle_pedido d LEFT JOIN stg_pedido p ON p.id_pedido = d.id_pedido
WHERE p.id_pedido IS NULL
UNION ALL
SELECT 'Líneas con producto inexistente', COUNT(*)
FROM stg_detalle_pedido d LEFT JOIN stg_producto p ON p.id_producto = d.id_producto
WHERE p.id_producto IS NULL
UNION ALL
SELECT 'Pagos con cliente inexistente', COUNT(*)
FROM stg_pago g LEFT JOIN stg_cliente c ON c.id_cliente = g.id_cliente
WHERE c.id_cliente IS NULL;


-- V5. Transformaciones aplicadas (esperado: 0 en cada columna)

SELECT
  (SELECT COUNT(*) FROM stg_producto WHERE CHAR_LENGTH(nombre_producto) <> CHAR_LENGTH(TRIM(nombre_producto))) AS nombres_con_espacios,
  (SELECT COUNT(*) FROM stg_producto WHERE dimensiones = '') AS dimensiones_vacias,
  (SELECT COUNT(*) FROM stg_empleado WHERE apellido2 = '')   AS apellido2_vacios,
  (SELECT COUNT(*) FROM stg_detalle_pedido WHERE importe <> cantidad * precio_unidad) AS importes_errados,
  (SELECT COUNT(*) FROM (SELECT pais FROM stg_oficina UNION SELECT pais FROM stg_cliente) p
    WHERE pais NOT IN ('España','Estados Unidos','Reino Unido','Francia','Australia','Japón')) AS paises_no_estandar;

-- Catálogo de países después de la estandarización
SELECT 'oficina' AS tabla, pais_origen, pais, COUNT(*) AS registros FROM stg_oficina GROUP BY pais_origen, pais
UNION ALL
SELECT 'cliente', pais_origen, pais, COUNT(*) FROM stg_cliente GROUP BY pais_origen, pais
ORDER BY tabla, pais;


-- V6. Resumen de hallazgos de calidad registrados en la carga

SELECT tabla, regla, COUNT(*) AS registros
FROM stg_hallazgo_calidad
GROUP BY tabla, regla
ORDER BY tabla, regla;

-- Detalle de los duplicados y de las inconsistencias de fechas
SELECT tabla, id_registro, regla, descripcion
FROM stg_hallazgo_calidad
WHERE regla IN ('Duplicado', 'Posible duplicado', 'Consistencia de fechas')
ORDER BY tabla, CAST(id_registro AS UNSIGNED);


-- V7. Bitácora de cargas (esperado: todas las tablas en estado OK)

SELECT tabla_destino, registros_origen, registros_destino, estado, fecha_carga, usuario
FROM stg_control_carga
ORDER BY id_control DESC
LIMIT 8;


-- V8. Muestra de datos cargados

SELECT * FROM stg_producto ORDER BY id_producto LIMIT 5;
SELECT * FROM stg_pedido WHERE inconsistencia_fechas;
