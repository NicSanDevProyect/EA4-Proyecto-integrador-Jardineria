-- =====================================================================
-- EA4 - Proyecto integrador Jardinería
-- Script 03: Procedimientos que ejecutan las pruebas de calidad
-- Base de datos: calidad_jardineria
-- ---------------------------------------------------------------------
--  * sp_dq_huella          : calcula la huella (filas y suma de SHA-256
--                            de cada fila) de todas las tablas de
--                            jardineria, staging y dm_jardineria.
--  * sp_dq_ejecutar_prueba : ejecuta una prueba del catálogo con SQL
--                            dinámico y guarda resultado y hallazgos.
--  * sp_dq_ejecutar        : orquestador. Abre una ejecución, toma la
--                            huella INICIO, corre todas las pruebas,
--                            toma la huella FIN y evalúa la originalidad.
-- Las pruebas solo leen las bases del proyecto; las escrituras se
-- hacen únicamente en calidad_jardineria.
-- =====================================================================

SET NAMES utf8mb4 COLLATE utf8mb4_spanish_ci;   -- colación común para comparar textos de las tres bases
USE calidad_jardineria;

DROP PROCEDURE IF EXISTS sp_dq_huella;
DROP PROCEDURE IF EXISTS sp_dq_ejecutar_prueba;
DROP PROCEDURE IF EXISTS sp_dq_ejecutar;

DELIMITER $$

-- ---------------------------------------------------------------------
-- 1. Huella digital de las tablas originales
--    Para cada tabla se concatenan todas sus columnas, se calcula el
--    SHA-256 de cada fila y se suman los primeros 60 bits de cada hash.
--    Cualquier cambio de un valor, una fila nueva o una fila borrada
--    cambia la huella.
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_dq_huella(IN p_id_ejecucion INT, IN p_momento VARCHAR(6))
SQL SECURITY INVOKER
BEGIN
  DECLARE v_fin     BOOLEAN DEFAULT FALSE;
  DECLARE v_esquema VARCHAR(64);
  DECLARE v_tabla   VARCHAR(64);
  DECLARE v_columnas TEXT;
  DECLARE c_tablas CURSOR FOR
    SELECT t.table_schema, t.table_name
    FROM information_schema.tables t
    WHERE t.table_schema IN ('jardineria', 'staging', 'dm_jardineria')
      AND t.table_type = 'BASE TABLE'
    ORDER BY t.table_schema, t.table_name;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_fin = TRUE;

  SET SESSION group_concat_max_len = 1000000;
  OPEN c_tablas;
  lectura: LOOP
    FETCH c_tablas INTO v_esquema, v_tabla;
    IF v_fin THEN LEAVE lectura; END IF;

    SELECT GROUP_CONCAT(CONCAT('COALESCE(`', c.column_name, '`, ''~'')')
                        ORDER BY c.ordinal_position SEPARATOR ', ')
      INTO v_columnas
    FROM information_schema.columns c
    WHERE c.table_schema = v_esquema AND c.table_name = v_tabla;

    SET @dq_sql = CONCAT(
      'SELECT COUNT(*), COALESCE(SUM(CAST(CONV(LEFT(SHA2(CONCAT_WS(''|'', ', v_columnas,
      '), 256), 15), 16, 10) AS UNSIGNED)), 0) INTO @dq_filas, @dq_huella FROM `',
      v_esquema, '`.`', v_tabla, '`');
    PREPARE st FROM @dq_sql;
    EXECUTE st;
    DEALLOCATE PREPARE st;

    INSERT INTO dq_huella (id_ejecucion, momento, esquema, tabla, filas, huella)
    VALUES (p_id_ejecucion, p_momento, v_esquema, v_tabla, @dq_filas, @dq_huella)
    ON DUPLICATE KEY UPDATE filas = @dq_filas, huella = @dq_huella;
  END LOOP;
  CLOSE c_tablas;
END$$

-- ---------------------------------------------------------------------
-- 2. Ejecución de una prueba del catálogo
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_dq_ejecutar_prueba(IN p_id_ejecucion INT, IN p_codigo VARCHAR(10),
                                       IN p_fase VARCHAR(16))
