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
