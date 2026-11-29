-- =====================================================================
-- EA4 - Proyecto integrador Jardinería
-- Script 00: Usuario y esquema para las pruebas de calidad de datos
-- Motor: MySQL 8.4 (ejecutar en MySQL Workbench con el usuario root)
-- ---------------------------------------------------------------------
-- Criterio de diseño (control de originalidad):
--  * Las pruebas y las correcciones viven en un esquema propio,
--    calidad_jardineria. Las bases jardineria, staging y dm_jardineria
--    NO se modifican.
--  * El usuario analista_calidad solo tiene permiso de LECTURA sobre las
--    tres bases del proyecto, de modo que es imposible que las pruebas
--    alteren los valores originales. Solo puede escribir en
--    calidad_jardineria.
-- ANTES DE EJECUTAR: reemplace 'CambieEstaClave_2026' por una
-- contraseña propia. No guarde la contraseña en el repositorio.
-- =====================================================================

-- 1. Esquema de calidad de datos
CREATE DATABASE IF NOT EXISTS calidad_jardineria
  CHARACTER SET utf8mb4 COLLATE utf8mb4_spanish_ci;

-- 2. Usuario dedicado a las pruebas de calidad
CREATE USER IF NOT EXISTS 'analista_calidad'@'localhost'
  IDENTIFIED BY 'CambieEstaClave_2026';

-- 3. Permisos de solo lectura sobre las bases del proyecto
GRANT SELECT, SHOW VIEW ON jardineria.*    TO 'analista_calidad'@'localhost';
GRANT SELECT, SHOW VIEW ON staging.*       TO 'analista_calidad'@'localhost';
GRANT SELECT, SHOW VIEW ON dm_jardineria.* TO 'analista_calidad'@'localhost';

-- 4. Control total únicamente sobre el esquema de calidad
GRANT ALL PRIVILEGES ON calidad_jardineria.* TO 'analista_calidad'@'localhost';

FLUSH PRIVILEGES;

-- 5. Verificación
SHOW GRANTS FOR 'analista_calidad'@'localhost';
