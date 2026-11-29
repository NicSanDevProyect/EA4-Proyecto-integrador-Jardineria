-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Script completo: reúne los scripts 01 a 07 en el orden de ejecución.
-- Requisitos: bases jardineria y staging (EA2) restauradas.
-- =====================================================================

-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Script 01: Objetos de control y tablas de referencia del ETL
-- Base de datos: staging (creada en la EA2)
-- Se agregan, sin modificar las tablas stg_ existentes:
--  * etl_ejecucion  : una fila por cada ejecución del proceso ETL.
--  * etl_bitacora   : una fila por paso (extracción, transformación,
--                     carga) con filas leídas, escritas y rechazadas.
--  * etl_rechazo    : registros que no pasan a data mart y su motivo.
--  * etl_validacion : resultado de las pruebas de calidad posteriores
--                     a la carga.
--  * ref_pais, ref_ubicacion_cliente, ref_oficina, ref_categoria:
--    tablas de referencia (mapeos) que usa la transformación para
--    normalizar y enriquecer los datos.
-- =====================================================================

USE staging;

-- ---------------------------------------------------------------------
-- 1. Tablas de control del proceso
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS etl_validacion;
DROP TABLE IF EXISTS etl_rechazo;
DROP TABLE IF EXISTS etl_bitacora;
DROP TABLE IF EXISTS etl_ejecucion;

CREATE TABLE etl_ejecucion (
  id_ejecucion   INT           NOT NULL AUTO_INCREMENT,
  fecha_inicio   DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  fecha_fin      DATETIME      NULL,
  estado         VARCHAR(12)   NOT NULL DEFAULT 'EN CURSO',   -- EN CURSO / OK / ERROR
  usuario        VARCHAR(100)  NOT NULL,
  mensaje        VARCHAR(500)  NULL,
  PRIMARY KEY (id_ejecucion)
) COMMENT = 'Cada ejecución completa del proceso ETL';

CREATE TABLE etl_bitacora (
  id_bitacora       INT           NOT NULL AUTO_INCREMENT,
  id_ejecucion      INT           NOT NULL,
  etapa             VARCHAR(20)   NOT NULL,                  -- EXTRACCION / TRANSFORMACION / CARGA / VALIDACION
  objeto            VARCHAR(60)   NOT NULL,                  -- tabla destino del paso
  filas_leidas      INT           NOT NULL DEFAULT 0,
  filas_escritas    INT           NOT NULL DEFAULT 0,
  filas_rechazadas  INT           NOT NULL DEFAULT 0,
  estado            VARCHAR(10)   NOT NULL,                  -- OK / ERROR
  mensaje           VARCHAR(500)  NULL,
  fecha_registro    DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id_bitacora),
  KEY ix_etl_bitacora_ejecucion (id_ejecucion)
) COMMENT = 'Detalle de cada paso del ETL';

CREATE TABLE etl_rechazo (
  id_rechazo     INT           NOT NULL AUTO_INCREMENT,
  id_ejecucion   INT           NOT NULL,
  tabla_origen   VARCHAR(60)   NOT NULL,
  id_registro    VARCHAR(30)   NOT NULL,
  motivo         VARCHAR(255)  NOT NULL,
  fecha_rechazo  DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id_rechazo),
  KEY ix_etl_rechazo_ejecucion (id_ejecucion)
) COMMENT = 'Registros excluidos del data mart y motivo';

CREATE TABLE etl_validacion (
  id_validacion  INT            NOT NULL AUTO_INCREMENT,
  id_ejecucion   INT            NOT NULL,
  prueba         VARCHAR(100)   NOT NULL,
  esperado       DECIMAL(15,2)  NOT NULL,
  obtenido       DECIMAL(15,2)  NOT NULL,
  resultado      VARCHAR(10)    NOT NULL,                    -- OK / FALLA
  PRIMARY KEY (id_validacion),
  KEY ix_etl_validacion_ejecucion (id_ejecucion)
) COMMENT = 'Pruebas de calidad posteriores a la carga del data mart';

-- ---------------------------------------------------------------------
-- 2. Tablas de referencia para normalización y enriquecimiento
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS ref_pais;
CREATE TABLE ref_pais (
  pais               VARCHAR(50)  NOT NULL,    -- nombre estandarizado (EA2)
  codigo_iso         CHAR(2)      NOT NULL,
  prefijo_telefono   VARCHAR(4)   NOT NULL,
  digitos_nacionales TINYINT      NOT NULL,    -- longitud esperada sin prefijo
  zona_comercial     VARCHAR(10)  NOT NULL,    -- EMEA / AMER / APAC
  PRIMARY KEY (pais)
) COMMENT = 'Catálogo de países: ISO, prefijo telefónico y zona comercial';

INSERT INTO ref_pais VALUES
  ('España',         'ES', '34', 9,  'EMEA'),
  ('Francia',        'FR', '33', 9,  'EMEA'),
  ('Reino Unido',    'GB', '44', 10, 'EMEA'),
  ('Estados Unidos', 'US', '1',  10, 'AMER'),
  ('Australia',      'AU', '61', 9,  'APAC'),
  ('Japón',          'JP', '81', 10, 'APAC');

DROP TABLE IF EXISTS ref_ubicacion_cliente;
CREATE TABLE ref_ubicacion_cliente (
  ciudad_origen  VARCHAR(50)  NOT NULL,
  region_origen  VARCHAR(50)  NOT NULL,        -- '' cuando el origen es NULL
  ciudad         VARCHAR(50)  NOT NULL,        -- ciudad estandarizada
  region         VARCHAR(50)  NOT NULL,        -- región administrativa (estado / comunidad)
  PRIMARY KEY (ciudad_origen, region_origen)
) COMMENT = 'Corrección de ciudad y región de clientes';

INSERT INTO ref_ubicacion_cliente VALUES
  ('San Francisco',            '',                    'San Francisco',              'California'),
  ('Miami',                    'Miami',               'Miami',                      'Florida'),
  ('Miami',                    '',                    'Miami',                      'Florida'),
  ('New York',                 '',                    'Nueva York',                 'Nueva York'),
  ('Fuenlabrada',              'Madrid',              'Fuenlabrada',                'Comunidad de Madrid'),
  ('Madrid',                   'Madrid',              'Madrid',                     'Comunidad de Madrid'),
  ('Madrid',                   'Fuenlabrada',         'Fuenlabrada',                'Comunidad de Madrid'),
  ('San Lorenzo del Escorial', 'Madrid',              'San Lorenzo de El Escorial', 'Comunidad de Madrid'),
  ('Humanes',                  'Madrid',              'Humanes de Madrid',          'Comunidad de Madrid'),
  ('Getafe',                   'Madrid',              'Getafe',                     'Comunidad de Madrid'),
  ('Montornes del valles',     'Barcelona',           'Montornès del Vallès',       'Cataluña'),
  ('Barcelona',                'Cataluña',            'Barcelona',                  'Cataluña'),
  ('Santa cruz de Tenerife',   'Islas Canarias',      'Santa Cruz de Tenerife',     'Islas Canarias'),
  ('Canarias',                 'Canarias',            'No especificada',            'Islas Canarias'),
  ('Sotogrande',               'Cadiz',               'Sotogrande',                 'Andalucía'),
  ('Paris',                    '',                    'París',                      'Isla de Francia'),
  ('London',                   'London',              'Londres',                    'Inglaterra'),
  ('Sydney',                   'Nueva Gales del Sur', 'Sídney',                     'Nueva Gales del Sur');

