-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Script 03: Transformación de los datos en staging
-- Base de datos: staging
-- Se crea una capa de transformación (tablas tr_) con la misma forma
-- que las tablas del modelo estrella, pero identificadas con las claves
-- del origen. El procedimiento sp_etl_transformar aplica tres grupos
-- de técnicas:
--  * Limpieza       : exclusión de la línea duplicada, corrección de
--                     ciudad/región invertidas, valores vacíos -> texto
--                     estándar, código postal sin prefijo de estado.
--  * Normalización  : teléfonos en formato internacional, nombres de
--                     ciudad, región y categoría estandarizados, nombres
--                     de cliente en mayúscula inicial, nombres de mes y
--                     día en español independientes de la configuración.
--  * Enriquecimiento: atributos y medidas derivadas (rango de precio,
--                     margen, segmento de crédito, mercado, zona
--                     comercial, nivel jerárquico, días de entrega,
--                     cumplimiento de entrega, descuento, cliente
--                     consolidado, calendario completo).
-- =====================================================================

USE staging;

-- ---------------------------------------------------------------------
-- 1. Tablas de la capa de transformación
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS tr_hechos_ventas;
DROP TABLE IF EXISTS tr_dim_tiempo;
DROP TABLE IF EXISTS tr_dim_producto;
DROP TABLE IF EXISTS tr_dim_cliente;
DROP TABLE IF EXISTS tr_dim_empleado;
DROP TABLE IF EXISTS tr_dim_oficina;
DROP TABLE IF EXISTS tr_dim_estado_pedido;

CREATE TABLE tr_dim_tiempo (
  id_tiempo         INT          NOT NULL,      -- AAAAMMDD
  fecha             DATE         NOT NULL,
  anio              SMALLINT     NOT NULL,
  semestre          TINYINT      NOT NULL,
  trimestre         TINYINT      NOT NULL,
  nombre_trimestre  CHAR(7)      NOT NULL,      -- T1-2008
  mes               TINYINT      NOT NULL,
  nombre_mes        VARCHAR(15)  NOT NULL,
  anio_mes          CHAR(7)      NOT NULL,      -- 2008-01
  dia               TINYINT      NOT NULL,
  dia_semana        TINYINT      NOT NULL,      -- 1 = lunes ... 7 = domingo
  nombre_dia        VARCHAR(15)  NOT NULL,
  es_fin_semana     BOOLEAN      NOT NULL,
  PRIMARY KEY (id_tiempo),
  UNIQUE KEY uq_tr_tiempo_fecha (fecha)
) COMMENT = 'Transformación: calendario';

CREATE TABLE tr_dim_producto (
  id_producto_origen     INT            NOT NULL,
  codigo_producto        VARCHAR(15)    NOT NULL,
  nombre_producto        VARCHAR(70)    NOT NULL,
  id_categoria_origen    INT            NOT NULL,
  nombre_categoria       VARCHAR(50)    NOT NULL,
  descripcion_categoria  VARCHAR(255)   NULL,
  proveedor              VARCHAR(50)    NOT NULL,
  dimensiones            VARCHAR(25)    NOT NULL,
  precio_venta_lista     DECIMAL(15,2)  NOT NULL,
  precio_proveedor       DECIMAL(15,2)  NOT NULL,
  margen_unitario        DECIMAL(15,2)  NOT NULL,
  margen_porcentaje      DECIMAL(5,2)   NOT NULL,
  rango_precio           VARCHAR(10)    NOT NULL,
  PRIMARY KEY (id_producto_origen)
) COMMENT = 'Transformación: productos';

