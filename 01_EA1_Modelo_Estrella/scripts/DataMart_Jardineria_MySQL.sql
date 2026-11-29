-- =====================================================================
-- EA1 - Modelo estrella del Data Mart de ventas de Jardinería (MySQL 8)
-- Fuente: base de datos transaccional `jardineria`
-- Destino: base de datos analítica `dm_jardineria`
-- =====================================================================

DROP DATABASE IF EXISTS dm_jardineria;
CREATE DATABASE dm_jardineria CHARACTER SET utf8mb4 COLLATE utf8mb4_spanish_ci;
USE dm_jardineria;

-- ---------------------------------------------------------------------
-- 1. Dimensiones
-- ---------------------------------------------------------------------

CREATE TABLE dim_tiempo (
  id_tiempo      INT          NOT NULL,          -- clave inteligente AAAAMMDD
  fecha          DATE         NOT NULL,
  anio           SMALLINT     NOT NULL,
  semestre       TINYINT      NOT NULL,
  trimestre      TINYINT      NOT NULL,
  mes            TINYINT      NOT NULL,
  nombre_mes     VARCHAR(15)  NOT NULL,
  dia            TINYINT      NOT NULL,
  dia_semana     TINYINT      NOT NULL,          -- 1 = lunes ... 7 = domingo
  nombre_dia     VARCHAR(15)  NOT NULL,
  es_fin_semana  BOOLEAN      NOT NULL,
  PRIMARY KEY (id_tiempo),
  UNIQUE KEY uq_dim_tiempo_fecha (fecha)
);

CREATE TABLE dim_producto (
  id_producto            INT            NOT NULL AUTO_INCREMENT,  -- clave subrogada
  id_producto_origen     INT            NOT NULL,                 -- producto.ID_producto
  codigo_producto        VARCHAR(15)    NOT NULL,
  nombre_producto        VARCHAR(70)    NOT NULL,
  id_categoria_origen    INT            NOT NULL,                 -- Categoria_producto.Id_Categoria
  nombre_categoria       VARCHAR(50)    NOT NULL,
  descripcion_categoria  VARCHAR(255)   NULL,
  proveedor              VARCHAR(50)    NULL,
  dimensiones            VARCHAR(25)    NULL,
  precio_venta_lista     DECIMAL(15,2)  NOT NULL,
  precio_proveedor       DECIMAL(15,2)  NULL,
  PRIMARY KEY (id_producto),
  UNIQUE KEY uq_dim_producto_origen (id_producto_origen),
  KEY ix_dim_producto_categoria (nombre_categoria)
);

CREATE TABLE dim_cliente (
  id_cliente          INT            NOT NULL AUTO_INCREMENT,
  id_cliente_origen   INT            NOT NULL,                    -- cliente.ID_cliente
  nombre_cliente      VARCHAR(50)    NOT NULL,
  nombre_contacto     VARCHAR(61)    NULL,
  telefono            VARCHAR(15)    NOT NULL,
  ciudad              VARCHAR(50)    NOT NULL,
  region              VARCHAR(50)    NULL,
  pais                VARCHAR(50)    NULL,
  codigo_postal       VARCHAR(10)    NULL,
  limite_credito      DECIMAL(15,2)  NULL,
  PRIMARY KEY (id_cliente),
  UNIQUE KEY uq_dim_cliente_origen (id_cliente_origen)
);

CREATE TABLE dim_empleado (
  id_empleado          INT           NOT NULL AUTO_INCREMENT,
  id_empleado_origen   INT           NOT NULL,                    -- empleado.ID_empleado
  nombre_completo      VARCHAR(152)  NOT NULL,
  puesto               VARCHAR(50)   NULL,
  email                VARCHAR(100)  NOT NULL,
  nombre_jefe          VARCHAR(152)  NULL,
  PRIMARY KEY (id_empleado),
  UNIQUE KEY uq_dim_empleado_origen (id_empleado_origen)
);

CREATE TABLE dim_oficina (
  id_oficina          INT          NOT NULL AUTO_INCREMENT,
  id_oficina_origen   INT          NOT NULL,                      -- oficina.ID_oficina
  codigo_oficina      VARCHAR(10)  NOT NULL,
  ciudad              VARCHAR(30)  NOT NULL,
  pais                VARCHAR(50)  NOT NULL,
  region              VARCHAR(50)  NULL,
  codigo_postal       VARCHAR(10)  NOT NULL,
  telefono            VARCHAR(20)  NOT NULL,
  PRIMARY KEY (id_oficina),
  UNIQUE KEY uq_dim_oficina_origen (id_oficina_origen)
);