DROP TABLE IF EXISTS ref_oficina;
CREATE TABLE ref_oficina (
  codigo_oficina  VARCHAR(10)  NOT NULL,
  ciudad          VARCHAR(30)  NOT NULL,
  region          VARCHAR(50)  NOT NULL,
  PRIMARY KEY (codigo_oficina)
) COMMENT = 'Ciudad y región administrativa estandarizada de cada oficina';

INSERT INTO ref_oficina VALUES
  ('BCN-ES',  'Barcelona',            'Cataluña'),
  ('BOS-USA', 'Boston',               'Massachusetts'),
  ('LON-UK',  'Londres',              'Inglaterra'),
  ('MAD-ES',  'Madrid',               'Comunidad de Madrid'),
  ('PAR-FR',  'París',                'Isla de Francia'),
  ('SFC-USA', 'San Francisco',        'California'),
  ('SYD-AU',  'Sídney',               'Nueva Gales del Sur'),
  ('TAL-ES',  'Talavera de la Reina', 'Castilla-La Mancha'),
  ('TOK-JP',  'Tokio',                'Tokio');

DROP TABLE IF EXISTS ref_categoria;
CREATE TABLE ref_categoria (
  nombre_origen  VARCHAR(50)  NOT NULL,
  nombre         VARCHAR(50)  NOT NULL,
  PRIMARY KEY (nombre_origen)
) COMMENT = 'Ortografía estandarizada de las categorías';

INSERT INTO ref_categoria VALUES
  ('Herbaceas',    'Herbáceas'),
  ('Herramientas', 'Herramientas'),
  ('Aromaticas',   'Aromáticas'),
  ('Frutales',     'Frutales'),
  ('Ornamentales', 'Ornamentales');

DROP TABLE IF EXISTS ref_codificacion;
CREATE TABLE ref_codificacion (
  id_regla        TINYINT      NOT NULL AUTO_INCREMENT,
  texto_erroneo   VARCHAR(10)  NOT NULL,       -- carácter UTF-8 leído como Latin-1
  texto_correcto  VARCHAR(5)   NOT NULL,
  PRIMARY KEY (id_regla)
) COMMENT = 'Corrección de caracteres mal codificados (mojibake)';

INSERT INTO ref_codificacion (texto_erroneo, texto_correcto) VALUES
  ('Âª', 'ª'), ('Ã“', 'Ó'), ('Ã§', 'ç'), ('Ã¡', 'á'), ('Ã©', 'é'),
  ('Ã³', 'ó'), ('Ãº', 'ú'), ('Ã±', 'ñ'), ('Ã‘', 'Ñ');

-- Verificación
SELECT table_name AS tabla, table_rows AS filas_aprox, table_comment AS descripcion
FROM information_schema.tables
WHERE table_schema = 'staging'
  AND (table_name LIKE 'etl\_%' OR table_name LIKE 'ref\_%')
ORDER BY table_name;


-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Script 02: Extracción de la base de datos origen (jardineria) hacia
--            la base de datos staging
-- Base de datos: staging
-- Se crean dos procedimientos:
--  * sp_etl_registrar : escribe una fila en la bitácora del ETL.
--  * sp_etl_extraer   : vacía y vuelve a cargar las tablas stg_ desde el
--    origen (carga completa), marca los problemas de calidad y verifica
--    la integridad de lo extraído (conteos, totales y huérfanos). Si
--    alguna verificación falla, deshace todo con ROLLBACK.
-- Las reglas de extracción son las mismas definidas en la EA2.
-- =====================================================================

USE staging;

DROP PROCEDURE IF EXISTS sp_etl_registrar;
DROP PROCEDURE IF EXISTS sp_etl_extraer;

DELIMITER $$

-- ---------------------------------------------------------------------
-- Procedimiento auxiliar: registro en la bitácora
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_etl_registrar(
  IN p_id_ejecucion INT, IN p_etapa VARCHAR(20), IN p_objeto VARCHAR(60),
  IN p_leidas INT, IN p_escritas INT, IN p_rechazadas INT,
  IN p_estado VARCHAR(10), IN p_mensaje VARCHAR(500))
SQL SECURITY INVOKER
BEGIN
  INSERT INTO etl_bitacora (id_ejecucion, etapa, objeto, filas_leidas, filas_escritas,
                            filas_rechazadas, estado, mensaje)
  VALUES (p_id_ejecucion, p_etapa, p_objeto, p_leidas, p_escritas,
          p_rechazadas, p_estado, p_mensaje);
END$$