CREATE TABLE tr_dim_cliente (
  id_cliente_origen              INT            NOT NULL,
  nombre_cliente                 VARCHAR(50)    NOT NULL,
  nombre_contacto                VARCHAR(61)    NOT NULL,
  telefono                       VARCHAR(20)    NOT NULL,
  telefono_valido                BOOLEAN        NOT NULL,
  ciudad                         VARCHAR(50)    NOT NULL,
  region                         VARCHAR(50)    NOT NULL,
  pais                           VARCHAR(50)    NOT NULL,
  codigo_iso_pais                CHAR(2)        NOT NULL,
  zona_comercial                 VARCHAR(10)    NOT NULL,
  mercado                        VARCHAR(15)    NOT NULL,
  codigo_postal                  VARCHAR(10)    NOT NULL,
  limite_credito                 DECIMAL(15,2)  NOT NULL,
  segmento_credito               VARCHAR(10)    NOT NULL,
  posible_duplicado              BOOLEAN        NOT NULL,
  id_cliente_consolidado_origen  INT            NOT NULL,
  PRIMARY KEY (id_cliente_origen)
) COMMENT = 'Transformación: clientes';

CREATE TABLE tr_dim_empleado (
  id_empleado_origen       INT           NOT NULL,
  nombre_completo          VARCHAR(152)  NOT NULL,
  puesto                   VARCHAR(50)   NOT NULL,
  email                    VARCHAR(100)  NOT NULL,
  nombre_jefe              VARCHAR(152)  NOT NULL,
  codigo_oficina           VARCHAR(10)   NOT NULL,
  nivel_jerarquico         TINYINT       NOT NULL,
  es_representante_ventas  BOOLEAN       NOT NULL,
  PRIMARY KEY (id_empleado_origen)
) COMMENT = 'Transformación: empleados';

CREATE TABLE tr_dim_oficina (
  id_oficina_origen  INT          NOT NULL,
  codigo_oficina     VARCHAR(10)  NOT NULL,
  ciudad             VARCHAR(30)  NOT NULL,
  pais               VARCHAR(50)  NOT NULL,
  region             VARCHAR(50)  NOT NULL,
  zona_comercial     VARCHAR(10)  NOT NULL,
  codigo_postal      VARCHAR(10)  NOT NULL,
  telefono           VARCHAR(20)  NOT NULL,
  PRIMARY KEY (id_oficina_origen)
) COMMENT = 'Transformación: oficinas';

CREATE TABLE tr_dim_estado_pedido (
  estado             VARCHAR(15)   NOT NULL,
  es_venta_efectiva  BOOLEAN       NOT NULL,
  descripcion        VARCHAR(100)  NOT NULL,
  PRIMARY KEY (estado)
) COMMENT = 'Transformación: estados de pedido';

CREATE TABLE tr_hechos_ventas (
  id_detalle_pedido_origen  INT            NOT NULL,
  id_pedido                 INT            NOT NULL,
  fecha_pedido              DATE           NOT NULL,
  id_producto_origen        INT            NOT NULL,
  id_cliente_origen         INT            NOT NULL,
  id_empleado_origen        INT            NOT NULL,
  id_oficina_origen         INT            NOT NULL,
  estado                    VARCHAR(15)    NOT NULL,
  cantidad                  INT            NOT NULL,
  precio_unitario           DECIMAL(15,2)  NOT NULL,
  precio_lista              DECIMAL(15,2)  NOT NULL,
  importe_venta             DECIMAL(15,2)  NOT NULL,
  descuento                 DECIMAL(15,2)  NOT NULL,
  costo_total               DECIMAL(15,2)  NOT NULL,
  margen_bruto              DECIMAL(15,2)  NOT NULL,
  dias_entrega              SMALLINT       NULL,
  entregado_a_tiempo        BOOLEAN        NULL,
  pedido_con_inconsistencia BOOLEAN        NOT NULL,
  PRIMARY KEY (id_detalle_pedido_origen)
) COMMENT = 'Transformación: líneas de venta listas para el data mart';

-- ---------------------------------------------------------------------
-- 2. Procedimiento de transformación
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_etl_transformar;

DELIMITER $$

