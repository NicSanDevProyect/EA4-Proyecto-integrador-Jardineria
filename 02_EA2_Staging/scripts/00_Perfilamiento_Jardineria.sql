
-- EA2 - Creación de una base de datos Staging para Jardinería
-- Script 00: Perfilamiento (data profiling) de la base de datos origen
-- Motor: MySQL 8.4 (ejecutar en MySQL Workbench)
-- Origen: jardineria  (solo lectura: este script no modifica datos)

-- Objetivo: conocer volumen, estructura, completitud, unicidad,
-- validez, consistencia e integridad de los datos antes de decidir
-- qué se traslada a la base de datos staging.


USE jardineria;


-- 1. Volumen: número de registros por tabla

SELECT 'oficina'            AS tabla, COUNT(*) AS registros FROM oficina
UNION ALL SELECT 'empleado',           COUNT(*) FROM empleado
UNION ALL SELECT 'Categoria_producto', COUNT(*) FROM Categoria_producto
UNION ALL SELECT 'producto',           COUNT(*) FROM producto
UNION ALL SELECT 'cliente',            COUNT(*) FROM cliente
UNION ALL SELECT 'pedido',             COUNT(*) FROM pedido
UNION ALL SELECT 'detalle_pedido',     COUNT(*) FROM detalle_pedido
UNION ALL SELECT 'pago',               COUNT(*) FROM pago;


-- 2. Estructura: columnas, tipos, nulabilidad y claves

SELECT table_name, column_name, column_type, is_nullable, column_key
FROM information_schema.columns
WHERE table_schema = 'jardineria'
ORDER BY table_name, ordinal_position;

-- Claves foráneas declaradas
SELECT table_name, column_name, referenced_table_name, referenced_column_name
FROM information_schema.key_column_usage
WHERE table_schema = 'jardineria' AND referenced_table_name IS NOT NULL
ORDER BY table_name;


-- 3. Completitud: valores nulos o vacíos por columna opcional

SELECT 'Categoria_producto' AS tabla, 'descripcion_html' AS columna,
       SUM(descripcion_html IS NULL OR descripcion_html = '') AS nulos_o_vacios, COUNT(*) AS total
FROM Categoria_producto
UNION ALL SELECT 'Categoria_producto', 'imagen',
       SUM(imagen IS NULL OR imagen = ''), COUNT(*) FROM Categoria_producto
UNION ALL SELECT 'producto', 'descripcion',
       SUM(descripcion IS NULL OR descripcion = ''), COUNT(*) FROM producto
UNION ALL SELECT 'producto', 'dimensiones',
       SUM(dimensiones IS NULL OR dimensiones = ''), COUNT(*) FROM producto
UNION ALL SELECT 'empleado', 'apellido2',
       SUM(apellido2 IS NULL OR apellido2 = ''), COUNT(*) FROM empleado
UNION ALL SELECT 'cliente', 'region',
       SUM(region IS NULL OR region = ''), COUNT(*) FROM cliente
UNION ALL SELECT 'cliente', 'linea_direccion2',
       SUM(linea_direccion2 IS NULL OR linea_direccion2 = ''), COUNT(*) FROM cliente
UNION ALL SELECT 'pedido', 'fecha_entrega',
       SUM(fecha_entrega IS NULL), COUNT(*) FROM pedido
UNION ALL SELECT 'pedido', 'comentarios',
       SUM(comentarios IS NULL OR comentarios = ''), COUNT(*) FROM pedido;


-- 4. Unicidad: duplicados

-- 4.1 Líneas de detalle repetidas (mismo pedido, producto, cantidad, precio y línea)
SELECT ID_pedido, ID_producto, cantidad, precio_unidad, numero_linea,
       COUNT(*) AS repeticiones, GROUP_CONCAT(ID_detalle_pedido) AS ids_detalle
FROM detalle_pedido
GROUP BY ID_pedido, ID_producto, cantidad, precio_unidad, numero_linea
HAVING COUNT(*) > 1;

-- 4.2 Clientes con el mismo nombre, teléfono y ciudad (posible duplicado)
SELECT nombre_cliente, telefono, ciudad,
       COUNT(*) AS repeticiones, GROUP_CONCAT(ID_cliente) AS ids_cliente
FROM cliente
GROUP BY nombre_cliente, telefono, ciudad
HAVING COUNT(*) > 1;

-- 4.3 Unicidad de códigos de negocio
SELECT COUNT(*) AS productos, COUNT(DISTINCT CodigoProducto) AS codigos_distintos FROM producto;
SELECT COUNT(*) AS pagos, COUNT(DISTINCT id_transaccion) AS transacciones_distintas FROM pago;
SELECT COUNT(*) AS empleados, COUNT(DISTINCT email) AS emails_distintos FROM empleado;


