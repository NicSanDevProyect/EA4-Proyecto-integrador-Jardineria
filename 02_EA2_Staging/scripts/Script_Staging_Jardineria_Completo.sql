-- EA2 - Script consolidado: Staging de Jardinería (scripts 01, 02 y 03)
-- Ejecutar completo en MySQL Workbench (Query > Execute All).

-- EA2 - Creación de una base de datos Staging para Jardinería
-- Script 01: Creación de la base de datos staging y de sus tablas
-- Motor: MySQL 8.4 (ejecutar en MySQL Workbench)
-- Origen: jardineria  ->  Destino: staging
-- Criterios de diseño:
--  * Una tabla stg_ por cada tabla de origen, con el mismo grano y la
--    misma clave primaria natural, para conservar la trazabilidad.
--  * Solo se trasladan las columnas relevantes para el análisis de
--    ventas y pagos (ver documento, Tabla 3). Se excluyen columnas
--    100 % nulas, texto libre y datos operativos (fax, direcciones,
--    extensiones telefónicas, HTML, imágenes).
--  * Sin claves foráneas: staging debe recibir los datos tal como
--    llegan y la integridad se comprueba con el script 03.
--  * Columnas de calidad (es_duplicado, inconsistencia_fechas, etc.)
--    que marcan los problemas detectados en el perfilamiento sin
--    eliminar registros.
--  * Columnas de auditoría: fecha_carga y fuente.
--  * Tablas de control: stg_control_carga y stg_hallazgo_calidad.

DROP DATABASE IF EXISTS staging;
CREATE DATABASE staging CHARACTER SET utf8mb4 COLLATE utf8mb4_spanish_ci;
USE staging;

-- 1. Tablas de datos

CREATE TABLE stg_oficina (
  id_oficina      INT          NOT NULL,              -- oficina.ID_oficina
  codigo_oficina  VARCHAR(10)  NOT NULL,              -- oficina.Descripcion
  ciudad          VARCHAR(30)  NOT NULL,
  pais            VARCHAR(50)  NOT NULL,              -- país estandarizado
  pais_origen     VARCHAR(50)  NOT NULL,              -- valor original
  region          VARCHAR(50)  NULL,
  codigo_postal   VARCHAR(10)  NOT NULL,
  telefono        VARCHAR(20)  NOT NULL,
  fecha_carga     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  fuente          VARCHAR(30)  NOT NULL DEFAULT 'jardineria.oficina',
  PRIMARY KEY (id_oficina)
) COMMENT = 'Staging de oficinas (sedes)';

CREATE TABLE stg_empleado (
  id_empleado      INT           NOT NULL,            -- empleado.ID_empleado
  nombre           VARCHAR(50)   NOT NULL,
  apellido1        VARCHAR(50)   NOT NULL,
  apellido2        VARCHAR(50)   NULL,                -- '' -> NULL
  nombre_completo  VARCHAR(152)  NOT NULL,
  email            VARCHAR(100)  NOT NULL,
  puesto           VARCHAR(50)   NULL,
  id_oficina       INT           NOT NULL,
  id_jefe          INT           NULL,
  fecha_carga      DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  fuente           VARCHAR(30)   NOT NULL DEFAULT 'jardineria.empleado',
  PRIMARY KEY (id_empleado),
  KEY ix_stg_empleado_oficina (id_oficina),
  KEY ix_stg_empleado_jefe (id_jefe)
) COMMENT = 'Staging de empleados';

CREATE TABLE stg_categoria_producto (
  id_categoria           INT           NOT NULL,      -- Categoria_producto.Id_Categoria
  nombre_categoria       VARCHAR(50)   NOT NULL,
  descripcion_categoria  VARCHAR(255)  NULL,
  fecha_carga            DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  fuente                 VARCHAR(30)   NOT NULL DEFAULT 'jardineria.Categoria_producto',
  PRIMARY KEY (id_categoria)
) COMMENT = 'Staging de categorías (gamas) de producto';

CREATE TABLE stg_producto (
  id_producto        INT            NOT NULL,         -- producto.ID_producto
  codigo_producto    VARCHAR(15)    NOT NULL,
  nombre_producto    VARCHAR(70)    NOT NULL,         -- sin espacios sobrantes
  id_categoria       INT            NOT NULL,
  proveedor          VARCHAR(50)    NULL,
  dimensiones        VARCHAR(25)    NULL,             -- '' -> NULL
  cantidad_en_stock  SMALLINT       NOT NULL,
  precio_venta       DECIMAL(15,2)  NOT NULL,
  precio_proveedor   DECIMAL(15,2)  NULL,
  fecha_carga        DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
  fuente             VARCHAR(30)    NOT NULL DEFAULT 'jardineria.producto',
  PRIMARY KEY (id_producto),
  UNIQUE KEY uq_stg_producto_codigo (codigo_producto),
  KEY ix_stg_producto_categoria (id_categoria)
) COMMENT = 'Staging de productos';

