-- =====================================================================
-- EA4 - Proyecto integrador Jardinería
-- Script 06: Consultas de solo lectura para las evidencias (capturas)
-- Base de datos: calidad_jardineria      Usuario: analista_calidad
-- Consultan las ejecuciones ya registradas: no ejecutan pruebas nuevas
-- ni crean registros. Cada bloque corresponde a una figura del informe.
-- =====================================================================

SET NAMES utf8mb4 COLLATE utf8mb4_spanish_ci;
USE calidad_jardineria;
SET @id_diag = (SELECT MIN(id_ejecucion) FROM dq_ejecucion WHERE fase = 'DIAGNOSTICO');
SET @id_post = (SELECT MAX(id_ejecucion) FROM dq_ejecucion WHERE fase = 'POST_CORRECCION');

-- E01. Usuario de pruebas y sus permisos (solo lectura sobre las bases originales)
SELECT grantee AS usuario, table_schema AS esquema,
       GROUP_CONCAT(privilege_type ORDER BY privilege_type SEPARATOR ', ') AS privilegios
FROM information_schema.schema_privileges
WHERE grantee LIKE '%analista_calidad%'
GROUP BY grantee, table_schema
ORDER BY FIELD(table_schema, 'jardineria', 'staging', 'dm_jardineria', 'calidad_jardineria');

-- E02. Catálogo de pruebas por dimensión y capa
SELECT d.dimension, COUNT(*) AS pruebas,
       SUM(p.capa = 'Origen') AS origen, SUM(p.capa = 'Staging') AS staging,
       SUM(p.capa = 'Data mart') AS data_mart, SUM(p.capa = 'Todas') AS todas
FROM dq_prueba p JOIN dq_dimension d ON d.id_dimension = p.id_dimension
GROUP BY d.id_dimension, d.dimension
ORDER BY d.id_dimension;

-- E03. Ejecuciones registradas
SELECT id_ejecucion, fase, fecha_inicio, fecha_fin, usuario, pruebas, ok, advertencias, fallas,
       ROUND(100 * ok / pruebas, 1) AS porcentaje_ok
FROM dq_ejecucion ORDER BY id_ejecucion;

-- E04. Diagnóstico: resumen por dimensión
SELECT d.dimension, COUNT(*) AS pruebas,
       SUM(r.resultado = 'OK') AS ok, SUM(r.resultado = 'ADVERTENCIA') AS advertencias,
       SUM(r.resultado IN ('FALLA', 'ERROR')) AS fallas,
       ROUND(100 * SUM(r.resultado = 'OK') / COUNT(*), 1) AS porcentaje_ok
FROM dq_resultado r
JOIN dq_prueba p ON p.codigo = r.codigo
JOIN dq_dimension d ON d.id_dimension = p.id_dimension
WHERE r.id_ejecucion = @id_diag
GROUP BY d.id_dimension, d.dimension
ORDER BY d.id_dimension;

-- E05. Diagnóstico: pruebas con hallazgos
SELECT p.codigo, p.descripcion, p.severidad, r.obtenido AS registros, r.resultado
FROM dq_resultado r JOIN dq_prueba p ON p.codigo = r.codigo
WHERE r.id_ejecucion = @id_diag AND r.resultado <> 'OK'
ORDER BY FIELD(r.resultado, 'FALLA', 'ADVERTENCIA'), p.orden;

-- E06. Diagnóstico: muestra de registros con hallazgos de consistencia
SELECT h.codigo, h.tabla_afectada, h.id_registro, h.descripcion
FROM dq_hallazgo h
WHERE h.id_ejecucion = @id_diag AND h.codigo IN ('DQ-N02', 'DQ-N09', 'DQ-N13', 'DQ-C02')
ORDER BY h.codigo, h.id_hallazgo;

-- E07. Correcciones aplicadas por regla
SELECT codigo_regla, codigo_prueba, objeto, campo, COUNT(*) AS registros_corregidos
FROM dq_correccion
GROUP BY codigo_regla, codigo_prueba, objeto, campo
ORDER BY codigo_regla, codigo_prueba;

-- E08. Ejemplo de valores originales y corregidos (precios atípicos y costo desconocido)
SELECT id_detalle_pedido_origen, id_pedido, precio_unitario, precio_lista, tipo_precio,
       costo_conocido, margen_bruto_original, margen_bruto_corregido,
       precio_atipico, incluir_en_margen
FROM v_hechos_ventas_corregido
WHERE precio_atipico = 1 OR costo_conocido = 0
ORDER BY precio_atipico DESC, id_detalle_pedido_origen
LIMIT 15;

-- E09. Comparación antes / después de las pruebas con hallazgos
SELECT p.codigo, p.severidad,
       a.obtenido AS hallazgos_antes, a.resultado AS antes,
       d.obtenido AS hallazgos_despues, d.resultado AS despues, p.tratamiento
FROM dq_prueba p
JOIN dq_resultado a ON a.codigo = p.codigo AND a.id_ejecucion = @id_diag
JOIN dq_resultado d ON d.codigo = p.codigo AND d.id_ejecucion = @id_post
WHERE a.resultado <> 'OK'
ORDER BY p.orden;

-- E10. Control de originalidad: huella de las tablas frente a la línea base
SELECT b.esquema, COUNT(*) AS tablas, SUM(b.filas) AS filas_linea_base, SUM(f.filas) AS filas_actuales,
       SUM(f.filas = b.filas AND f.huella = b.huella) AS tablas_identicas
FROM dq_huella b
JOIN dq_huella f ON f.id_ejecucion = @id_post AND f.momento = 'FIN'
                AND f.esquema = b.esquema AND f.tabla = b.tabla
WHERE b.id_ejecucion = @id_diag AND b.momento = 'INICIO'
GROUP BY b.esquema ORDER BY b.esquema;

-- E11. Impacto en los indicadores del negocio
SELECT 'Data mart original' AS version, COUNT(*) AS lineas, SUM(importe_venta) AS importe,
       SUM(margen_bruto) AS margen, ROUND(100 * SUM(margen_bruto) / SUM(importe_venta), 2) AS margen_pct
FROM dm_jardineria.hechos_ventas
UNION ALL
SELECT 'Capa corregida', COUNT(*), SUM(importe_venta), SUM(margen_bruto_corregido),
       ROUND(100 * SUM(margen_bruto_corregido) / SUM(importe_venta), 2)
FROM v_hechos_ventas_corregido WHERE incluir_en_margen = 1;

-- E12. Pedidos por estado: data mart frente a la capa corregida
SELECT r.estado,
       (SELECT COUNT(DISTINCT h.id_pedido) FROM dm_jardineria.hechos_ventas h
          JOIN dm_jardineria.dim_estado_pedido e ON e.id_estado = h.id_estado
         WHERE e.estado = r.estado) AS pedidos_en_data_mart,
       r.pedidos_totales, r.pedidos_sin_detalle, r.pedidos_a_revisar
FROM v_resumen_pedidos_estado r ORDER BY r.estado;

-- E13. Cartera: clientes con saldo a favor o exceso de crédito
SELECT id_cliente_origen, nombre_cliente, limite_credito, total_vendido, total_pendiente,
       total_pagado, saldo, situacion, excede_credito
FROM v_cartera_cliente
WHERE situacion = 'Saldo a favor del cliente' OR excede_credito = 1
ORDER BY saldo;
