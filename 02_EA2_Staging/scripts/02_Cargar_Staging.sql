-- EA2 - Creación de una base de datos Staging para Jardinería
-- Script 02: Carga de los registros de jardineria en staging
-- Tipo de carga: completa (TRUNCATE + INSERT ... SELECT). Es repetible:
-- se puede ejecutar varias veces y siempre deja staging igual al origen.

USE staging;


-- 1. Limpieza de las tablas de datos (la bitácora se conserva)


TRUNCATE TABLE stg_detalle_pedido;
TRUNCATE TABLE stg_pedido;
TRUNCATE TABLE stg_pago;
TRUNCATE TABLE stg_cliente;
TRUNCATE TABLE stg_producto;
TRUNCATE TABLE stg_categoria_producto;
TRUNCATE TABLE stg_empleado;
TRUNCATE TABLE stg_oficina;
TRUNCATE TABLE stg_hallazgo_calidad;

START TRANSACTION;


-- 2. stg_oficina: país estandarizado a un único idioma (español)

INSERT INTO stg_oficina (id_oficina, codigo_oficina, ciudad, pais, pais_origen,
                         region, codigo_postal, telefono)
SELECT ID_oficina,
       TRIM(Descripcion),
       TRIM(ciudad),
       CASE TRIM(pais)
         WHEN 'EEUU'       THEN 'Estados Unidos'
         WHEN 'Inglaterra' THEN 'Reino Unido'
         ELSE TRIM(pais)
       END,
       pais,
       NULLIF(TRIM(region), ''),
       TRIM(codigo_postal),
       TRIM(telefono)
FROM jardineria.oficina;


-- 3. stg_empleado: apellido2 vacío -> NULL, nombre completo, email en minúscula

INSERT INTO stg_empleado (id_empleado, nombre, apellido1, apellido2, nombre_completo,
                          email, puesto, id_oficina, id_jefe)
SELECT ID_empleado,
       TRIM(nombre),
       TRIM(apellido1),
       NULLIF(TRIM(apellido2), ''),
       CONCAT_WS(' ', TRIM(nombre), TRIM(apellido1), NULLIF(TRIM(apellido2), '')),
       LOWER(TRIM(email)),
       TRIM(puesto),
       ID_oficina,
       ID_jefe
FROM jardineria.empleado;


-- 4. stg_categoria_producto: se omiten descripcion_html e imagen (100 % nulas)

INSERT INTO stg_categoria_producto (id_categoria, nombre_categoria, descripcion_categoria)
SELECT Id_Categoria,
       TRIM(Desc_Categoria),
       LEFT(NULLIF(TRIM(descripcion_texto), ''), 255)
FROM jardineria.Categoria_producto;


-- 5. stg_producto: TRIM al nombre, dimensiones vacías -> NULL

INSERT INTO stg_producto (id_producto, codigo_producto, nombre_producto, id_categoria,
                          proveedor, dimensiones, cantidad_en_stock, precio_venta,
                          precio_proveedor)
SELECT ID_producto,
       TRIM(CodigoProducto),
       TRIM(nombre),
       Categoria,
       NULLIF(TRIM(proveedor), ''),
       NULLIF(TRIM(dimensiones), ''),
       cantidad_en_stock,
       precio_venta,
       precio_proveedor
FROM jardineria.producto;


-- 6. stg_cliente: país estandarizado, contacto unificado y marca de duplicado
--    (mismo nombre, teléfono y ciudad que otro cliente con ID menor)

INSERT INTO stg_cliente (id_cliente, nombre_cliente, nombre_contacto, telefono, ciudad,
                         region, pais, pais_origen, codigo_postal,
                         id_empleado_rep_ventas, limite_credito, posible_duplicado)
SELECT c.ID_cliente,
       TRIM(c.nombre_cliente),
       NULLIF(TRIM(CONCAT_WS(' ', TRIM(c.nombre_contacto), TRIM(c.apellido_contacto))), ''),
       TRIM(c.telefono),
       TRIM(c.ciudad),
       NULLIF(TRIM(c.region), ''),
       CASE TRIM(c.pais)
         WHEN 'Spain'          THEN 'España'
         WHEN 'USA'            THEN 'Estados Unidos'
         WHEN 'United Kingdom' THEN 'Reino Unido'
         WHEN 'France'         THEN 'Francia'
         ELSE TRIM(c.pais)
       END,
       c.pais,
       TRIM(c.codigo_postal),
       c.ID_empleado_rep_ventas,
       c.limite_credito,
       EXISTS (SELECT 1
               FROM jardineria.cliente o
               WHERE o.nombre_cliente = c.nombre_cliente
                 AND o.telefono       = c.telefono
                 AND o.ciudad         = c.ciudad
                 AND o.ID_cliente     < c.ID_cliente)
FROM jardineria.cliente c;


-- 7. stg_pedido: marca de inconsistencias de fechas y estado

INSERT INTO stg_pedido (id_pedido, fecha_pedido, fecha_esperada, fecha_entrega, estado,
                        id_cliente, inconsistencia_fechas, observacion_calidad)