SQL SECURITY INVOKER
BEGIN
  DECLARE v_tipo      VARCHAR(10);
  DECLARE v_sql       TEXT;
  DECLARE v_esperado  DECIMAL(15,2);
  DECLARE v_umbral    INT;
  DECLARE v_severidad VARCHAR(8);
  DECLARE v_obtenido  DECIMAL(15,2);
  DECLARE v_resultado VARCHAR(12);
  DECLARE v_inicio    DATETIME(3);
  DECLARE v_error     VARCHAR(500) DEFAULT NULL;

  -- Si la consulta de la prueba falla, se registra como ERROR y el
  -- orquestador continúa con la siguiente prueba.
  DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
    GET DIAGNOSTICS CONDITION 1 v_error = MESSAGE_TEXT;
  -- Evita que un "sin datos" de la prueba termine el cursor del orquestador
  DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

  SELECT tipo,
         IF(p_fase = 'POST_CORRECCION', COALESCE(consulta_post, consulta), consulta),
         esperado, umbral, severidad
    INTO v_tipo, v_sql, v_esperado, v_umbral, v_severidad
  FROM dq_prueba WHERE codigo = p_codigo;

  SET v_inicio = NOW(3);
  SET @dq_valor = NULL;

  IF v_tipo = 'REGISTROS' THEN
    -- Se guardan los registros que incumplen; el conteo es el resultado
    SET @dq_sql = CONCAT(
      'INSERT INTO calidad_jardineria.dq_hallazgo (id_ejecucion, codigo, tabla_afectada, id_registro, descripcion) ',
      'SELECT ', p_id_ejecucion, ', ', QUOTE(p_codigo), ', LEFT(x.c1, 80), LEFT(x.c2, 60), LEFT(x.c3, 500) ',
      'FROM (', v_sql, ') AS x (c1, c2, c3)');
    PREPARE st FROM @dq_sql;
    EXECUTE st;
    DEALLOCATE PREPARE st;
    SELECT COUNT(*) INTO v_obtenido FROM dq_hallazgo
     WHERE id_ejecucion = p_id_ejecucion AND codigo = p_codigo;
    SET v_esperado = v_umbral;
    SET v_resultado = IF(v_obtenido <= v_umbral, 'OK',
                         IF(v_severidad IN ('Crítica', 'Alta'), 'FALLA', 'ADVERTENCIA'));
  ELSE
    SET @dq_sql = CONCAT('SELECT (', v_sql, ') INTO @dq_valor');
    PREPARE st FROM @dq_sql;
    EXECUTE st;
    DEALLOCATE PREPARE st;
    SET v_obtenido = @dq_valor;
    SET v_resultado = IF(ABS(v_obtenido - v_esperado) <= 0.005, 'OK',
                         IF(v_severidad IN ('Crítica', 'Alta'), 'FALLA', 'ADVERTENCIA'));
  END IF;

  IF v_error IS NOT NULL THEN
    SET v_resultado = 'ERROR', v_obtenido = -1;
    INSERT INTO dq_hallazgo (id_ejecucion, codigo, tabla_afectada, id_registro, descripcion)
    VALUES (p_id_ejecucion, p_codigo, 'dq_prueba', p_codigo, LEFT(CONCAT('Error al ejecutar la prueba: ', v_error), 500));
  END IF;

  INSERT INTO dq_resultado (id_ejecucion, codigo, esperado, obtenido, resultado, duracion_ms)
  VALUES (p_id_ejecucion, p_codigo, COALESCE(v_esperado, 0), COALESCE(v_obtenido, -1), v_resultado,
          TIMESTAMPDIFF(MICROSECOND, v_inicio, NOW(3)) DIV 1000);
END$$

-- ---------------------------------------------------------------------
-- 3. Orquestador
--    p_fase: 'DIAGNOSTICO' (antes de corregir) o 'POST_CORRECCION'
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_dq_ejecutar(IN p_fase VARCHAR(16))
SQL SECURITY INVOKER
BEGIN
  DECLARE v_id     INT;
  DECLARE v_fin    BOOLEAN DEFAULT FALSE;
  DECLARE v_codigo VARCHAR(10);
  DECLARE c_pruebas CURSOR FOR
    SELECT codigo FROM dq_prueba WHERE activa AND id_dimension <> 9 ORDER BY orden;
  DECLARE c_originalidad CURSOR FOR
    SELECT codigo FROM dq_prueba WHERE activa AND id_dimension = 9 ORDER BY orden;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_fin = TRUE;

  IF p_fase NOT IN ('DIAGNOSTICO', 'POST_CORRECCION') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Fase no válida: use DIAGNOSTICO o POST_CORRECCION';
  END IF;

  INSERT INTO dq_ejecucion (fase, usuario) VALUES (p_fase, CURRENT_USER());
  SET v_id = LAST_INSERT_ID();
  SET @dq_id_ejecucion = v_id;

  -- 3.1 Huella de las bases originales antes de las pruebas
  CALL sp_dq_huella(v_id, 'INICIO');

  -- 3.2 Pruebas de las dimensiones 1 a 8
  OPEN c_pruebas;
  pruebas: LOOP
    FETCH c_pruebas INTO v_codigo;
    IF v_fin THEN LEAVE pruebas; END IF;
    CALL sp_dq_ejecutar_prueba(v_id, v_codigo, p_fase);
  END LOOP;
  CLOSE c_pruebas;

  -- 3.3 Huella después de las pruebas y control de originalidad
  CALL sp_dq_huella(v_id, 'FIN');
  SET v_fin = FALSE;
  OPEN c_originalidad;
  originalidad: LOOP
    FETCH c_originalidad INTO v_codigo;
    IF v_fin THEN LEAVE originalidad; END IF;
    CALL sp_dq_ejecutar_prueba(v_id, v_codigo, p_fase);
  END LOOP;
  CLOSE c_originalidad;

  -- 3.4 Resumen de la ejecución
  UPDATE dq_ejecucion e
     SET e.fecha_fin    = NOW(),
         e.pruebas      = (SELECT COUNT(*) FROM dq_resultado r WHERE r.id_ejecucion = v_id),
         e.ok           = (SELECT COUNT(*) FROM dq_resultado r WHERE r.id_ejecucion = v_id AND r.resultado = 'OK'),
         e.advertencias = (SELECT COUNT(*) FROM dq_resultado r WHERE r.id_ejecucion = v_id AND r.resultado = 'ADVERTENCIA'),
         e.fallas       = (SELECT COUNT(*) FROM dq_resultado r WHERE r.id_ejecucion = v_id AND r.resultado IN ('FALLA', 'ERROR'))
   WHERE e.id_ejecucion = v_id;

  SELECT id_ejecucion, fase, fecha_inicio, fecha_fin, usuario, pruebas, ok, advertencias, fallas
  FROM dq_ejecucion WHERE id_ejecucion = v_id;
END$$

DELIMITER ;
