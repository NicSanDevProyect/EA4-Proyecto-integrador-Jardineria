-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Script 04: Creación del data mart final dm_jardineria (modelo estrella)
-- Base de datos: dm_jardineria
-- Estructura: la definida en la EA1 (6 dimensiones + hechos_ventas con
-- grano = una línea de pedido), más:
--  * los atributos y medidas de enriquecimiento de la transformación;
--  * columnas de auditoría (fecha_carga, id_ejecucion) para saber qué
--    ejecución del ETL cargó cada fila;
--  * vistas analíticas para el consumo de los usuarios de negocio.
-- Este script solo crea la estructura; la carga la hace el script 05.
-- =====================================================================

DROP DATABASE IF EXISTS dm_jardineria;
CREATE DATABASE dm_jardineria CHARACTER SET utf8mb4 COLLATE utf8mb4_spanish_ci;
USE dm_jardineria;

-- ---------------------------------------------------------------------
-- 1. Dimensiones
-- ---------------------------------------------------------------------
CREATE TABLE dim_tiempo (
  id_tiempo         INT          NOT NULL,                    -- clave inteligente AAAAMMDD
  fecha             DATE         NOT NULL,
  anio              SMALLINT     NOT NULL,
  semestre          TINYINT      NOT NULL,
  trimestre         TINYINT      NOT NULL,
  nombre_trimestre  CHAR(7)      NOT NULL,                    -- enriquecido
  mes               TINYINT      NOT NULL,
  nombre_mes        VARCHAR(15)  NOT NULL,
  anio_mes          CHAR(7)      NOT NULL,                    -- enriquecido
  dia               TINYINT      NOT NULL,
  dia_semana        TINYINT      NOT NULL,                    -- 1 = lunes ... 7 = domingo
  nombre_dia        VARCHAR(15)  NOT NULL,
  es_fin_semana     BOOLEAN      NOT NULL,
  PRIMARY KEY (id_tiempo),
  UNIQUE KEY uq_dim_tiempo_fecha (fecha)
) COMMENT = 'Dimensión calendario';

CREATE TABLE dim_producto (
  id_producto            INT            NOT NULL AUTO_INCREMENT,  -- clave subrogada
  id_producto_origen     INT            NOT NULL,                 -- clave de negocio
  codigo_producto        VARCHAR(15)    NOT NULL,
  nombre_producto        VARCHAR(70)    NOT NULL,
  id_categoria_origen    INT            NOT NULL,
  nombre_categoria       VARCHAR(50)    NOT NULL,
  descripcion_categoria  VARCHAR(255)   NULL,
  proveedor              VARCHAR(50)    NOT NULL,
  dimensiones            VARCHAR(25)    NOT NULL,
  precio_venta_lista     DECIMAL(15,2)  NOT NULL,
  precio_proveedor       DECIMAL(15,2)  NOT NULL,
  margen_unitario        DECIMAL(15,2)  NOT NULL,                 -- enriquecido
  margen_porcentaje      DECIMAL(5,2)   NOT NULL,                 -- enriquecido
  rango_precio           VARCHAR(10)    NOT NULL,                 -- enriquecido
  fecha_carga            DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
  id_ejecucion           INT            NOT NULL,
  PRIMARY KEY (id_producto),
  UNIQUE KEY uq_dim_producto_origen (id_producto_origen),
  KEY ix_dim_producto_categoria (nombre_categoria)
) COMMENT = 'Dimensión producto';

CREATE TABLE dim_cliente (
  id_cliente                     INT            NOT NULL AUTO_INCREMENT,
  id_cliente_origen              INT            NOT NULL,
  nombre_cliente                 VARCHAR(50)    NOT NULL,
  nombre_contacto                VARCHAR(61)    NOT NULL,
  telefono                       VARCHAR(20)    NOT NULL,
  telefono_valido                BOOLEAN        NOT NULL,         -- enriquecido
  ciudad                         VARCHAR(50)    NOT NULL,
  region                         VARCHAR(50)    NOT NULL,
  pais                           VARCHAR(50)    NOT NULL,
  codigo_iso_pais                CHAR(2)        NOT NULL,         -- enriquecido
  zona_comercial                 VARCHAR(10)    NOT NULL,         -- enriquecido
  mercado                        VARCHAR(15)    NOT NULL,         -- enriquecido
  codigo_postal                  VARCHAR(10)    NOT NULL,
  limite_credito                 DECIMAL(15,2)  NOT NULL,
  segmento_credito               VARCHAR(10)    NOT NULL,         -- enriquecido
  posible_duplicado              BOOLEAN        NOT NULL,
  id_cliente_consolidado_origen  INT            NOT NULL,         -- enriquecido
  fecha_carga                    DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
  id_ejecucion                   INT            NOT NULL,
  PRIMARY KEY (id_cliente),
  UNIQUE KEY uq_dim_cliente_origen (id_cliente_origen),
  KEY ix_dim_cliente_pais (pais)
) COMMENT = 'Dimensión cliente';