-- 5. Validez y estandarización: dominios de valores

SELECT estado, COUNT(*) AS pedidos FROM pedido GROUP BY estado;
SELECT forma_pago, COUNT(*) AS pagos FROM pago GROUP BY forma_pago;
SELECT puesto, COUNT(*) AS empleados FROM empleado GROUP BY puesto;

-- 5.1 País escrito de forma distinta en oficina (español) y cliente (inglés)
SELECT 'oficina' AS tabla, pais, COUNT(*) AS registros FROM oficina GROUP BY pais
UNION ALL
SELECT 'cliente', pais, COUNT(*) FROM cliente GROUP BY pais
ORDER BY tabla, pais;

-- 5.2 Nombres de producto con espacios sobrantes
SELECT COUNT(*) AS productos_con_espacios
FROM producto
WHERE nombre <> TRIM(nombre) OR CHAR_LENGTH(nombre) <> CHAR_LENGTH(TRIM(nombre));

-- 5.3 Rangos de valores numéricos
SELECT MIN(precio_venta), MAX(precio_venta), MIN(precio_proveedor), MAX(precio_proveedor),
       MIN(cantidad_en_stock), MAX(cantidad_en_stock),
       SUM(precio_proveedor > precio_venta) AS costo_mayor_que_venta
FROM producto;
SELECT MIN(cantidad), MAX(cantidad), MIN(precio_unidad), MAX(precio_unidad) FROM detalle_pedido;
SELECT MIN(total), MAX(total), SUM(total) FROM pago;
SELECT MIN(limite_credito), MAX(limite_credito) FROM cliente;

-- 5.4 Precio cobrado distinto del precio de catálogo
SELECT COUNT(*) AS lineas_precio_distinto
FROM detalle_pedido d
JOIN producto p ON p.ID_producto = d.ID_producto
WHERE d.precio_unidad <> p.precio_venta;


-- 6. Consistencia: reglas de negocio sobre fechas y estados

SELECT MIN(fecha_pedido) AS primer_pedido, MAX(fecha_pedido) AS ultimo_pedido FROM pedido;
SELECT MIN(fecha_pago)   AS primer_pago,   MAX(fecha_pago)   AS ultimo_pago   FROM pago;

SELECT ID_pedido, fecha_pedido, fecha_esperada, fecha_entrega, estado,
       CASE
         WHEN fecha_esperada < fecha_pedido THEN 'Fecha esperada anterior al pedido'
         WHEN fecha_entrega  < fecha_pedido THEN 'Fecha de entrega anterior al pedido'
         WHEN estado = 'Entregado' AND fecha_entrega IS NULL THEN 'Entregado sin fecha de entrega'
       END AS inconsistencia
FROM pedido
WHERE fecha_esperada < fecha_pedido
   OR fecha_entrega  < fecha_pedido
   OR (estado = 'Entregado' AND fecha_entrega IS NULL);

SELECT estado,
       SUM(fecha_entrega IS NOT NULL) AS con_fecha_entrega,
       SUM(fecha_entrega > fecha_esperada) AS entregados_tarde
FROM pedido GROUP BY estado;


-- 7. Integridad y cobertura entre tablas

SELECT 'Pedidos sin detalle' AS verificacion, COUNT(*) AS casos
FROM pedido p WHERE NOT EXISTS (SELECT 1 FROM detalle_pedido d WHERE d.ID_pedido = p.ID_pedido)
UNION ALL
SELECT 'Clientes sin pedidos', COUNT(*)
FROM cliente c WHERE NOT EXISTS (SELECT 1 FROM pedido p WHERE p.ID_cliente = c.ID_cliente)
UNION ALL
SELECT 'Productos nunca vendidos', COUNT(*)
FROM producto p WHERE NOT EXISTS (SELECT 1 FROM detalle_pedido d WHERE d.ID_producto = p.ID_producto)
UNION ALL
SELECT 'Categorías sin productos', COUNT(*)
FROM Categoria_producto c WHERE NOT EXISTS (SELECT 1 FROM producto p WHERE p.Categoria = c.Id_Categoria)
UNION ALL
SELECT 'Clientes con pedidos y sin pagos', COUNT(*)
FROM cliente c
WHERE EXISTS (SELECT 1 FROM pedido p WHERE p.ID_cliente = c.ID_cliente)
  AND NOT EXISTS (SELECT 1 FROM pago g WHERE g.ID_cliente = c.ID_cliente)
UNION ALL
SELECT 'Empleados sin clientes asignados', COUNT(*)
FROM empleado e WHERE NOT EXISTS (SELECT 1 FROM cliente c WHERE c.ID_empleado_rep_ventas = e.ID_empleado);