CREATE PROCEDURE sp_etl_transformar(IN p_id_ejecucion INT)
SQL SECURITY INVOKER
BEGIN
  DECLARE v_filas    INT;
  DECLARE v_leidas   INT;
  DECLARE v_mensaje  VARCHAR(500);
  DECLARE v_regla    INT;

  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_mensaje = MESSAGE_TEXT;
    ROLLBACK;
    CALL sp_etl_registrar(p_id_ejecucion, 'TRANSFORMACION', 'staging', 0, 0, 0, 'ERROR', v_mensaje);
    RESIGNAL;
  END;

  SET SESSION cte_max_recursion_depth = 10000;
  START TRANSACTION;

  DELETE FROM tr_hechos_ventas;
  DELETE FROM tr_dim_tiempo;
  DELETE FROM tr_dim_producto;
  DELETE FROM tr_dim_cliente;
  DELETE FROM tr_dim_empleado;
  DELETE FROM tr_dim_oficina;
  DELETE FROM tr_dim_estado_pedido;

  -- 2.1 Calendario (enriquecimiento): años completos entre el primer y
  --     el último pedido; nombres en español con ELT para no depender
  --     de la configuración regional del servidor.
  INSERT INTO tr_dim_tiempo
  WITH RECURSIVE calendario (fecha) AS (
    SELECT MAKEDATE(YEAR(MIN(fecha_pedido)), 1) FROM stg_pedido
    UNION ALL
    SELECT fecha + INTERVAL 1 DAY FROM calendario
    WHERE fecha < (SELECT MAKEDATE(YEAR(MAX(fecha_pedido)) + 1, 1) - INTERVAL 1 DAY FROM stg_pedido)
  )
  SELECT CAST(DATE_FORMAT(fecha, '%Y%m%d') AS UNSIGNED),
         fecha,
         YEAR(fecha),
         IF(MONTH(fecha) <= 6, 1, 2),
         QUARTER(fecha),
         CONCAT('T', QUARTER(fecha), '-', YEAR(fecha)),
         MONTH(fecha),
         ELT(MONTH(fecha), 'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio',
             'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'),
         DATE_FORMAT(fecha, '%Y-%m'),
         DAY(fecha),
         WEEKDAY(fecha) + 1,
         ELT(WEEKDAY(fecha) + 1, 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes',
             'Sábado', 'Domingo'),
         WEEKDAY(fecha) >= 5
  FROM calendario;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'TRANSFORMACION', 'tr_dim_tiempo',
       (SELECT COUNT(*) FROM stg_pedido), v_filas, 0, 'OK',
       'Calendario de años completos generado con CTE recursiva');

  -- 2.2 Productos: espacios internos repetidos -> uno solo, categoría con
  --     ortografía estándar, vacíos -> 'No informado', margen unitario,
  --     margen % y rango de precio (enriquecimiento).
  INSERT INTO tr_dim_producto
  SELECT p.id_producto, p.codigo_producto,
         REGEXP_REPLACE(p.nombre_producto, ' {2,}', ' '),
         p.id_categoria,
         COALESCE(rc.nombre, c.nombre_categoria),
         c.descripcion_categoria,
         COALESCE(p.proveedor, 'No informado'),
         COALESCE(p.dimensiones, 'No informado'),
         p.precio_venta,
         COALESCE(p.precio_proveedor, 0),
         p.precio_venta - COALESCE(p.precio_proveedor, 0),
         ROUND((p.precio_venta - COALESCE(p.precio_proveedor, 0)) * 100 / NULLIF(p.precio_venta, 0), 2),
         CASE WHEN p.precio_venta < 15 THEN 'Bajo'
              WHEN p.precio_venta < 50 THEN 'Medio'
              ELSE 'Alto' END
  FROM stg_producto p
  JOIN stg_categoria_producto c ON c.id_categoria = p.id_categoria
  LEFT JOIN ref_categoria rc ON rc.nombre_origen = c.nombre_categoria;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'TRANSFORMACION', 'tr_dim_producto',
       (SELECT COUNT(*) FROM stg_producto), v_filas, 0, 'OK', NULL);

  -- 2.3 Clientes
  --  * Nombre en minúscula -> mayúscula inicial en cada palabra (JSON_TABLE).
  --  * Teléfono: solo dígitos, sin prefijo de país ni 0 inicial, y con
  --    formato +prefijo número; se valida la longitud esperada del país.
  --  * Ciudad y región corregidas con ref_ubicacion_cliente.
  --  * Enriquecimiento: código ISO, zona comercial, mercado, segmento
  --    de crédito y cliente consolidado (el duplicado apunta al original).
  INSERT INTO tr_dim_cliente
  WITH base AS (
    SELECT c.*,
           REGEXP_REPLACE(c.telefono, '[^0-9]', '') AS digitos,
           rp.prefijo_telefono, rp.digitos_nacionales, rp.codigo_iso, rp.zona_comercial
    FROM stg_cliente c
    JOIN ref_pais rp ON rp.pais = c.pais
  ),
  telefono AS (
    SELECT id_cliente,
           CASE WHEN digitos LIKE CONCAT(prefijo_telefono, '%')
                 AND CHAR_LENGTH(digitos) > digitos_nacionales
                THEN SUBSTRING(digitos, CHAR_LENGTH(prefijo_telefono) + 1)
                ELSE digitos END AS sin_prefijo
    FROM base
  ),
  nombre AS (
    SELECT b.id_cliente,
           GROUP_CONCAT(CONCAT(UPPER(LEFT(w.palabra, 1)), SUBSTRING(w.palabra, 2))
                        ORDER BY w.pos SEPARATOR ' ') AS nombre_cliente
    FROM base b,
         JSON_TABLE(CONCAT('["', REPLACE(b.nombre_cliente, ' ', '","'), '"]'),
                    '$[*]' COLUMNS (pos FOR ORDINALITY, palabra VARCHAR(50) PATH '$')) AS w
    WHERE BINARY b.nombre_cliente = BINARY LOWER(b.nombre_cliente)
    GROUP BY b.id_cliente
  )
  SELECT b.id_cliente,
         COALESCE(n.nombre_cliente, b.nombre_cliente),
         COALESCE(b.nombre_contacto, 'No informado'),
         CONCAT('+', b.prefijo_telefono, ' ',
                IF(t.sin_prefijo LIKE '0%' AND CHAR_LENGTH(t.sin_prefijo) = b.digitos_nacionales + 1,
                   SUBSTRING(t.sin_prefijo, 2), t.sin_prefijo)),
         CHAR_LENGTH(IF(t.sin_prefijo LIKE '0%' AND CHAR_LENGTH(t.sin_prefijo) = b.digitos_nacionales + 1,
                        SUBSTRING(t.sin_prefijo, 2), t.sin_prefijo)) = b.digitos_nacionales,
         COALESCE(u.ciudad, b.ciudad),
         COALESCE(u.region, b.region, 'No informada'),
         b.pais,
         b.codigo_iso,
         b.zona_comercial,
         IF(b.pais = 'España', 'Nacional', 'Internacional'),
         COALESCE(b.codigo_postal, 'No informado'),
         COALESCE(b.limite_credito, 0),
         CASE WHEN COALESCE(b.limite_credito, 0) < 10000 THEN 'Pequeño'
              WHEN b.limite_credito < 50000 THEN 'Mediano'
              ELSE 'Grande' END,
         b.posible_duplicado,
         MIN(b.id_cliente) OVER (PARTITION BY b.nombre_cliente, b.telefono, b.ciudad)
  FROM base b
  JOIN telefono t ON t.id_cliente = b.id_cliente
  LEFT JOIN nombre n ON n.id_cliente = b.id_cliente
  LEFT JOIN ref_ubicacion_cliente u
         ON u.ciudad_origen = b.ciudad AND u.region_origen = COALESCE(b.region, '');
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'TRANSFORMACION', 'tr_dim_cliente',
       (SELECT COUNT(*) FROM stg_cliente), v_filas,
       (SELECT COUNT(*) FROM stg_cliente) - v_filas, 'OK', NULL);

  -- 2.4 Empleados: jefe y nivel jerárquico (CTE recursiva desde el
  --     director general), oficina y marca de representante de ventas.
  INSERT INTO tr_dim_empleado
  WITH RECURSIVE jerarquia (id_empleado, nivel) AS (
    SELECT id_empleado, 1 FROM stg_empleado WHERE id_jefe IS NULL
    UNION ALL
    SELECT e.id_empleado, j.nivel + 1
    FROM stg_empleado e JOIN jerarquia j ON e.id_jefe = j.id_empleado
  )
  SELECT e.id_empleado, e.nombre_completo,
         COALESCE(e.puesto, 'No informado'),
         e.email,
         COALESCE(j.nombre_completo, 'Sin jefe (Dirección General)'),
         o.codigo_oficina,
         h.nivel,
         e.puesto = 'Representante Ventas'
  FROM stg_empleado e
  JOIN jerarquia h ON h.id_empleado = e.id_empleado
  JOIN stg_oficina o ON o.id_oficina = e.id_oficina
  LEFT JOIN stg_empleado j ON j.id_empleado = e.id_jefe;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'TRANSFORMACION', 'tr_dim_empleado',
       (SELECT COUNT(*) FROM stg_empleado), v_filas,
       (SELECT COUNT(*) FROM stg_empleado) - v_filas, 'OK', NULL);

  -- 2.5 Oficinas: ciudad y región administrativa estandarizadas, zona
  --     comercial y código postal sin prefijo de estado (NSW 2010 -> 2010).
  INSERT INTO tr_dim_oficina
  SELECT o.id_oficina, o.codigo_oficina,
         COALESCE(r.ciudad, o.ciudad),
         o.pais,
         COALESCE(r.region, o.region, 'No informada'),
         rp.zona_comercial,
         REGEXP_REPLACE(o.codigo_postal, '^[A-Z]{2,3} ', ''),
         o.telefono
  FROM stg_oficina o
  JOIN ref_pais rp ON rp.pais = o.pais
  LEFT JOIN ref_oficina r ON r.codigo_oficina = o.codigo_oficina;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'TRANSFORMACION', 'tr_dim_oficina',
       (SELECT COUNT(*) FROM stg_oficina), v_filas,
       (SELECT COUNT(*) FROM stg_oficina) - v_filas, 'OK', NULL);

  -- 2.6 Estados de pedido con regla de negocio (venta efectiva)
  INSERT INTO tr_dim_estado_pedido
  SELECT DISTINCT estado,
         estado <> 'Rechazado',
         CASE estado
           WHEN 'Entregado' THEN 'Pedido entregado al cliente'
           WHEN 'Pendiente' THEN 'Pedido registrado y aún no entregado'
           WHEN 'Rechazado' THEN 'Pedido rechazado; no cuenta como venta efectiva'
           ELSE 'Estado sin descripción' END
  FROM stg_pedido;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'TRANSFORMACION', 'tr_dim_estado_pedido',
       (SELECT COUNT(DISTINCT estado) FROM stg_pedido), v_filas, 0, 'OK', NULL);

  -- 2.7 Limpieza de caracteres mal codificados (p. ej. 'DECÃ“' -> 'DECÓ').
  --     Se recorre ref_codificacion y se reemplaza cada secuencia errónea
  --     en los textos descriptivos de productos y clientes.
  SET v_filas = 0;
  SET v_regla = 1;
  WHILE v_regla <= (SELECT MAX(id_regla) FROM ref_codificacion) DO
    UPDATE tr_dim_producto p
    JOIN ref_codificacion r ON r.id_regla = v_regla
    SET p.nombre_producto = REPLACE(p.nombre_producto, r.texto_erroneo, r.texto_correcto);
    SET v_filas = v_filas + ROW_COUNT();

    UPDATE tr_dim_cliente c
    JOIN ref_codificacion r ON r.id_regla = v_regla
    SET c.nombre_cliente  = REPLACE(c.nombre_cliente,  r.texto_erroneo, r.texto_correcto),
        c.nombre_contacto = REPLACE(c.nombre_contacto, r.texto_erroneo, r.texto_correcto);
    SET v_filas = v_filas + ROW_COUNT();

    SET v_regla = v_regla + 1;
  END WHILE;
  CALL sp_etl_registrar(p_id_ejecucion, 'TRANSFORMACION', 'limpieza_codificacion',
       (SELECT COUNT(*) FROM ref_codificacion), v_filas, 0, 'OK',
       CONCAT(v_filas, ' textos corregidos con ref_codificacion'));

  -- 2.8 Hechos
  --  a) Rechazos: líneas duplicadas y líneas cuyo producto, cliente,
  --     representante u oficina no existe en las tablas transformadas.
  INSERT INTO etl_rechazo (id_ejecucion, tabla_origen, id_registro, motivo)
  SELECT p_id_ejecucion, 'stg_detalle_pedido', d.id_detalle_pedido,
         CASE
           WHEN d.es_duplicado THEN CONCAT('Línea duplicada del pedido ', d.id_pedido,
                                           ' (producto ', d.id_producto, '); se conserva la primera')
           WHEN tp.id_producto_origen IS NULL THEN 'Producto inexistente'
           WHEN tc.id_cliente_origen  IS NULL THEN 'Cliente inexistente'
           WHEN te.id_empleado_origen IS NULL THEN 'Cliente sin representante de ventas válido'
           ELSE 'Oficina inexistente'
         END
  FROM stg_detalle_pedido d
  JOIN stg_pedido   pe ON pe.id_pedido  = d.id_pedido
  JOIN stg_cliente  c  ON c.id_cliente  = pe.id_cliente
  LEFT JOIN stg_empleado    e  ON e.id_empleado         = c.id_empleado_rep_ventas
  LEFT JOIN tr_dim_producto tp ON tp.id_producto_origen = d.id_producto
  LEFT JOIN tr_dim_cliente  tc ON tc.id_cliente_origen  = c.id_cliente
  LEFT JOIN tr_dim_empleado te ON te.id_empleado_origen = e.id_empleado
  LEFT JOIN tr_dim_oficina  tof ON tof.id_oficina_origen = e.id_oficina
  WHERE d.es_duplicado
     OR tp.id_producto_origen IS NULL
     OR tc.id_cliente_origen  IS NULL
     OR te.id_empleado_origen IS NULL
     OR tof.id_oficina_origen IS NULL;

  --  b) Líneas válidas con medidas calculadas y enriquecidas
  INSERT INTO tr_hechos_ventas
  SELECT d.id_detalle_pedido,
         d.id_pedido,
         pe.fecha_pedido,
         d.id_producto,
         c.id_cliente,
         e.id_empleado,
         e.id_oficina,
         pe.estado,
         d.cantidad,
         d.precio_unidad,
         tp.precio_venta_lista,
         d.cantidad * d.precio_unidad,
         d.cantidad * (tp.precio_venta_lista - d.precio_unidad),
         d.cantidad * tp.precio_proveedor,
         d.cantidad * (d.precio_unidad - tp.precio_proveedor),
         IF(pe.fecha_entrega >= pe.fecha_pedido, DATEDIFF(pe.fecha_entrega, pe.fecha_pedido), NULL),
         IF(pe.fecha_entrega IS NULL, NULL, pe.fecha_entrega <= pe.fecha_esperada),
         pe.inconsistencia_fechas
  FROM stg_detalle_pedido d
  JOIN stg_pedido      pe ON pe.id_pedido          = d.id_pedido
  JOIN stg_cliente     c  ON c.id_cliente          = pe.id_cliente
  JOIN stg_empleado    e  ON e.id_empleado         = c.id_empleado_rep_ventas
  JOIN tr_dim_producto tp ON tp.id_producto_origen = d.id_producto
  JOIN tr_dim_cliente  tc ON tc.id_cliente_origen  = c.id_cliente
  JOIN tr_dim_empleado te ON te.id_empleado_origen = e.id_empleado
  JOIN tr_dim_oficina  tof ON tof.id_oficina_origen = e.id_oficina
  WHERE NOT d.es_duplicado;
  SET v_filas = ROW_COUNT();
  SET v_leidas = (SELECT COUNT(*) FROM stg_detalle_pedido);
  CALL sp_etl_registrar(p_id_ejecucion, 'TRANSFORMACION', 'tr_hechos_ventas',
       v_leidas, v_filas, v_leidas - v_filas, 'OK',
       'Líneas rechazadas registradas en etl_rechazo');

  -- 2.9 Control: toda línea leída debe quedar transformada o rechazada
  IF v_leidas <> v_filas + (SELECT COUNT(*) FROM etl_rechazo WHERE id_ejecucion = p_id_ejecucion) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Líneas leídas <> líneas transformadas + rechazadas';
  END IF;

  COMMIT;
END$$

DELIMITER ;
