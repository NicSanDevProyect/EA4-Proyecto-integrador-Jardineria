-- =====================================================================
-- EA4 - Proyecto integrador Jardinería
-- Script 01: Estructura del esquema de calidad de datos
-- Base de datos: calidad_jardineria (creada en el script 00)
-- Usuario: analista_calidad
-- ---------------------------------------------------------------------
-- Tablas:
--  * dq_dimension   : dimensiones de calidad evaluadas.
--  * dq_prueba      : catálogo de pruebas. Cada prueba guarda su consulta
--                     SQL, de modo que agregar una prueba nueva no exige
--                     cambiar el procedimiento que las ejecuta.
--  * dq_ejecucion   : cada ejecución del conjunto de pruebas (fase
--                     DIAGNOSTICO antes de corregir y POST_CORRECCION).
--  * dq_resultado   : resultado de cada prueba en cada ejecución.
--  * dq_hallazgo    : registros concretos que incumplen una prueba.
--  * dq_huella      : huella digital (filas + SHA-256) de cada tabla de las
--                     bases originales para el control de originalidad.
--  * dq_correccion  : bitácora de cada valor corregido (valor original y
--                     valor corregido) en la capa de vistas corregidas.
-- =====================================================================

SET NAMES utf8mb4 COLLATE utf8mb4_spanish_ci;   -- colación común para comparar textos de las tres bases
USE calidad_jardineria;

DROP TABLE IF EXISTS dq_correccion;
DROP TABLE IF EXISTS dq_huella;
DROP TABLE IF EXISTS dq_hallazgo;
DROP TABLE IF EXISTS dq_resultado;
DROP TABLE IF EXISTS dq_ejecucion;
DROP TABLE IF EXISTS dq_prueba;
DROP TABLE IF EXISTS dq_dimension;

-- ---------------------------------------------------------------------
-- 1. Dimensiones de calidad
-- ---------------------------------------------------------------------
CREATE TABLE dq_dimension (
  id_dimension  TINYINT       NOT NULL,
  dimension     VARCHAR(30)   NOT NULL,
  pregunta      VARCHAR(200)  NOT NULL,
  PRIMARY KEY (id_dimension),
  UNIQUE KEY uq_dq_dimension (dimension)
) COMMENT = 'Dimensiones de calidad de datos evaluadas';

INSERT INTO dq_dimension VALUES
  (1, 'Completitud',            '¿Están todos los datos y registros que deberían estar?'),
  (2, 'Unicidad',               '¿Cada hecho del negocio se registra una sola vez?'),
  (3, 'Validez',                '¿Los valores cumplen el formato, tipo y dominio permitidos?'),
  (4, 'Consistencia',           '¿Los datos respetan las reglas del negocio entre campos y tablas?'),
  (5, 'Exactitud',              '¿Los valores calculados son correctos?'),
  (6, 'Integridad referencial', '¿Toda referencia apunta a un registro existente?'),
  (7, 'Conciliación',           '¿Los totales coinciden entre origen, staging y data mart?'),
  (8, 'Oportunidad',            '¿El data mart está actualizado y la última carga terminó bien?'),
  (9, 'Originalidad',           '¿Las bases originales permanecen sin cambios?');

-- ---------------------------------------------------------------------
-- 2. Catálogo de pruebas
--    tipo = 'REGISTROS': la consulta devuelve las filas que incumplen,
--           con tres columnas (tabla_afectada, id_registro, descripcion).
--           El resultado es OK si el número de filas <= umbral.
--    tipo = 'VALOR'    : la consulta devuelve un único número que se
--           compara con el valor esperado.
--    consulta_post: versión de la prueba que se evalúa en la fase
--           POST_CORRECCION sobre la capa corregida (NULL = misma consulta).
-- ---------------------------------------------------------------------
CREATE TABLE dq_prueba (
  codigo          VARCHAR(10)    NOT NULL,           -- DQ-C01, DQ-U01 ...
  orden           SMALLINT       NOT NULL,
  id_dimension    TINYINT        NOT NULL,
  capa            VARCHAR(12)    NOT NULL,           -- Origen / Staging / Data mart
  tabla           VARCHAR(80)    NOT NULL,
  descripcion     VARCHAR(255)   NOT NULL,
  tipo            VARCHAR(10)    NOT NULL,           -- REGISTROS / VALOR
  consulta        TEXT           NOT NULL,
  consulta_post   TEXT           NULL,
  esperado        DECIMAL(15,2)  NOT NULL DEFAULT 0, -- solo tipo VALOR
  umbral          INT            NOT NULL DEFAULT 0, -- solo tipo REGISTROS
  severidad       VARCHAR(8)     NOT NULL,           -- Crítica / Alta / Media / Baja
  tratamiento     VARCHAR(255)   NULL,               -- corrección aplicada (script 05)
  activa          BOOLEAN        NOT NULL DEFAULT TRUE,
  PRIMARY KEY (codigo),
  UNIQUE KEY uq_dq_prueba_orden (orden),
  CONSTRAINT fk_dq_prueba_dimension FOREIGN KEY (id_dimension) REFERENCES dq_dimension (id_dimension),
  CONSTRAINT ck_dq_prueba_tipo      CHECK (tipo IN ('REGISTROS', 'VALOR')),
  CONSTRAINT ck_dq_prueba_capa      CHECK (capa IN ('Origen', 'Staging', 'Data mart', 'Todas')),
  CONSTRAINT ck_dq_prueba_severidad CHECK (severidad IN ('Crítica', 'Alta', 'Media', 'Baja'))
) COMMENT = 'Catálogo de pruebas de calidad de datos';