CREATE TABLE dim_estado_pedido (
  id_estado          TINYINT      NOT NULL AUTO_INCREMENT,
  estado             VARCHAR(15)  NOT NULL,
  es_venta_efectiva  BOOLEAN      NOT NULL,     -- FALSE para pedidos rechazados
  PRIMARY KEY (id_estado),
  UNIQUE KEY uq_dim_estado (estado)
);

-- ---------------------------------------------------------------------
-- 2. Tabla de hechos (grano: una línea de detalle de pedido)
-- ---------------------------------------------------------------------

CREATE TABLE hechos_ventas (
  id_venta                 BIGINT         NOT NULL AUTO_INCREMENT,
  id_tiempo                INT            NOT NULL,
  id_producto              INT            NOT NULL,
  id_cliente               INT            NOT NULL,
  id_empleado              INT            NOT NULL,
  id_oficina               INT            NOT NULL,
  id_estado                TINYINT        NOT NULL,
  id_pedido                INT            NOT NULL,   -- dimensión degenerada
  id_detalle_pedido_origen INT            NOT NULL,   -- trazabilidad con la fuente
  cantidad                 INT            NOT NULL,
  precio_unitario          DECIMAL(15,2)  NOT NULL,
  importe_venta            DECIMAL(15,2)  NOT NULL,   -- cantidad * precio_unitario
  costo_total              DECIMAL(15,2)  NOT NULL,   -- cantidad * precio_proveedor
  margen_bruto             DECIMAL(15,2)  NOT NULL,   -- importe_venta - costo_total
  PRIMARY KEY (id_venta),
  UNIQUE KEY uq_hechos_detalle_origen (id_detalle_pedido_origen),
  CONSTRAINT fk_hechos_tiempo   FOREIGN KEY (id_tiempo)   REFERENCES dim_tiempo (id_tiempo),
  CONSTRAINT fk_hechos_producto FOREIGN KEY (id_producto) REFERENCES dim_producto (id_producto),
  CONSTRAINT fk_hechos_cliente  FOREIGN KEY (id_cliente)  REFERENCES dim_cliente (id_cliente),
  CONSTRAINT fk_hechos_empleado FOREIGN KEY (id_empleado) REFERENCES dim_empleado (id_empleado),
  CONSTRAINT fk_hechos_oficina  FOREIGN KEY (id_oficina)  REFERENCES dim_oficina (id_oficina),
  CONSTRAINT fk_hechos_estado   FOREIGN KEY (id_estado)   REFERENCES dim_estado_pedido (id_estado),
  CONSTRAINT ck_hechos_cantidad CHECK (cantidad > 0),
  CONSTRAINT ck_hechos_precio   CHECK (precio_unitario >= 0)
);

-- ---------------------------------------------------------------------
-- 3. Carga (ETL) desde la base transaccional `jardineria`
-- ---------------------------------------------------------------------

-- 3.1 Calendario completo entre la primera y la última fecha de pedido
SET @@cte_max_recursion_depth = 10000;
SET lc_time_names = 'es_ES';

INSERT INTO dim_tiempo
WITH RECURSIVE calendario (fecha) AS (
  SELECT MIN(fecha_pedido) FROM jardineria.pedido
  UNION ALL
  SELECT fecha + INTERVAL 1 DAY FROM calendario
  WHERE fecha < (SELECT MAX(fecha_pedido) FROM jardineria.pedido)
)
SELECT CAST(DATE_FORMAT(fecha, '%Y%m%d') AS UNSIGNED),
       fecha,
       YEAR(fecha),
       IF(MONTH(fecha) <= 6, 1, 2),
       QUARTER(fecha),
       MONTH(fecha),
       MONTHNAME(fecha),
       DAY(fecha),
       WEEKDAY(fecha) + 1,
       DAYNAME(fecha),
       WEEKDAY(fecha) >= 5
FROM calendario;

INSERT INTO dim_producto (id_producto_origen, codigo_producto, nombre_producto, id_categoria_origen,
                          nombre_categoria, descripcion_categoria, proveedor, dimensiones,
                          precio_venta_lista, precio_proveedor)
SELECT p.ID_producto, p.CodigoProducto, p.nombre, c.Id_Categoria,
       c.Desc_Categoria, LEFT(c.descripcion_texto, 255), p.proveedor, p.dimensiones,
       p.precio_venta, p.precio_proveedor
FROM jardineria.producto p
JOIN jardineria.Categoria_producto c ON c.Id_Categoria = p.Categoria;

INSERT INTO dim_cliente (id_cliente_origen, nombre_cliente, nombre_contacto, telefono, ciudad,
                         region, pais, codigo_postal, limite_credito)
SELECT ID_cliente, nombre_cliente,
       NULLIF(TRIM(CONCAT_WS(' ', nombre_contacto, apellido_contacto)), ''),
       telefono, ciudad, region, pais, codigo_postal, limite_credito
FROM jardineria.cliente;