-- ---------------------------------------------------------------------
-- Procedimiento de extracción: jardineria -> staging
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_etl_extraer(IN p_id_ejecucion INT)
SQL SECURITY INVOKER
BEGIN
  DECLARE v_filas   INT;
  DECLARE v_errores INT;
  DECLARE v_mensaje VARCHAR(500);

  -- Ante cualquier error: deshacer, registrar y propagar el error
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_mensaje = MESSAGE_TEXT;
    ROLLBACK;
    CALL sp_etl_registrar(p_id_ejecucion, 'EXTRACCION', 'staging', 0, 0, 0, 'ERROR', v_mensaje);
    RESIGNAL;
  END;

  START TRANSACTION;

  -- 1. Limpieza de las tablas de datos (DELETE para poder hacer ROLLBACK)
  DELETE FROM stg_detalle_pedido;
  DELETE FROM stg_pedido;
  DELETE FROM stg_pago;
  DELETE FROM stg_cliente;
  DELETE FROM stg_producto;
  DELETE FROM stg_categoria_producto;
  DELETE FROM stg_empleado;
  DELETE FROM stg_oficina;
  DELETE FROM stg_hallazgo_calidad;

  -- 2. stg_oficina (país estandarizado en español)
  INSERT INTO stg_oficina (id_oficina, codigo_oficina, ciudad, pais, pais_origen,
                           region, codigo_postal, telefono)
  SELECT ID_oficina, TRIM(Descripcion), TRIM(ciudad),
         CASE TRIM(pais) WHEN 'EEUU' THEN 'Estados Unidos'
                         WHEN 'Inglaterra' THEN 'Reino Unido'
                         ELSE TRIM(pais) END,
         pais, NULLIF(TRIM(region), ''), TRIM(codigo_postal), TRIM(telefono)
  FROM jardineria.oficina;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'EXTRACCION', 'stg_oficina',
       (SELECT COUNT(*) FROM jardineria.oficina), v_filas, 0, 'OK', NULL);

  -- 3. stg_empleado (apellido2 vacío -> NULL, email en minúscula)
  INSERT INTO stg_empleado (id_empleado, nombre, apellido1, apellido2, nombre_completo,
                            email, puesto, id_oficina, id_jefe)
  SELECT ID_empleado, TRIM(nombre), TRIM(apellido1), NULLIF(TRIM(apellido2), ''),
         CONCAT_WS(' ', TRIM(nombre), TRIM(apellido1), NULLIF(TRIM(apellido2), '')),
         LOWER(TRIM(email)), TRIM(puesto), ID_oficina, ID_jefe
  FROM jardineria.empleado;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'EXTRACCION', 'stg_empleado',
       (SELECT COUNT(*) FROM jardineria.empleado), v_filas, 0, 'OK', NULL);

  -- 4. stg_categoria_producto
  INSERT INTO stg_categoria_producto (id_categoria, nombre_categoria, descripcion_categoria)
  SELECT Id_Categoria, TRIM(Desc_Categoria), LEFT(NULLIF(TRIM(descripcion_texto), ''), 255)
  FROM jardineria.Categoria_producto;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'EXTRACCION', 'stg_categoria_producto',
       (SELECT COUNT(*) FROM jardineria.Categoria_producto), v_filas, 0, 'OK', NULL);

  -- 5. stg_producto (TRIM al nombre, dimensiones vacías -> NULL)
  INSERT INTO stg_producto (id_producto, codigo_producto, nombre_producto, id_categoria,
                            proveedor, dimensiones, cantidad_en_stock, precio_venta,
                            precio_proveedor)
  SELECT ID_producto, TRIM(CodigoProducto), TRIM(nombre), Categoria,
         NULLIF(TRIM(proveedor), ''), NULLIF(TRIM(dimensiones), ''),
         cantidad_en_stock, precio_venta, precio_proveedor
  FROM jardineria.producto;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'EXTRACCION', 'stg_producto',
       (SELECT COUNT(*) FROM jardineria.producto), v_filas, 0, 'OK', NULL);

  -- 6. stg_cliente (país estandarizado y marca de posible duplicado)
  INSERT INTO stg_cliente (id_cliente, nombre_cliente, nombre_contacto, telefono, ciudad,
                           region, pais, pais_origen, codigo_postal,
                           id_empleado_rep_ventas, limite_credito, posible_duplicado)
  SELECT c.ID_cliente, TRIM(c.nombre_cliente),
         NULLIF(TRIM(CONCAT_WS(' ', TRIM(c.nombre_contacto), TRIM(c.apellido_contacto))), ''),
         TRIM(c.telefono), TRIM(c.ciudad), NULLIF(TRIM(c.region), ''),
         CASE TRIM(c.pais) WHEN 'Spain' THEN 'España'
                           WHEN 'USA' THEN 'Estados Unidos'
                           WHEN 'United Kingdom' THEN 'Reino Unido'
                           WHEN 'France' THEN 'Francia'
                           ELSE TRIM(c.pais) END,
         c.pais, TRIM(c.codigo_postal), c.ID_empleado_rep_ventas, c.limite_credito,
         EXISTS (SELECT 1 FROM jardineria.cliente o
                 WHERE o.nombre_cliente = c.nombre_cliente
                   AND o.telefono       = c.telefono
                   AND o.ciudad         = c.ciudad
                   AND o.ID_cliente     < c.ID_cliente)
  FROM jardineria.cliente c;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'EXTRACCION', 'stg_cliente',
       (SELECT COUNT(*) FROM jardineria.cliente), v_filas, 0, 'OK', NULL);

  -- 7. stg_pedido (marca de inconsistencias de fechas)
  INSERT INTO stg_pedido (id_pedido, fecha_pedido, fecha_esperada, fecha_entrega, estado,
                          id_cliente, inconsistencia_fechas, observacion_calidad)
  SELECT ID_pedido, fecha_pedido, fecha_esperada, fecha_entrega, TRIM(estado), ID_cliente,
         (fecha_esperada < fecha_pedido
          OR COALESCE(fecha_entrega < fecha_pedido, FALSE)
          OR (estado = 'Entregado' AND fecha_entrega IS NULL)),
         CASE
           WHEN fecha_esperada < fecha_pedido THEN 'Fecha esperada anterior a la fecha del pedido'
           WHEN fecha_entrega  < fecha_pedido THEN 'Fecha de entrega anterior a la fecha del pedido'
           WHEN estado = 'Entregado' AND fecha_entrega IS NULL THEN 'Pedido entregado sin fecha de entrega'
         END
  FROM jardineria.pedido;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'EXTRACCION', 'stg_pedido',
       (SELECT COUNT(*) FROM jardineria.pedido), v_filas, 0, 'OK', NULL);

  -- 8. stg_detalle_pedido (importe calculado y marca de línea duplicada)
  INSERT INTO stg_detalle_pedido (id_detalle_pedido, id_pedido, id_producto, numero_linea,
                                  cantidad, precio_unidad, importe, es_duplicado)
  SELECT ID_detalle_pedido, ID_pedido, ID_producto, numero_linea, cantidad, precio_unidad,
         cantidad * precio_unidad,
         ROW_NUMBER() OVER (PARTITION BY ID_pedido, ID_producto, cantidad, precio_unidad, numero_linea
                            ORDER BY ID_detalle_pedido) > 1
  FROM jardineria.detalle_pedido;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'EXTRACCION', 'stg_detalle_pedido',
       (SELECT COUNT(*) FROM jardineria.detalle_pedido), v_filas, 0, 'OK', NULL);

  -- 9. stg_pago
  INSERT INTO stg_pago (id_pago, id_cliente, forma_pago, id_transaccion, fecha_pago, total)
  SELECT ID_pago, ID_cliente, TRIM(forma_pago), TRIM(id_transaccion), fecha_pago, total
  FROM jardineria.pago;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'EXTRACCION', 'stg_pago',
       (SELECT COUNT(*) FROM jardineria.pago), v_filas, 0, 'OK', NULL);

  -- 10. Hallazgos de calidad detectados en la extracción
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
  SELECT 'stg_oficina', id_oficina, 'Estandarización de país', CONCAT(pais_origen, ' -> ', pais)
  FROM stg_oficina WHERE pais <> pais_origen
  UNION ALL
  SELECT 'stg_cliente', id_cliente, 'Estandarización de país', CONCAT(pais_origen, ' -> ', pais)
  FROM stg_cliente WHERE pais <> pais_origen;
  SET v_filas = ROW_COUNT();
  CALL sp_etl_registrar(p_id_ejecucion, 'EXTRACCION', 'stg_hallazgo_calidad',
       v_filas, v_filas, 0, 'OK', 'Problemas de calidad marcados para la transformación');

  -- 11. Verificación de integridad y consistencia de lo extraído
  --     a) conteos origen = staging; b) totales de control iguales;
  --     c) ningún registro huérfano entre las tablas stg_.
  SELECT ((SELECT COUNT(*) FROM jardineria.oficina)            <> (SELECT COUNT(*) FROM stg_oficina))
       + ((SELECT COUNT(*) FROM jardineria.empleado)           <> (SELECT COUNT(*) FROM stg_empleado))
       + ((SELECT COUNT(*) FROM jardineria.Categoria_producto) <> (SELECT COUNT(*) FROM stg_categoria_producto))
       + ((SELECT COUNT(*) FROM jardineria.producto)           <> (SELECT COUNT(*) FROM stg_producto))
       + ((SELECT COUNT(*) FROM jardineria.cliente)            <> (SELECT COUNT(*) FROM stg_cliente))
       + ((SELECT COUNT(*) FROM jardineria.pedido)             <> (SELECT COUNT(*) FROM stg_pedido))
       + ((SELECT COUNT(*) FROM jardineria.detalle_pedido)     <> (SELECT COUNT(*) FROM stg_detalle_pedido))
       + ((SELECT COUNT(*) FROM jardineria.pago)               <> (SELECT COUNT(*) FROM stg_pago))
       + ((SELECT SUM(cantidad * precio_unidad) FROM jardineria.detalle_pedido)
           <> (SELECT SUM(importe) FROM stg_detalle_pedido))
       + ((SELECT SUM(total) FROM jardineria.pago) <> (SELECT SUM(total) FROM stg_pago))
       + (SELECT COUNT(*) FROM stg_detalle_pedido d
           LEFT JOIN stg_pedido p ON p.id_pedido = d.id_pedido WHERE p.id_pedido IS NULL)
       + (SELECT COUNT(*) FROM stg_detalle_pedido d
           LEFT JOIN stg_producto p ON p.id_producto = d.id_producto WHERE p.id_producto IS NULL)
       + (SELECT COUNT(*) FROM stg_pedido p
           LEFT JOIN stg_cliente c ON c.id_cliente = p.id_cliente WHERE c.id_cliente IS NULL)
       + (SELECT COUNT(*) FROM stg_cliente c
           LEFT JOIN stg_empleado e ON e.id_empleado = c.id_empleado_rep_ventas WHERE e.id_empleado IS NULL)
       + (SELECT COUNT(*) FROM stg_empleado e
           LEFT JOIN stg_oficina o ON o.id_oficina = e.id_oficina WHERE o.id_oficina IS NULL)
       + (SELECT COUNT(*) FROM stg_producto p
           LEFT JOIN stg_categoria_producto c ON c.id_categoria = p.id_categoria WHERE c.id_categoria IS NULL)
  INTO v_errores;

  IF v_errores > 0 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'La extracción no superó la verificación de integridad';
  END IF;

  -- 12. Bitácora de la EA2 (se mantiene para continuidad)
  INSERT INTO stg_control_carga (tabla_origen, tabla_destino, registros_origen,
                                 registros_destino, estado, usuario)
  SELECT b.objeto_origen, b.objeto, b.filas_leidas, b.filas_escritas,
         IF(b.filas_leidas = b.filas_escritas, 'OK', 'ERROR'), CURRENT_USER()
  FROM (SELECT REPLACE(objeto, 'stg_', '') AS objeto_origen, objeto, filas_leidas, filas_escritas
        FROM etl_bitacora
        WHERE id_ejecucion = p_id_ejecucion AND etapa = 'EXTRACCION'
          AND objeto <> 'stg_hallazgo_calidad') AS b;

  CALL sp_etl_registrar(p_id_ejecucion, 'EXTRACCION', 'verificacion_integridad', 16, 16, 0, 'OK',
       'Conteos, totales de control y huérfanos verificados sin diferencias');

  COMMIT;