-- ---------------------------------------------------------------------
-- 3. Ejecuciones, resultados y hallazgos
-- ---------------------------------------------------------------------
CREATE TABLE dq_ejecucion (
  id_ejecucion   INT           NOT NULL AUTO_INCREMENT,
  fase           VARCHAR(16)   NOT NULL,              -- DIAGNOSTICO / POST_CORRECCION
  fecha_inicio   DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  fecha_fin      DATETIME      NULL,
  usuario        VARCHAR(100)  NOT NULL,
  pruebas        SMALLINT      NULL,
  ok             SMALLINT      NULL,
  advertencias   SMALLINT      NULL,
  fallas         SMALLINT      NULL,
  PRIMARY KEY (id_ejecucion),
  CONSTRAINT ck_dq_ejecucion_fase CHECK (fase IN ('DIAGNOSTICO', 'POST_CORRECCION'))
) COMMENT = 'Cada ejecución del conjunto de pruebas';

CREATE TABLE dq_resultado (
  id_resultado   INT            NOT NULL AUTO_INCREMENT,
  id_ejecucion   INT            NOT NULL,
  codigo         VARCHAR(10)    NOT NULL,
  esperado       DECIMAL(15,2)  NOT NULL,
  obtenido       DECIMAL(15,2)  NOT NULL,
  resultado      VARCHAR(12)    NOT NULL,             -- OK / ADVERTENCIA / FALLA
  duracion_ms    INT            NOT NULL DEFAULT 0,
  fecha          DATETIME(3)    NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id_resultado),
  UNIQUE KEY uq_dq_resultado (id_ejecucion, codigo),
  CONSTRAINT fk_dq_resultado_ejecucion FOREIGN KEY (id_ejecucion) REFERENCES dq_ejecucion (id_ejecucion),
  CONSTRAINT fk_dq_resultado_prueba    FOREIGN KEY (codigo)       REFERENCES dq_prueba (codigo)
) COMMENT = 'Resultado de cada prueba por ejecución';

CREATE TABLE dq_hallazgo (
  id_hallazgo     INT           NOT NULL AUTO_INCREMENT,
  id_ejecucion    INT           NOT NULL,
  codigo          VARCHAR(10)   NOT NULL,
  tabla_afectada  VARCHAR(80)   NOT NULL,
  id_registro     VARCHAR(60)   NOT NULL,
  descripcion     VARCHAR(500)  NOT NULL,
  PRIMARY KEY (id_hallazgo),
  KEY ix_dq_hallazgo_prueba (id_ejecucion, codigo),
  CONSTRAINT fk_dq_hallazgo_ejecucion FOREIGN KEY (id_ejecucion) REFERENCES dq_ejecucion (id_ejecucion)
) COMMENT = 'Registros concretos que incumplen cada prueba';

-- ---------------------------------------------------------------------
-- 4. Control de originalidad
-- ---------------------------------------------------------------------
CREATE TABLE dq_huella (
  id_huella      INT           NOT NULL AUTO_INCREMENT,
  id_ejecucion   INT           NOT NULL,
  momento        VARCHAR(6)    NOT NULL,              -- INICIO / FIN
  esquema        VARCHAR(64)   NOT NULL,
  tabla          VARCHAR(64)   NOT NULL,
  filas          INT           NOT NULL,
  huella         DECIMAL(30,0) NOT NULL,              -- suma de SHA-256 (60 bits) por fila
  fecha          DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id_huella),
  UNIQUE KEY uq_dq_huella (id_ejecucion, momento, esquema, tabla),
  CONSTRAINT fk_dq_huella_ejecucion FOREIGN KEY (id_ejecucion) REFERENCES dq_ejecucion (id_ejecucion)
) COMMENT = 'Huella de las tablas originales para demostrar que no cambian';

-- ---------------------------------------------------------------------
-- 5. Bitácora de correcciones (capa corregida, script 05)
-- ---------------------------------------------------------------------
CREATE TABLE dq_correccion (
  id_correccion    INT           NOT NULL AUTO_INCREMENT,
  codigo_regla     VARCHAR(10)   NOT NULL,            -- COR-01 ...
  codigo_prueba    VARCHAR(10)   NOT NULL,            -- prueba que detectó el problema
  objeto           VARCHAR(80)   NOT NULL,            -- vista corregida
  id_registro      VARCHAR(60)   NOT NULL,
  campo            VARCHAR(64)   NOT NULL,
  valor_original   VARCHAR(255)  NULL,
  valor_corregido  VARCHAR(255)  NULL,
  regla            VARCHAR(255)  NOT NULL,
  fecha            DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id_correccion),
  UNIQUE KEY uq_dq_correccion (codigo_regla, objeto, id_registro, campo),
  CONSTRAINT fk_dq_correccion_prueba FOREIGN KEY (codigo_prueba) REFERENCES dq_prueba (codigo)
) COMMENT = 'Valores corregidos en la capa de vistas, con su valor original';

-- Verificación
SELECT table_name AS tabla, table_comment AS descripcion
FROM information_schema.tables
WHERE table_schema = 'calidad_jardineria'
ORDER BY table_name;
