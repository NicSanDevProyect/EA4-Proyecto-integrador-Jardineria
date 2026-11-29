-- =====================================================================
-- EA4 - Proyecto integrador Jardinería
-- Script 04: Ejecución de las pruebas en fase DIAGNOSTICO
-- Base de datos: calidad_jardineria      Usuario: analista_calidad
-- Requisitos: scripts 00 a 03 ejecutados.
-- Las pruebas se ejecutan ANTES de aplicar las correcciones del
-- script 05, para dejar la línea base de la calidad de los datos.
-- =====================================================================

SET NAMES utf8mb4 COLLATE utf8mb4_spanish_ci;   -- colación común para comparar textos de las tres bases
USE calidad_jardineria;

-- 1. Ejecución del conjunto completo de pruebas
CALL sp_dq_ejecutar('DIAGNOSTICO');

SET @id_diag = (SELECT MAX(id_ejecucion) FROM dq_ejecucion WHERE fase = 'DIAGNOSTICO');

-- 2. Resultado de cada prueba
SELECT p.codigo, d.dimension, p.capa, p.descripcion, p.severidad,
       r.esperado, r.obtenido, r.resultado
FROM dq_resultado r
JOIN dq_prueba p    ON p.codigo = r.codigo
JOIN dq_dimension d ON d.id_dimension = p.id_dimension
WHERE r.id_ejecucion = @id_diag
ORDER BY p.orden;

-- 3. Resumen por dimensión de calidad
SELECT d.dimension,
       COUNT(*)                          AS pruebas,
       SUM(r.resultado = 'OK')           AS ok,
       SUM(r.resultado = 'ADVERTENCIA')  AS advertencias,
       SUM(r.resultado IN ('FALLA', 'ERROR')) AS fallas,
       ROUND(100 * SUM(r.resultado = 'OK') / COUNT(*), 1) AS porcentaje_ok
FROM dq_resultado r
JOIN dq_prueba p    ON p.codigo = r.codigo
JOIN dq_dimension d ON d.id_dimension = p.id_dimension
WHERE r.id_ejecucion = @id_diag
GROUP BY d.id_dimension, d.dimension
ORDER BY d.id_dimension;

-- 4. Resumen por capa
SELECT p.capa, COUNT(*) AS pruebas,
       SUM(r.resultado = 'OK') AS ok,
       SUM(r.resultado <> 'OK') AS con_hallazgos
FROM dq_resultado r JOIN dq_prueba p ON p.codigo = r.codigo
WHERE r.id_ejecucion = @id_diag
GROUP BY p.capa
ORDER BY FIELD(p.capa, 'Origen', 'Staging', 'Data mart', 'Todas');

-- 5. Pruebas con hallazgos y su tratamiento
SELECT p.codigo, p.descripcion, p.severidad, r.obtenido AS registros, r.resultado, p.tratamiento
FROM dq_resultado r JOIN dq_prueba p ON p.codigo = r.codigo
WHERE r.id_ejecucion = @id_diag AND r.resultado <> 'OK'
ORDER BY FIELD(p.severidad, 'Crítica', 'Alta', 'Media', 'Baja'), p.orden;

-- 6. Detalle de los registros que incumplen (excepto la prueba informativa DQ-C03)
SELECT h.codigo, h.tabla_afectada, h.id_registro, h.descripcion
FROM dq_hallazgo h
WHERE h.id_ejecucion = @id_diag AND h.codigo <> 'DQ-C03'
ORDER BY h.codigo, h.id_hallazgo;

-- 7. Control de originalidad: huella de las tablas al inicio y al final
SELECT i.esquema, COUNT(*) AS tablas, SUM(i.filas) AS filas,
       SUM(i.filas = f.filas AND i.huella = f.huella) AS tablas_sin_cambios
FROM dq_huella i
JOIN dq_huella f ON f.id_ejecucion = i.id_ejecucion AND f.momento = 'FIN'
                AND f.esquema = i.esquema AND f.tabla = i.tabla
WHERE i.id_ejecucion = @id_diag AND i.momento = 'INICIO'
GROUP BY i.esquema
ORDER BY i.esquema;