END$$

DELIMITER ;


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


-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Script 05: Carga del data mart final y orquestación del proceso ETL
-- Base de datos de los procedimientos: staging (área de trabajo del ETL)
-- Destino: dm_jardineria
-- Procedimientos:
--  * sp_etl_cargar_dm : carga las dimensiones con UPSERT (SCD tipo 1:
--    inserta las nuevas y actualiza las existentes sin cambiar su clave
--    subrogada) y recarga la tabla de hechos buscando las claves
--    subrogadas de cada dimensión.
--  * sp_etl_validar   : ejecuta 14 pruebas de calidad sobre el data mart
--    y guarda el resultado en etl_validacion.
--  * sp_etl_ejecutar  : orquestador. Abre una ejecución y llama, en
--    orden, a extracción -> transformación -> carga -> validación.
-- =====================================================================

USE staging;

DROP PROCEDURE IF EXISTS sp_etl_cargar_dm;
DROP PROCEDURE IF EXISTS sp_etl_validar;
DROP PROCEDURE IF EXISTS sp_etl_ejecutar;

DELIMITER $$

-- ---------------------------------------------------------------------
-- 1. Carga: staging (tr_) -> dm_jardineria
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_etl_cargar_dm(IN p_id_ejecucion INT)
SQL SECURITY INVOKER
BEGIN
  DECLARE v_antes    INT;
  DECLARE v_leidas   INT;
  DECLARE v_filas    INT;
  DECLARE v_mensaje  VARCHAR(500);

  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_mensaje = MESSAGE_TEXT;
    ROLLBACK;
    CALL sp_etl_registrar(p_id_ejecucion, 'CARGA', 'dm_jardineria', 0, 0, 0, 'ERROR', v_mensaje);
    RESIGNAL;
  END;

  START TRANSACTION;

  -- 1.1 dim_tiempo
  SET v_antes = (SELECT COUNT(*) FROM dm_jardineria.dim_tiempo);
  INSERT INTO dm_jardineria.dim_tiempo
        (id_tiempo, fecha, anio, semestre, trimestre, nombre_trimestre, mes, nombre_mes,
         anio_mes, dia, dia_semana, nombre_dia, es_fin_semana)
  SELECT t.id_tiempo, t.fecha, t.anio, t.semestre, t.trimestre, t.nombre_trimestre, t.mes,
         t.nombre_mes, t.anio_mes, t.dia, t.dia_semana, t.nombre_dia, t.es_fin_semana
  FROM tr_dim_tiempo t
  ON DUPLICATE KEY UPDATE nombre_mes = t.nombre_mes, nombre_dia = t.nombre_dia,
                          nombre_trimestre = t.nombre_trimestre, anio_mes = t.anio_mes;
  SET v_leidas = (SELECT COUNT(*) FROM tr_dim_tiempo);
  SET v_filas  = (SELECT COUNT(*) FROM dm_jardineria.dim_tiempo) - v_antes;
  CALL sp_etl_registrar(p_id_ejecucion, 'CARGA', 'dim_tiempo', v_leidas, v_leidas, 0, 'OK',
       CONCAT(v_filas, ' nuevas, ', v_leidas - v_filas, ' actualizadas'));

  -- 1.2 dim_producto
  SET v_antes = (SELECT COUNT(*) FROM dm_jardineria.dim_producto);
  INSERT INTO dm_jardineria.dim_producto
        (id_producto_origen, codigo_producto, nombre_producto, id_categoria_origen,
         nombre_categoria, descripcion_categoria, proveedor, dimensiones, precio_venta_lista,
         precio_proveedor, margen_unitario, margen_porcentaje, rango_precio, id_ejecucion)
  SELECT t.id_producto_origen, t.codigo_producto, t.nombre_producto, t.id_categoria_origen,
         t.nombre_categoria, t.descripcion_categoria, t.proveedor, t.dimensiones,
         t.precio_venta_lista, t.precio_proveedor, t.margen_unitario, t.margen_porcentaje,
         t.rango_precio, p_id_ejecucion
  FROM tr_dim_producto t
  ON DUPLICATE KEY UPDATE
         codigo_producto = t.codigo_producto, nombre_producto = t.nombre_producto,
         id_categoria_origen = t.id_categoria_origen, nombre_categoria = t.nombre_categoria,
         descripcion_categoria = t.descripcion_categoria, proveedor = t.proveedor,
         dimensiones = t.dimensiones, precio_venta_lista = t.precio_venta_lista,
         precio_proveedor = t.precio_proveedor, margen_unitario = t.margen_unitario,
         margen_porcentaje = t.margen_porcentaje, rango_precio = t.rango_precio,
         fecha_carga = CURRENT_TIMESTAMP, id_ejecucion = p_id_ejecucion;
  SET v_leidas = (SELECT COUNT(*) FROM tr_dim_producto);
  SET v_filas  = (SELECT COUNT(*) FROM dm_jardineria.dim_producto) - v_antes;
  CALL sp_etl_registrar(p_id_ejecucion, 'CARGA', 'dim_producto', v_leidas, v_leidas, 0, 'OK',
       CONCAT(v_filas, ' nuevas, ', v_leidas - v_filas, ' actualizadas'));

  -- 1.3 dim_cliente
  SET v_antes = (SELECT COUNT(*) FROM dm_jardineria.dim_cliente);
  INSERT INTO dm_jardineria.dim_cliente
        (id_cliente_origen, nombre_cliente, nombre_contacto, telefono, telefono_valido, ciudad,
         region, pais, codigo_iso_pais, zona_comercial, mercado, codigo_postal, limite_credito,
         segmento_credito, posible_duplicado, id_cliente_consolidado_origen, id_ejecucion)
  SELECT t.id_cliente_origen, t.nombre_cliente, t.nombre_contacto, t.telefono, t.telefono_valido,
         t.ciudad, t.region, t.pais, t.codigo_iso_pais, t.zona_comercial, t.mercado,
         t.codigo_postal, t.limite_credito, t.segmento_credito, t.posible_duplicado,
         t.id_cliente_consolidado_origen, p_id_ejecucion
  FROM tr_dim_cliente t
  ON DUPLICATE KEY UPDATE
         nombre_cliente = t.nombre_cliente, nombre_contacto = t.nombre_contacto,
         telefono = t.telefono, telefono_valido = t.telefono_valido, ciudad = t.ciudad,
         region = t.region, pais = t.pais, codigo_iso_pais = t.codigo_iso_pais,
         zona_comercial = t.zona_comercial, mercado = t.mercado, codigo_postal = t.codigo_postal,
         limite_credito = t.limite_credito, segmento_credito = t.segmento_credito,
         posible_duplicado = t.posible_duplicado,
         id_cliente_consolidado_origen = t.id_cliente_consolidado_origen,
         fecha_carga = CURRENT_TIMESTAMP, id_ejecucion = p_id_ejecucion;
  SET v_leidas = (SELECT COUNT(*) FROM tr_dim_cliente);
  SET v_filas  = (SELECT COUNT(*) FROM dm_jardineria.dim_cliente) - v_antes;
  CALL sp_etl_registrar(p_id_ejecucion, 'CARGA', 'dim_cliente', v_leidas, v_leidas, 0, 'OK',
       CONCAT(v_filas, ' nuevas, ', v_leidas - v_filas, ' actualizadas'));

  -- 1.4 dim_empleado
  SET v_antes = (SELECT COUNT(*) FROM dm_jardineria.dim_empleado);
  INSERT INTO dm_jardineria.dim_empleado
        (id_empleado_origen, nombre_completo, puesto, email, nombre_jefe, codigo_oficina,
         nivel_jerarquico, es_representante_ventas, id_ejecucion)
  SELECT t.id_empleado_origen, t.nombre_completo, t.puesto, t.email, t.nombre_jefe,
         t.codigo_oficina, t.nivel_jerarquico, t.es_representante_ventas, p_id_ejecucion
  FROM tr_dim_empleado t
  ON DUPLICATE KEY UPDATE
         nombre_completo = t.nombre_completo, puesto = t.puesto, email = t.email,
         nombre_jefe = t.nombre_jefe, codigo_oficina = t.codigo_oficina,
         nivel_jerarquico = t.nivel_jerarquico, es_representante_ventas = t.es_representante_ventas,
         fecha_carga = CURRENT_TIMESTAMP, id_ejecucion = p_id_ejecucion;
  SET v_leidas = (SELECT COUNT(*) FROM tr_dim_empleado);
  SET v_filas  = (SELECT COUNT(*) FROM dm_jardineria.dim_empleado) - v_antes;
  CALL sp_etl_registrar(p_id_ejecucion, 'CARGA', 'dim_empleado', v_leidas, v_leidas, 0, 'OK',
       CONCAT(v_filas, ' nuevas, ', v_leidas - v_filas, ' actualizadas'));

  -- 1.5 dim_oficina
  SET v_antes = (SELECT COUNT(*) FROM dm_jardineria.dim_oficina);
  INSERT INTO dm_jardineria.dim_oficina
        (id_oficina_origen, codigo_oficina, ciudad, pais, region, zona_comercial,
         codigo_postal, telefono, id_ejecucion)
  SELECT t.id_oficina_origen, t.codigo_oficina, t.ciudad, t.pais, t.region, t.zona_comercial,
         t.codigo_postal, t.telefono, p_id_ejecucion
  FROM tr_dim_oficina t
  ON DUPLICATE KEY UPDATE
         codigo_oficina = t.codigo_oficina, ciudad = t.ciudad, pais = t.pais, region = t.region,
         zona_comercial = t.zona_comercial, codigo_postal = t.codigo_postal,
         telefono = t.telefono, fecha_carga = CURRENT_TIMESTAMP, id_ejecucion = p_id_ejecucion;
  SET v_leidas = (SELECT COUNT(*) FROM tr_dim_oficina);
  SET v_filas  = (SELECT COUNT(*) FROM dm_jardineria.dim_oficina) - v_antes;
  CALL sp_etl_registrar(p_id_ejecucion, 'CARGA', 'dim_oficina', v_leidas, v_leidas, 0, 'OK',
       CONCAT(v_filas, ' nuevas, ', v_leidas - v_filas, ' actualizadas'));

  -- 1.6 dim_estado_pedido
  SET v_antes = (SELECT COUNT(*) FROM dm_jardineria.dim_estado_pedido);
  INSERT INTO dm_jardineria.dim_estado_pedido (estado, es_venta_efectiva, descripcion, id_ejecucion)
  SELECT t.estado, t.es_venta_efectiva, t.descripcion, p_id_ejecucion
  FROM tr_dim_estado_pedido t
  ON DUPLICATE KEY UPDATE
         es_venta_efectiva = t.es_venta_efectiva, descripcion = t.descripcion,
         fecha_carga = CURRENT_TIMESTAMP, id_ejecucion = p_id_ejecucion;
  SET v_leidas = (SELECT COUNT(*) FROM tr_dim_estado_pedido);
  SET v_filas  = (SELECT COUNT(*) FROM dm_jardineria.dim_estado_pedido) - v_antes;
  CALL sp_etl_registrar(p_id_ejecucion, 'CARGA', 'dim_estado_pedido', v_leidas, v_leidas, 0, 'OK',
       CONCAT(v_filas, ' nuevas, ', v_leidas - v_filas, ' actualizadas'));

  -- 1.7 hechos_ventas: recarga completa con búsqueda de claves subrogadas.
  --     Las filas sin clave en alguna dimensión se envían a etl_rechazo.
  DELETE FROM dm_jardineria.hechos_ventas;

  INSERT INTO etl_rechazo (id_ejecucion, tabla_origen, id_registro, motivo)
  SELECT p_id_ejecucion, 'tr_hechos_ventas', h.id_detalle_pedido_origen,
         'Sin clave subrogada en alguna dimensión del data mart'
  FROM tr_hechos_ventas h
  LEFT JOIN dm_jardineria.dim_tiempo        t   ON t.fecha               = h.fecha_pedido
  LEFT JOIN dm_jardineria.dim_producto      dp  ON dp.id_producto_origen = h.id_producto_origen
  LEFT JOIN dm_jardineria.dim_cliente       dc  ON dc.id_cliente_origen  = h.id_cliente_origen
  LEFT JOIN dm_jardineria.dim_empleado      de  ON de.id_empleado_origen = h.id_empleado_origen
  LEFT JOIN dm_jardineria.dim_oficina       dof ON dof.id_oficina_origen = h.id_oficina_origen
  LEFT JOIN dm_jardineria.dim_estado_pedido des ON des.estado            = h.estado
  WHERE t.id_tiempo IS NULL OR dp.id_producto IS NULL OR dc.id_cliente IS NULL
     OR de.id_empleado IS NULL OR dof.id_oficina IS NULL OR des.id_estado IS NULL;

  INSERT INTO dm_jardineria.hechos_ventas
        (id_tiempo, id_producto, id_cliente, id_empleado, id_oficina, id_estado, id_pedido,
         id_detalle_pedido_origen, cantidad, precio_unitario, precio_lista, importe_venta,
         descuento, costo_total, margen_bruto, dias_entrega, entregado_a_tiempo,
         pedido_con_inconsistencia, id_ejecucion)
  SELECT t.id_tiempo, dp.id_producto, dc.id_cliente, de.id_empleado, dof.id_oficina,
         des.id_estado, h.id_pedido, h.id_detalle_pedido_origen, h.cantidad,
         h.precio_unitario, h.precio_lista, h.importe_venta, h.descuento, h.costo_total,
         h.margen_bruto, h.dias_entrega, h.entregado_a_tiempo, h.pedido_con_inconsistencia,
         p_id_ejecucion
  FROM tr_hechos_ventas h
  JOIN dm_jardineria.dim_tiempo        t   ON t.fecha               = h.fecha_pedido
  JOIN dm_jardineria.dim_producto      dp  ON dp.id_producto_origen = h.id_producto_origen
  JOIN dm_jardineria.dim_cliente       dc  ON dc.id_cliente_origen  = h.id_cliente_origen
  JOIN dm_jardineria.dim_empleado      de  ON de.id_empleado_origen = h.id_empleado_origen
  JOIN dm_jardineria.dim_oficina       dof ON dof.id_oficina_origen = h.id_oficina_origen
  JOIN dm_jardineria.dim_estado_pedido des ON des.estado            = h.estado
  ORDER BY h.id_detalle_pedido_origen;
  SET v_filas  = ROW_COUNT();
  SET v_leidas = (SELECT COUNT(*) FROM tr_hechos_ventas);
  CALL sp_etl_registrar(p_id_ejecucion, 'CARGA', 'hechos_ventas', v_leidas, v_filas,
       v_leidas - v_filas, 'OK', 'Recarga completa con claves subrogadas');

  COMMIT;
