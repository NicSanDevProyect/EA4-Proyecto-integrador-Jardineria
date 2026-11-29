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