INSERT INTO dim_empleado (id_empleado_origen, nombre_completo, puesto, email, nombre_jefe)
SELECT e.ID_empleado,
       TRIM(CONCAT_WS(' ', e.nombre, e.apellido1, NULLIF(e.apellido2, ''))),
       e.puesto, e.email,
       TRIM(CONCAT_WS(' ', j.nombre, j.apellido1, NULLIF(j.apellido2, '')))
FROM jardineria.empleado e
LEFT JOIN jardineria.empleado j ON j.ID_empleado = e.ID_jefe;

INSERT INTO dim_oficina (id_oficina_origen, codigo_oficina, ciudad, pais, region, codigo_postal, telefono)
SELECT ID_oficina, Descripcion, ciudad, pais, region, codigo_postal, telefono
FROM jardineria.oficina;

INSERT INTO dim_estado_pedido (estado, es_venta_efectiva)
SELECT DISTINCT estado, estado <> 'Rechazado'
FROM jardineria.pedido;

-- 3.2 Hechos: cada línea de detalle_pedido con sus claves subrogadas.
-- La oficina se toma del representante de ventas asignado al cliente.
INSERT INTO hechos_ventas (id_tiempo, id_producto, id_cliente, id_empleado, id_oficina, id_estado,
                           id_pedido, id_detalle_pedido_origen, cantidad, precio_unitario,
                           importe_venta, costo_total, margen_bruto)
SELECT t.id_tiempo, dp.id_producto, dc.id_cliente, de.id_empleado, dof.id_oficina, des.id_estado,
       pe.ID_pedido, d.ID_detalle_pedido, d.cantidad, d.precio_unidad,
       d.cantidad * d.precio_unidad,
       d.cantidad * dp.precio_proveedor,
       d.cantidad * (d.precio_unidad - dp.precio_proveedor)
FROM jardineria.detalle_pedido d
JOIN jardineria.pedido   pe ON pe.ID_pedido  = d.ID_pedido
JOIN jardineria.cliente  c  ON c.ID_cliente  = pe.ID_cliente
JOIN jardineria.empleado e  ON e.ID_empleado = c.ID_empleado_rep_ventas
JOIN dim_tiempo        t   ON t.fecha               = pe.fecha_pedido
JOIN dim_producto      dp  ON dp.id_producto_origen = d.ID_producto
JOIN dim_cliente       dc  ON dc.id_cliente_origen  = c.ID_cliente
JOIN dim_empleado      de  ON de.id_empleado_origen = e.ID_empleado
JOIN dim_oficina       dof ON dof.id_oficina_origen = e.ID_oficina
JOIN dim_estado_pedido des ON des.estado            = pe.estado;

-- ---------------------------------------------------------------------
-- 4. Consultas que responden a las preguntas de negocio
-- ---------------------------------------------------------------------

-- 4.1 Producto más vendido (por unidades)
SELECT p.codigo_producto, p.nombre_producto, p.nombre_categoria,
       SUM(h.cantidad) AS unidades_vendidas, SUM(h.importe_venta) AS importe_total
FROM hechos_ventas h
JOIN dim_producto p ON p.id_producto = h.id_producto
GROUP BY p.id_producto, p.codigo_producto, p.nombre_producto, p.nombre_categoria
ORDER BY unidades_vendidas DESC
LIMIT 5;

-- 4.2 Categoría con más productos (catálogo y productos efectivamente vendidos)
SELECT p.nombre_categoria,
       COUNT(*) AS productos_en_catalogo,
       COUNT(DISTINCT h.id_producto) AS productos_vendidos
FROM dim_producto p
LEFT JOIN (SELECT DISTINCT id_producto FROM hechos_ventas) h ON h.id_producto = p.id_producto
GROUP BY p.nombre_categoria
ORDER BY productos_en_catalogo DESC;

-- 4.3 Año con más ventas (pedidos, unidades e importe)
SELECT t.anio,
       COUNT(DISTINCT h.id_pedido) AS pedidos,
       SUM(h.cantidad)             AS unidades,
       SUM(h.importe_venta)        AS importe_total
FROM hechos_ventas h
JOIN dim_tiempo t ON t.id_tiempo = h.id_tiempo
GROUP BY t.anio
ORDER BY t.anio;

-- 4.4 Variante de 4.3 que excluye los pedidos rechazados
SELECT t.anio,
       COUNT(DISTINCT h.id_pedido) AS pedidos,
       SUM(h.importe_venta)        AS importe_total
FROM hechos_ventas h
JOIN dim_tiempo        t ON t.id_tiempo = h.id_tiempo
JOIN dim_estado_pedido e ON e.id_estado = h.id_estado
WHERE e.es_venta_efectiva
GROUP BY t.anio
ORDER BY t.anio;