END$$

-- ---------------------------------------------------------------------
-- 2. Validación posterior a la carga
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_etl_validar(IN p_id_ejecucion INT)
SQL SECURITY INVOKER
BEGIN
  DECLARE v_fallas INT;

  INSERT INTO etl_validacion (id_ejecucion, prueba, esperado, obtenido, resultado)
  SELECT p_id_ejecucion, v.prueba, v.esperado, v.obtenido,
         IF(v.esperado = v.obtenido, 'OK', 'FALLA')
  FROM (
    SELECT 1 AS orden, 'Líneas válidas staging = filas de hechos' AS prueba,
           (SELECT COUNT(*) FROM stg_detalle_pedido WHERE NOT es_duplicado) AS esperado,
           (SELECT COUNT(*) FROM dm_jardineria.hechos_ventas) AS obtenido
    UNION ALL SELECT 2, 'Líneas origen - rechazadas = filas de hechos',
           (SELECT COUNT(*) FROM jardineria.detalle_pedido)
             - (SELECT COUNT(*) FROM etl_rechazo WHERE id_ejecucion = p_id_ejecucion),
           (SELECT COUNT(*) FROM dm_jardineria.hechos_ventas)
    UNION ALL SELECT 3, 'Unidades vendidas (staging vs. data mart)',
           (SELECT SUM(cantidad) FROM stg_detalle_pedido WHERE NOT es_duplicado),
           (SELECT SUM(cantidad) FROM dm_jardineria.hechos_ventas)
    UNION ALL SELECT 4, 'Importe de ventas (staging vs. data mart)',
           (SELECT SUM(importe) FROM stg_detalle_pedido WHERE NOT es_duplicado),
           (SELECT SUM(importe_venta) FROM dm_jardineria.hechos_ventas)
    UNION ALL SELECT 5, 'Importe origen - importe rechazado = data mart',
           (SELECT SUM(cantidad * precio_unidad) FROM jardineria.detalle_pedido)
             - (SELECT COALESCE(SUM(importe), 0) FROM stg_detalle_pedido WHERE es_duplicado),
           (SELECT SUM(importe_venta) FROM dm_jardineria.hechos_ventas)
    UNION ALL SELECT 6, 'Productos (staging vs. dim_producto)',
           (SELECT COUNT(*) FROM stg_producto), (SELECT COUNT(*) FROM dm_jardineria.dim_producto)
    UNION ALL SELECT 7, 'Clientes (staging vs. dim_cliente)',
           (SELECT COUNT(*) FROM stg_cliente), (SELECT COUNT(*) FROM dm_jardineria.dim_cliente)
    UNION ALL SELECT 8, 'Empleados (staging vs. dim_empleado)',
           (SELECT COUNT(*) FROM stg_empleado), (SELECT COUNT(*) FROM dm_jardineria.dim_empleado)
    UNION ALL SELECT 9, 'Oficinas (staging vs. dim_oficina)',
           (SELECT COUNT(*) FROM stg_oficina), (SELECT COUNT(*) FROM dm_jardineria.dim_oficina)
    UNION ALL SELECT 10, 'Estados (staging vs. dim_estado_pedido)',
           (SELECT COUNT(DISTINCT estado) FROM stg_pedido),
           (SELECT COUNT(*) FROM dm_jardineria.dim_estado_pedido)
    UNION ALL SELECT 11, 'Días del calendario (años completos)',
           (SELECT DATEDIFF(MAKEDATE(YEAR(MAX(fecha_pedido)) + 1, 1),
                            MAKEDATE(YEAR(MIN(fecha_pedido)), 1)) FROM stg_pedido),
           (SELECT COUNT(*) FROM dm_jardineria.dim_tiempo)
    UNION ALL SELECT 12, 'Hechos sin dimensión asociada (huérfanos)', 0,
           (SELECT COUNT(*) FROM dm_jardineria.hechos_ventas h
             LEFT JOIN dm_jardineria.dim_tiempo   t ON t.id_tiempo   = h.id_tiempo
             LEFT JOIN dm_jardineria.dim_producto p ON p.id_producto = h.id_producto
             LEFT JOIN dm_jardineria.dim_cliente  c ON c.id_cliente  = h.id_cliente
             LEFT JOIN dm_jardineria.dim_empleado e ON e.id_empleado = h.id_empleado
             LEFT JOIN dm_jardineria.dim_oficina  o ON o.id_oficina  = h.id_oficina
             WHERE t.id_tiempo IS NULL OR p.id_producto IS NULL OR c.id_cliente IS NULL
                OR e.id_empleado IS NULL OR o.id_oficina IS NULL)
    UNION ALL SELECT 13, 'Diferencia importe - costo - margen', 0,
           (SELECT COALESCE(SUM(importe_venta - costo_total - margen_bruto), 0)
              FROM dm_jardineria.hechos_ventas)
    UNION ALL SELECT 14, 'Líneas duplicadas en hechos', 0,
           (SELECT COUNT(*) - COUNT(DISTINCT id_pedido, id_producto, cantidad, precio_unitario)
              FROM dm_jardineria.hechos_ventas)
  ) AS v
  ORDER BY v.orden;

  SET v_fallas = (SELECT COUNT(*) FROM etl_validacion
                  WHERE id_ejecucion = p_id_ejecucion AND resultado = 'FALLA');
  CALL sp_etl_registrar(p_id_ejecucion, 'VALIDACION', 'etl_validacion', 14, 14 - v_fallas,
       v_fallas, IF(v_fallas = 0, 'OK', 'ERROR'), CONCAT(14 - v_fallas, ' de 14 pruebas superadas'));