CREATE TABLE dim_empleado (
  id_empleado              INT           NOT NULL AUTO_INCREMENT,
  id_empleado_origen       INT           NOT NULL,
  nombre_completo          VARCHAR(152)  NOT NULL,
  puesto                   VARCHAR(50)   NOT NULL,
  email                    VARCHAR(100)  NOT NULL,
  nombre_jefe              VARCHAR(152)  NOT NULL,
  codigo_oficina           VARCHAR(10)   NOT NULL,                -- enriquecido
  nivel_jerarquico         TINYINT       NOT NULL,                -- enriquecido
  es_representante_ventas  BOOLEAN       NOT NULL,                -- enriquecido
  fecha_carga              DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  id_ejecucion             INT           NOT NULL,
  PRIMARY KEY (id_empleado),
  UNIQUE KEY uq_dim_empleado_origen (id_empleado_origen)
) COMMENT = 'Dimensión empleado (representante de ventas)';

CREATE TABLE dim_oficina (
  id_oficina          INT          NOT NULL AUTO_INCREMENT,
  id_oficina_origen   INT          NOT NULL,
  codigo_oficina      VARCHAR(10)  NOT NULL,
  ciudad              VARCHAR(30)  NOT NULL,
  pais                VARCHAR(50)  NOT NULL,
  region              VARCHAR(50)  NOT NULL,
  zona_comercial      VARCHAR(10)  NOT NULL,                      -- enriquecido
  codigo_postal       VARCHAR(10)  NOT NULL,
  telefono            VARCHAR(20)  NOT NULL,
  fecha_carga         DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  id_ejecucion        INT          NOT NULL,
  PRIMARY KEY (id_oficina),
  UNIQUE KEY uq_dim_oficina_origen (id_oficina_origen)
) COMMENT = 'Dimensión oficina';

CREATE TABLE dim_estado_pedido (
  id_estado          TINYINT       NOT NULL AUTO_INCREMENT,
  estado             VARCHAR(15)   NOT NULL,
  es_venta_efectiva  BOOLEAN       NOT NULL,
  descripcion        VARCHAR(100)  NOT NULL,                      -- enriquecido
  fecha_carga        DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  id_ejecucion       INT           NOT NULL,
  PRIMARY KEY (id_estado),
  UNIQUE KEY uq_dim_estado (estado)
) COMMENT = 'Dimensión estado del pedido';

