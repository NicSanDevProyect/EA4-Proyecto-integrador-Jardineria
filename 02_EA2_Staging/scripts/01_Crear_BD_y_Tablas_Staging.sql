
-- EA2 - Creación de una base de datos Staging para Jardinería
-- Script 01: Creación de la base de datos staging y de sus tablas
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