END$$

-- ---------------------------------------------------------------------
-- 3. Orquestador del proceso ETL completo
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_etl_ejecutar()
SQL SECURITY INVOKER
BEGIN
  DECLARE v_id       INT;
  DECLARE v_fallas   INT;
  DECLARE v_mensaje  VARCHAR(500);

  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_mensaje = MESSAGE_TEXT;
    UPDATE etl_ejecucion
       SET estado = 'ERROR', fecha_fin = NOW(), mensaje = v_mensaje
     WHERE id_ejecucion = v_id;
    RESIGNAL;
  END;

  INSERT INTO etl_ejecucion (usuario) VALUES (CURRENT_USER());
  SET v_id = LAST_INSERT_ID();

  CALL sp_etl_extraer(v_id);       -- 1. Extracción  jardineria -> staging (stg_)
  CALL sp_etl_transformar(v_id);   -- 2. Transformación en staging (tr_)
  CALL sp_etl_cargar_dm(v_id);     -- 3. Carga  staging -> dm_jardineria
  CALL sp_etl_validar(v_id);       -- 4. Validación del data mart

  SET v_fallas = (SELECT COUNT(*) FROM etl_validacion
                  WHERE id_ejecucion = v_id AND resultado = 'FALLA');
  UPDATE etl_ejecucion
     SET estado = IF(v_fallas = 0, 'OK', 'CON FALLAS'), fecha_fin = NOW(),
         mensaje = IF(v_fallas = 0, 'Proceso ETL completado y validado',
                      CONCAT(v_fallas, ' pruebas de validación fallaron'))
   WHERE id_ejecucion = v_id;

  -- Resumen de la ejecución
  SELECT id_ejecucion, fecha_inicio, fecha_fin, estado, usuario, mensaje
  FROM etl_ejecucion WHERE id_ejecucion = v_id;

  SELECT etapa, objeto, filas_leidas, filas_escritas, filas_rechazadas, estado, mensaje
  FROM etl_bitacora WHERE id_ejecucion = v_id ORDER BY id_bitacora;