-- ---------------------------------------------------------------------
-- 2. Tabla de hechos (grano: una línea de detalle de pedido)
-- ---------------------------------------------------------------------
CREATE TABLE hechos_ventas (
  id_venta                  BIGINT         NOT NULL AUTO_INCREMENT,
  id_tiempo                 INT            NOT NULL,
  id_producto               INT            NOT NULL,
  id_cliente                INT            NOT NULL,
  id_empleado               INT            NOT NULL,
  id_oficina                INT            NOT NULL,
  id_estado                 TINYINT        NOT NULL,
  id_pedido                 INT            NOT NULL,   -- dimensión degenerada
  id_detalle_pedido_origen  INT            NOT NULL,   -- trazabilidad con la fuente
  cantidad                  INT            NOT NULL,
  precio_unitario           DECIMAL(15,2)  NOT NULL,
  precio_lista              DECIMAL(15,2)  NOT NULL,   -- enriquecido
  importe_venta             DECIMAL(15,2)  NOT NULL,   -- cantidad * precio_unitario
  descuento                 DECIMAL(15,2)  NOT NULL,   -- cantidad * (precio_lista - precio_unitario)
  costo_total               DECIMAL(15,2)  NOT NULL,   -- cantidad * precio_proveedor
  margen_bruto              DECIMAL(15,2)  NOT NULL,   -- importe_venta - costo_total
  dias_entrega              SMALLINT       NULL,       -- enriquecido
  entregado_a_tiempo        BOOLEAN        NULL,       -- enriquecido
  pedido_con_inconsistencia BOOLEAN        NOT NULL,   -- calidad de datos
  fecha_carga               DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP,
  id_ejecucion              INT            NOT NULL,
  PRIMARY KEY (id_venta),
  UNIQUE KEY uq_hechos_detalle_origen (id_detalle_pedido_origen),
  KEY ix_hechos_tiempo (id_tiempo),
  KEY ix_hechos_producto (id_producto),
  KEY ix_hechos_cliente (id_cliente),
  CONSTRAINT fk_hechos_tiempo   FOREIGN KEY (id_tiempo)   REFERENCES dim_tiempo (id_tiempo),
  CONSTRAINT fk_hechos_producto FOREIGN KEY (id_producto) REFERENCES dim_producto (id_producto),
  CONSTRAINT fk_hechos_cliente  FOREIGN KEY (id_cliente)  REFERENCES dim_cliente (id_cliente),
  CONSTRAINT fk_hechos_empleado FOREIGN KEY (id_empleado) REFERENCES dim_empleado (id_empleado),
  CONSTRAINT fk_hechos_oficina  FOREIGN KEY (id_oficina)  REFERENCES dim_oficina (id_oficina),
  CONSTRAINT fk_hechos_estado   FOREIGN KEY (id_estado)   REFERENCES dim_estado_pedido (id_estado),
  CONSTRAINT ck_hechos_cantidad CHECK (cantidad > 0),
  CONSTRAINT ck_hechos_precio   CHECK (precio_unitario >= 0),
  CONSTRAINT ck_hechos_importe  CHECK (importe_venta = cantidad * precio_unitario),
  CONSTRAINT ck_hechos_margen   CHECK (margen_bruto = importe_venta - costo_total)
) COMMENT = 'Hechos de ventas por línea de pedido';

-- ---------------------------------------------------------------------
-- 3. Vistas analíticas (capa de consumo)
-- ---------------------------------------------------------------------
CREATE VIEW vw_ventas_producto AS
SELECT p.codigo_producto, p.nombre_producto, p.nombre_categoria, p.rango_precio,
       COUNT(DISTINCT h.id_pedido) AS pedidos,
       SUM(h.cantidad)             AS unidades_vendidas,
       SUM(h.importe_venta)        AS importe_total,
       SUM(h.margen_bruto)         AS margen_total
FROM hechos_ventas h
JOIN dim_producto      p ON p.id_producto = h.id_producto
JOIN dim_estado_pedido e ON e.id_estado   = h.id_estado
WHERE e.es_venta_efectiva
GROUP BY p.id_producto, p.codigo_producto, p.nombre_producto, p.nombre_categoria, p.rango_precio;

CREATE VIEW vw_ventas_periodo AS
SELECT t.anio, t.trimestre, t.nombre_trimestre,
       COUNT(DISTINCT h.id_pedido) AS pedidos,
       SUM(h.cantidad)             AS unidades,
       SUM(h.importe_venta)        AS importe_total,
       SUM(h.margen_bruto)         AS margen_total
FROM hechos_ventas h
JOIN dim_tiempo        t ON t.id_tiempo = h.id_tiempo
JOIN dim_estado_pedido e ON e.id_estado = h.id_estado
WHERE e.es_venta_efectiva
GROUP BY t.anio, t.trimestre, t.nombre_trimestre;

CREATE VIEW vw_ventas_geografia AS
SELECT c.zona_comercial, c.pais, c.region, c.mercado,
       COUNT(DISTINCT c.id_cliente_consolidado_origen) AS clientes,
       COUNT(DISTINCT h.id_pedido) AS pedidos,
       SUM(h.importe_venta)        AS importe_total
FROM hechos_ventas h
JOIN dim_cliente       c ON c.id_cliente = h.id_cliente
JOIN dim_estado_pedido e ON e.id_estado  = h.id_estado
WHERE e.es_venta_efectiva
GROUP BY c.zona_comercial, c.pais, c.region, c.mercado;

-- Verificación de la estructura creada
SELECT table_name AS objeto, table_type AS tipo, table_comment AS descripcion
FROM information_schema.tables
WHERE table_schema = 'dm_jardineria'
ORDER BY table_type, table_name;
