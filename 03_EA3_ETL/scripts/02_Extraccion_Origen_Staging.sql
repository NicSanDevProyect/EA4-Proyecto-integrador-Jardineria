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