END$$

DELIMITER ;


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


-- =====================================================================
-- EA3 - Proceso de transformación de datos y carga en el data mart final
-- Script 07: Consultas analíticas sobre el data mart final
-- Base de datos: dm_jardineria
-- Responden a las preguntas de negocio de la EA1 (producto más vendido,
-- categoría, año) y a otras preguntas que habilita el enriquecimiento.
-- Salvo que se indique, se analizan solo ventas efectivas (se excluyen
-- los pedidos rechazados).
-- =====================================================================

USE dm_jardineria;

-- 1. Producto más vendido (top 10 por unidades)
SELECT RANK() OVER (ORDER BY unidades_vendidas DESC) AS puesto,
       codigo_producto, nombre_producto, nombre_categoria,
       pedidos, unidades_vendidas, importe_total, margen_total
FROM vw_ventas_producto
ORDER BY unidades_vendidas DESC
LIMIT 10;

-- 1.1 Comparación: producto más vendido incluyendo pedidos rechazados
--     (criterio usado en la EA1)
SELECT p.nombre_producto, SUM(h.cantidad) AS unidades_todas,
       SUM(IF(e.es_venta_efectiva, h.cantidad, 0)) AS unidades_efectivas
FROM hechos_ventas h
JOIN dim_producto      p ON p.id_producto = h.id_producto
JOIN dim_estado_pedido e ON e.id_estado   = h.id_estado
GROUP BY p.id_producto, p.nombre_producto
ORDER BY unidades_todas DESC
LIMIT 5;