SELECT ID_pedido,
       fecha_pedido,
       fecha_esperada,
       fecha_entrega,
       TRIM(estado),
       ID_cliente,
       (fecha_esperada < fecha_pedido
        OR COALESCE(fecha_entrega < fecha_pedido, FALSE)
        OR (estado = 'Entregado' AND fecha_entrega IS NULL)),
       CASE
         WHEN fecha_esperada < fecha_pedido THEN 'Fecha esperada anterior a la fecha del pedido'
         WHEN fecha_entrega  < fecha_pedido THEN 'Fecha de entrega anterior a la fecha del pedido'
         WHEN estado = 'Entregado' AND fecha_entrega IS NULL THEN 'Pedido entregado sin fecha de entrega'
       END
FROM jardineria.pedido;


-- 8. stg_detalle_pedido: importe calculado y marca de línea duplicada
--    (se conserva la primera aparición y se marcan las repeticiones)

INSERT INTO stg_detalle_pedido (id_detalle_pedido, id_pedido, id_producto, numero_linea,
                                cantidad, precio_unidad, importe, es_duplicado)
SELECT ID_detalle_pedido,
       ID_pedido,
       ID_producto,
       numero_linea,
       cantidad,
       precio_unidad,
       cantidad * precio_unidad,
       ROW_NUMBER() OVER (PARTITION BY ID_pedido, ID_producto, cantidad, precio_unidad, numero_linea
                          ORDER BY ID_detalle_pedido) > 1
FROM jardineria.detalle_pedido;


-- 9. stg_pago

INSERT INTO stg_pago (id_pago, id_cliente, forma_pago, id_transaccion, fecha_pago, total)
SELECT ID_pago,
       ID_cliente,
       TRIM(forma_pago),
       TRIM(id_transaccion),
       fecha_pago,
       total
FROM jardineria.pago;


-- 10. Registro de hallazgos de calidad


INSERT INTO stg_hallazgo_calidad (tabla, id_registro, regla, descripcion)
SELECT 'stg_detalle_pedido', id_detalle_pedido, 'Duplicado',
       CONCAT('Línea repetida del pedido ', id_pedido, ', producto ', id_producto)
FROM stg_detalle_pedido WHERE es_duplicado
UNION ALL
SELECT 'stg_cliente', id_cliente, 'Posible duplicado',
       CONCAT('Mismo nombre, teléfono y ciudad que otro cliente: ', nombre_cliente)
FROM stg_cliente WHERE posible_duplicado
UNION ALL
SELECT 'stg_pedido', id_pedido, 'Consistencia de fechas', observacion_calidad
FROM stg_pedido WHERE inconsistencia_fechas
UNION ALL
SELECT 'stg_producto', p.id_producto, 'Espacios sobrantes',
       CONCAT('Nombre de producto corregido con TRIM: ', p.nombre_producto)
FROM stg_producto p
JOIN jardineria.producto o ON o.ID_producto = p.id_producto
WHERE CHAR_LENGTH(o.nombre) <> CHAR_LENGTH(p.nombre_producto)
UNION ALL
SELECT 'stg_oficina', id_oficina, 'Estandarización de país',
       CONCAT(pais_origen, ' -> ', pais)
FROM stg_oficina WHERE pais <> pais_origen
UNION ALL
SELECT 'stg_cliente', id_cliente, 'Estandarización de país',
       CONCAT(pais_origen, ' -> ', pais)
FROM stg_cliente WHERE pais <> pais_origen;


-- 11. Bitácora de la carga: registros de origen vs. destino

INSERT INTO stg_control_carga (tabla_origen, tabla_destino, registros_origen,
                               registros_destino, estado, usuario)
SELECT t.origen, t.destino, t.n_origen, t.n_destino,
       IF(t.n_origen = t.n_destino, 'OK', 'ERROR'), CURRENT_USER()
FROM (
  SELECT 'oficina' AS origen, 'stg_oficina' AS destino,
         (SELECT COUNT(*) FROM jardineria.oficina) AS n_origen,
         (SELECT COUNT(*) FROM stg_oficina) AS n_destino
  UNION ALL SELECT 'empleado', 'stg_empleado',
         (SELECT COUNT(*) FROM jardineria.empleado), (SELECT COUNT(*) FROM stg_empleado)
  UNION ALL SELECT 'Categoria_producto', 'stg_categoria_producto',
         (SELECT COUNT(*) FROM jardineria.Categoria_producto), (SELECT COUNT(*) FROM stg_categoria_producto)
  UNION ALL SELECT 'producto', 'stg_producto',
         (SELECT COUNT(*) FROM jardineria.producto), (SELECT COUNT(*) FROM stg_producto)
  UNION ALL SELECT 'cliente', 'stg_cliente',
         (SELECT COUNT(*) FROM jardineria.cliente), (SELECT COUNT(*) FROM stg_cliente)
  UNION ALL SELECT 'pedido', 'stg_pedido',
         (SELECT COUNT(*) FROM jardineria.pedido), (SELECT COUNT(*) FROM stg_pedido)
  UNION ALL SELECT 'detalle_pedido', 'stg_detalle_pedido',
         (SELECT COUNT(*) FROM jardineria.detalle_pedido), (SELECT COUNT(*) FROM stg_detalle_pedido)
  UNION ALL SELECT 'pago', 'stg_pago',
         (SELECT COUNT(*) FROM jardineria.pago), (SELECT COUNT(*) FROM stg_pago)
) AS t;

COMMIT;

-- Resultado de la última carga
SELECT tabla_origen, tabla_destino, registros_origen, registros_destino, estado, fecha_carga
FROM stg_control_carga
WHERE fecha_carga = (SELECT MAX(fecha_carga) FROM stg_control_carga)
ORDER BY id_control;