CREATE TABLE stg_cliente (
  id_cliente              INT            NOT NULL,    -- cliente.ID_cliente
  nombre_cliente          VARCHAR(50)    NOT NULL,
  nombre_contacto         VARCHAR(61)    NULL,        -- nombre + apellido del contacto
  telefono                VARCHAR(15)    NOT NULL,
  ciudad                  VARCHAR(50)    NOT NULL,
  region                  VARCHAR(50)    NULL,
  pais                    VARCHAR(50)    NULL,        -- país estandarizado
  pais_origen             VARCHAR(50)    NULL,        -- valor original
  codigo_postal           VARCHAR(10)    NULL,
  id_empleado_rep_ventas  INT            NULL,
  limite_credito          DECIMAL(15,2)  NULL,
  posible_duplicado       BOOLEAN        NOT NULL DEFAULT FALSE,
  fecha_carga             DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
  fuente                  VARCHAR(30)    NOT NULL DEFAULT 'jardineria.cliente',
  PRIMARY KEY (id_cliente),
  KEY ix_stg_cliente_empleado (id_empleado_rep_ventas)
) COMMENT = 'Staging de clientes';

CREATE TABLE stg_pedido (
  id_pedido              INT          NOT NULL,       -- pedido.ID_pedido
  fecha_pedido           DATE         NOT NULL,
  fecha_esperada         DATE         NOT NULL,
  fecha_entrega          DATE         NULL,
  estado                 VARCHAR(15)  NOT NULL,
  id_cliente             INT          NOT NULL,
  inconsistencia_fechas  BOOLEAN      NOT NULL DEFAULT FALSE,
  observacion_calidad    VARCHAR(100) NULL,
  fecha_carga            DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  fuente                 VARCHAR(30)  NOT NULL DEFAULT 'jardineria.pedido',
  PRIMARY KEY (id_pedido),
  KEY ix_stg_pedido_cliente (id_cliente),
  KEY ix_stg_pedido_fecha (fecha_pedido)
) COMMENT = 'Staging de encabezados de pedido';

CREATE TABLE stg_detalle_pedido (
  id_detalle_pedido  INT            NOT NULL,         -- detalle_pedido.ID_detalle_pedido
  id_pedido          INT            NOT NULL,
  id_producto        INT            NOT NULL,
  numero_linea       SMALLINT       NOT NULL,
  cantidad           INT            NOT NULL,
  precio_unidad      DECIMAL(15,2)  NOT NULL,
  importe            DECIMAL(15,2)  NOT NULL,         -- cantidad * precio_unidad
  es_duplicado       BOOLEAN        NOT NULL DEFAULT FALSE,
  fecha_carga        DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
  fuente             VARCHAR(30)    NOT NULL DEFAULT 'jardineria.detalle_pedido',
  PRIMARY KEY (id_detalle_pedido),
  KEY ix_stg_detalle_pedido (id_pedido),
  KEY ix_stg_detalle_producto (id_producto)
) COMMENT = 'Staging de líneas de pedido';

CREATE TABLE stg_pago (
  id_pago         INT            NOT NULL,            -- pago.ID_pago
  id_cliente      INT            NOT NULL,
  forma_pago      VARCHAR(40)    NOT NULL,
  id_transaccion  VARCHAR(50)    NOT NULL,
  fecha_pago      DATE           NOT NULL,
  total           DECIMAL(15,2)  NOT NULL,
  fecha_carga     DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
  fuente          VARCHAR(30)    NOT NULL DEFAULT 'jardineria.pago',
  PRIMARY KEY (id_pago),
  UNIQUE KEY uq_stg_pago_transaccion (id_transaccion),
  KEY ix_stg_pago_cliente (id_cliente)
) COMMENT = 'Staging de pagos de clientes';

-- 2. Tablas de control del proceso de carga

CREATE TABLE stg_control_carga (
  id_control         INT           NOT NULL AUTO_INCREMENT,
  tabla_origen       VARCHAR(50)   NOT NULL,
  tabla_destino      VARCHAR(50)   NOT NULL,
  registros_origen   INT           NOT NULL,
  registros_destino  INT           NOT NULL,
  estado             VARCHAR(10)   NOT NULL,          -- OK / ERROR
  fecha_carga        DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  usuario            VARCHAR(100)  NOT NULL,
  PRIMARY KEY (id_control)
) COMMENT = 'Bitácora de cada ejecución de la carga';

CREATE TABLE stg_hallazgo_calidad (
  id_hallazgo      INT           NOT NULL AUTO_INCREMENT,
  tabla            VARCHAR(50)   NOT NULL,
  id_registro      VARCHAR(30)   NOT NULL,
  regla            VARCHAR(60)   NOT NULL,
  descripcion      VARCHAR(255)  NOT NULL,
  fecha_deteccion  DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id_hallazgo),
  KEY ix_stg_hallazgo_tabla (tabla)
) COMMENT = 'Registros con problemas de calidad detectados en la carga';

-- Verificación de la estructura creada
SELECT table_name AS tabla, table_comment AS descripcion
FROM information_schema.tables
WHERE table_schema = 'staging'
ORDER BY table_name;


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