-- 2. Productos con mayor importe de ventas (top 5)
SELECT nombre_producto, nombre_categoria, unidades_vendidas, importe_total, margen_total
FROM vw_ventas_producto
ORDER BY importe_total DESC
LIMIT 5;

-- 3. Ventas por categoría con participación porcentual
SELECT nombre_categoria,
       COUNT(*)                AS productos_vendidos,
       SUM(unidades_vendidas)  AS unidades,
       SUM(importe_total)      AS importe,
       SUM(margen_total)       AS margen,
       ROUND(SUM(importe_total) * 100 / SUM(SUM(importe_total)) OVER (), 2) AS participacion_pct
FROM vw_ventas_producto
GROUP BY nombre_categoria
ORDER BY importe DESC;

-- 4. Ventas por año con crecimiento frente al año anterior
SELECT anio,
       SUM(pedidos)       AS pedidos,
       SUM(unidades)      AS unidades,
       SUM(importe_total) AS importe,
       ROUND((SUM(importe_total) - LAG(SUM(importe_total)) OVER (ORDER BY anio)) * 100
             / LAG(SUM(importe_total)) OVER (ORDER BY anio), 2) AS crecimiento_pct
FROM vw_ventas_periodo
GROUP BY anio
ORDER BY anio;

-- 4.1 Ventas por trimestre
SELECT nombre_trimestre, pedidos, unidades, importe_total, margen_total
FROM vw_ventas_periodo
ORDER BY anio, trimestre;

-- 5. Ventas por zona comercial y país del cliente
SELECT zona_comercial, pais, mercado,
       SUM(clientes) AS clientes, SUM(pedidos) AS pedidos, SUM(importe_total) AS importe
FROM vw_ventas_geografia
GROUP BY zona_comercial, pais, mercado
ORDER BY importe DESC;

-- 6. Ranking de representantes de ventas
SELECT RANK() OVER (ORDER BY SUM(h.importe_venta) DESC) AS puesto,
       e.nombre_completo, o.codigo_oficina, o.ciudad,
       COUNT(DISTINCT h.id_cliente) AS clientes,
       COUNT(DISTINCT h.id_pedido)  AS pedidos,
       SUM(h.importe_venta)         AS importe
FROM hechos_ventas h
JOIN dim_empleado      e  ON e.id_empleado = h.id_empleado
JOIN dim_oficina       o  ON o.id_oficina  = h.id_oficina
JOIN dim_estado_pedido es ON es.id_estado  = h.id_estado
WHERE es.es_venta_efectiva
GROUP BY e.id_empleado, e.nombre_completo, o.codigo_oficina, o.ciudad
ORDER BY importe DESC;

-- 7. Clientes con mayor compra (consolidando el cliente duplicado)
SELECT c.id_cliente_consolidado_origen AS cliente,
       MIN(c.nombre_cliente)           AS nombre_cliente,
       COUNT(DISTINCT c.id_cliente)    AS registros_cliente,
       COUNT(DISTINCT h.id_pedido)     AS pedidos,
       SUM(h.importe_venta)            AS importe
FROM hechos_ventas h
JOIN dim_cliente       c  ON c.id_cliente = h.id_cliente
JOIN dim_estado_pedido es ON es.id_estado = h.id_estado
WHERE es.es_venta_efectiva
GROUP BY c.id_cliente_consolidado_origen
ORDER BY importe DESC
LIMIT 10;

-- 8. Cumplimiento de entregas por año (pedidos entregados)
SELECT t.anio,
       COUNT(DISTINCT h.id_pedido)                                     AS pedidos_entregados,
       COUNT(DISTINCT IF(h.entregado_a_tiempo = 1, h.id_pedido, NULL)) AS a_tiempo,
       COUNT(DISTINCT IF(h.entregado_a_tiempo = 0, h.id_pedido, NULL)) AS con_retraso,
       ROUND(AVG(h.dias_entrega), 1)                                   AS dias_promedio
FROM hechos_ventas h
JOIN dim_tiempo t ON t.id_tiempo = h.id_tiempo
WHERE h.entregado_a_tiempo IS NOT NULL
GROUP BY t.anio
ORDER BY t.anio;

-- 9. Ventas por rango de precio y margen
SELECT rango_precio,
       SUM(unidades_vendidas) AS unidades,
       SUM(importe_total)     AS importe,
       SUM(margen_total)      AS margen,
       ROUND(SUM(margen_total) * 100 / SUM(importe_total), 2) AS margen_pct
FROM vw_ventas_producto
GROUP BY rango_precio
ORDER BY FIELD(rango_precio, 'Bajo', 'Medio', 'Alto');

-- 10. Alertas para el negocio: líneas vendidas por debajo del costo
SELECT h.id_pedido, p.nombre_producto, h.cantidad, h.precio_unitario,
       p.precio_proveedor, h.precio_lista, h.margen_bruto
FROM hechos_ventas h
JOIN dim_producto p ON p.id_producto = h.id_producto
WHERE h.margen_bruto < 0
ORDER BY h.margen_bruto;

-- 11. Impacto de los pedidos rechazados
SELECT e.estado, e.es_venta_efectiva,
       COUNT(DISTINCT h.id_pedido) AS pedidos,
       SUM(h.cantidad)             AS unidades,
       SUM(h.importe_venta)        AS importe
FROM hechos_ventas h
JOIN dim_estado_pedido e ON e.id_estado = h.id_estado
GROUP BY e.estado, e.es_venta_efectiva
ORDER BY importe DESC;


