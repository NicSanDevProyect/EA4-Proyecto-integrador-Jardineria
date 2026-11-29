-- =====================================================================
-- EA4 - Proyecto integrador Jardinería
-- Script 05: Ejecución de las pruebas en fase POST_CORRECCION y
--            comparación antes / después
-- Base de datos: calidad_jardineria      Usuario: analista_calidad
-- Requisitos: script 04 (diagnóstico) y scripts 05-01 y 05-02 de la
--             carpeta 05_Mejoras_y_Correcciones.
-- =====================================================================

SET NAMES utf8mb4 COLLATE utf8mb4_spanish_ci;
USE calidad_jardineria;

-- 1. Nueva ejecución de las 64 pruebas sobre la capa corregida
CALL sp_dq_ejecutar('POST_CORRECCION');

SET @id_diag = (SELECT MAX(id_ejecucion) FROM dq_ejecucion WHERE fase = 'DIAGNOSTICO');
SET @id_post = (SELECT MAX(id_ejecucion) FROM dq_ejecucion WHERE fase = 'POST_CORRECCION');

-- 2. Comparación global de las dos fases
SELECT fase, id_ejecucion, pruebas, ok, advertencias, fallas,
       ROUND(100 * ok / pruebas, 1) AS porcentaje_ok
FROM dq_ejecucion
WHERE id_ejecucion IN (@id_diag, @id_post)
ORDER BY id_ejecucion;

-- 3. Comparación prueba por prueba (solo las que tenían hallazgos)
SELECT p.codigo, p.descripcion, p.severidad,
       a.obtenido  AS hallazgos_antes,  a.resultado AS resultado_antes,
       d.obtenido  AS hallazgos_despues, d.resultado AS resultado_despues,
       p.tratamiento
FROM dq_prueba p
JOIN dq_resultado a ON a.codigo = p.codigo AND a.id_ejecucion = @id_diag
JOIN dq_resultado d ON d.codigo = p.codigo AND d.id_ejecucion = @id_post
WHERE a.resultado <> 'OK' OR d.resultado <> 'OK'
ORDER BY p.orden;

-- 4. Resumen por dimensión antes / después
SELECT dm.dimension,
       SUM(a.resultado = 'OK') AS ok_antes,
       SUM(d.resultado = 'OK') AS ok_despues,
       COUNT(*)                AS pruebas
FROM dq_prueba p
JOIN dq_dimension dm ON dm.id_dimension = p.id_dimension
JOIN dq_resultado a ON a.codigo = p.codigo AND a.id_ejecucion = @id_diag
JOIN dq_resultado d ON d.codigo = p.codigo AND d.id_ejecucion = @id_post
GROUP BY dm.id_dimension, dm.dimension
ORDER BY dm.id_dimension;

-- 5. Control de originalidad acumulado: huella de cada tabla en la
--    línea base (primer diagnóstico) frente a la última ejecución
SELECT b.esquema, COUNT(*) AS tablas,
       SUM(f.filas = b.filas AND f.huella = b.huella) AS tablas_identicas_a_la_linea_base
FROM dq_huella b
JOIN dq_huella f ON f.id_ejecucion = @id_post AND f.momento = 'FIN'
                AND f.esquema = b.esquema AND f.tabla = b.tabla
WHERE b.id_ejecucion = (SELECT MIN(id_ejecucion) FROM dq_ejecucion) AND b.momento = 'INICIO'
GROUP BY b.esquema
ORDER BY b.esquema;

-- 6. Impacto de las correcciones en los indicadores del negocio
SELECT 'Data mart original' AS version,
       SUM(importe_venta) AS importe, SUM(margen_bruto) AS margen,
       ROUND(100 * SUM(margen_bruto) / SUM(importe_venta), 2) AS margen_pct,
       COUNT(*) AS lineas
FROM dm_jardineria.hechos_ventas
UNION ALL
SELECT 'Capa corregida (costo conocido y precio verificado)',
       SUM(importe_venta), SUM(margen_bruto_corregido),
       ROUND(100 * SUM(margen_bruto_corregido) / SUM(importe_venta), 2),
       COUNT(*)
FROM v_hechos_ventas_corregido
WHERE incluir_en_margen = 1;

-- 7. Pedidos por estado: data mart original vs. capa corregida
SELECT r.estado,
       (SELECT COUNT(DISTINCT h.id_pedido)
          FROM dm_jardineria.hechos_ventas h
          JOIN dm_jardineria.dim_estado_pedido e ON e.id_estado = h.id_estado
         WHERE e.estado = r.estado) AS pedidos_en_data_mart,
       r.pedidos_totales, r.pedidos_sin_detalle, r.pedidos_a_revisar
FROM v_resumen_pedidos_estado r
ORDER BY r.estado;

-- 8. Cartera: clientes con saldo a favor o con exceso de crédito
SELECT id_cliente_origen, nombre_cliente, limite_credito, total_vendido, total_pendiente,
       total_pagado, saldo, situacion, excede_credito
FROM v_cartera_cliente
WHERE situacion = 'Saldo a favor del cliente' OR excede_credito = 1
ORDER BY saldo;
