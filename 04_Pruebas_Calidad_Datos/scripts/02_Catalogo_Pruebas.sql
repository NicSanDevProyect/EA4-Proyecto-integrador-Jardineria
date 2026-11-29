-- =====================================================================
-- EA4 - Proyecto integrador Jardinería
-- Script 02: Catálogo de pruebas de calidad de datos
-- Base de datos: calidad_jardineria
-- ---------------------------------------------------------------------
-- 64 pruebas agrupadas en 9 dimensiones de calidad y aplicadas a las
-- tres capas del proyecto: origen (jardineria), staging (staging) y
-- data mart (dm_jardineria).
--
-- Convenciones de las consultas guardadas:
--  * REGISTROS: devuelven las filas que incumplen la regla con tres
--    columnas (tabla_afectada, id_registro, descripcion).
--  * VALOR    : devuelven un número que se compara con "esperado".
--  * Dentro de las consultas los textos se escriben entre comillas
--    dobles (modo SQL por defecto de MySQL, sin ANSI_QUOTES).
--  * consulta_post se evalúa en la fase POST_CORRECCION sobre la capa
--    corregida (vistas v_* del script 05). Si es NULL se repite la
--    consulta original.
--  * Severidad Crítica/Alta -> FALLA; Media/Baja -> ADVERTENCIA.
-- =====================================================================

SET NAMES utf8mb4 COLLATE utf8mb4_spanish_ci;   -- colación común para comparar textos de las tres bases
USE calidad_jardineria;

-- Carga idempotente: si la prueba ya existe se actualiza (no se duplica
-- y se conservan los resultados históricos que la referencian).
INSERT INTO dq_prueba
  (codigo, orden, id_dimension, capa, tabla, descripcion, tipo, consulta, consulta_post,
   esperado, umbral, severidad, tratamiento)
VALUES
-- =====================================================================
-- 1. COMPLETITUD
-- =====================================================================
('DQ-C01', 101, 1, 'Origen', 'jardineria.pedido',
 'Pedidos sin líneas de detalle (no aparecen en la tabla de hechos)', 'REGISTROS',
 'SELECT "pedido", p.ID_pedido, CONCAT("Pedido ", p.estado, " del ", p.fecha_pedido, " sin líneas de detalle")
    FROM jardineria.pedido p
   WHERE NOT EXISTS (SELECT 1 FROM jardineria.detalle_pedido d WHERE d.ID_pedido = p.ID_pedido)',
 'SELECT "pedido", p.ID_pedido, "Pedido ausente de la capa corregida v_pedido_calidad"
    FROM jardineria.pedido p
   WHERE NOT EXISTS (SELECT 1 FROM calidad_jardineria.v_pedido_calidad v WHERE v.id_pedido = p.ID_pedido)',
 0, 0, 'Alta', 'COR-04: v_pedido_calidad incluye los pedidos sin detalle con 0 líneas'),

('DQ-C02', 102, 1, 'Origen', 'jardineria.producto',
 'Productos con precio de proveedor (costo) no informado: 0 o NULL', 'REGISTROS',
 'SELECT "producto", ID_producto, CONCAT(CodigoProducto, " - ", nombre, ": precio_proveedor = ", COALESCE(precio_proveedor, "NULL"))
    FROM jardineria.producto
   WHERE precio_proveedor IS NULL OR precio_proveedor = 0',
 'SELECT "v_hechos_ventas_corregido", id_detalle_pedido_origen, "Margen calculado con un costo desconocido"
    FROM calidad_jardineria.v_hechos_ventas_corregido
   WHERE costo_conocido = 0 AND (margen_bruto_corregido IS NOT NULL OR costo_total_corregido IS NOT NULL)',
 0, 0, 'Alta', 'COR-01: costo 0 se trata como desconocido (NULL) y el margen no se calcula'),

('DQ-C03', 103, 1, 'Origen', 'jardineria.producto',
 'Productos sin dimensiones informadas', 'REGISTROS',
 'SELECT "producto", ID_producto, CONCAT(CodigoProducto, " - ", nombre, ": dimensiones vacías")
    FROM jardineria.producto
   WHERE dimensiones IS NULL OR TRIM(dimensiones) = ""',
 'SELECT "dim_producto", id_producto_origen, "Dimensiones nulas o vacías en el data mart"
    FROM dm_jardineria.dim_producto
   WHERE dimensiones IS NULL OR TRIM(dimensiones) = ""',
 0, 0, 'Baja', 'EA3: el valor vacío se reemplaza por "No informado"'),

('DQ-C04', 104, 1, 'Origen', 'jardineria.cliente',
 'Clientes sin representante de ventas asignado', 'REGISTROS',
 'SELECT "cliente", ID_cliente, CONCAT(nombre_cliente, ": sin representante de ventas")
    FROM jardineria.cliente
   WHERE ID_empleado_rep_ventas IS NULL',
 NULL, 0, 0, 'Alta', NULL),

('DQ-C05', 105, 1, 'Data mart', 'dm_jardineria.dim_tiempo',
 'Días faltantes en el calendario de dim_tiempo', 'VALOR',
 'SELECT DATEDIFF(MAX(fecha), MIN(fecha)) + 1 - COUNT(*) FROM dm_jardineria.dim_tiempo',
 NULL, 0, 0, 'Media', NULL),

('DQ-C06', 106, 1, 'Data mart', 'dm_jardineria.dim_tiempo',
 'Fechas de pedido sin día correspondiente en dim_tiempo', 'REGISTROS',
 'SELECT "pedido", p.ID_pedido, CONCAT("Fecha ", p.fecha_pedido, " fuera del calendario")
    FROM jardineria.pedido p
    LEFT JOIN dm_jardineria.dim_tiempo t ON t.fecha = p.fecha_pedido
   WHERE t.id_tiempo IS NULL',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-C07', 107, 1, 'Data mart', 'dm_jardineria.dim_*',
 'Atributos obligatorios nulos o vacíos en las dimensiones', 'REGISTROS',
 'SELECT "dim_cliente", id_cliente_origen, "Nombre, teléfono, ciudad o país vacío"
    FROM dm_jardineria.dim_cliente
   WHERE COALESCE(TRIM(nombre_cliente), "") = "" OR COALESCE(TRIM(telefono), "") = ""
      OR COALESCE(TRIM(ciudad), "") = "" OR COALESCE(TRIM(pais), "") = ""
  UNION ALL
  SELECT "dim_producto", id_producto_origen, "Nombre o categoría vacío"
    FROM dm_jardineria.dim_producto
   WHERE COALESCE(TRIM(nombre_producto), "") = "" OR COALESCE(TRIM(nombre_categoria), "") = ""
  UNION ALL
  SELECT "dim_empleado", id_empleado_origen, "Nombre o correo vacío"
    FROM dm_jardineria.dim_empleado
   WHERE COALESCE(TRIM(nombre_completo), "") = "" OR COALESCE(TRIM(email), "") = ""
  UNION ALL
  SELECT "dim_oficina", id_oficina_origen, "Ciudad o país vacío"
    FROM dm_jardineria.dim_oficina
   WHERE COALESCE(TRIM(ciudad), "") = "" OR COALESCE(TRIM(pais), "") = ""',
 NULL, 0, 0, 'Alta', NULL),

-- =====================================================================
-- 2. UNICIDAD
-- =====================================================================
('DQ-U01', 201, 2, 'Origen', 'jardineria.detalle_pedido',
 'Líneas de pedido duplicadas (mismo pedido, producto, cantidad, precio y línea)', 'REGISTROS',
 'SELECT "detalle_pedido", d.ID_detalle_pedido, CONCAT("Repite la línea ", d.numero_linea, " del pedido ", d.ID_pedido, " (producto ", d.ID_producto, ")")
    FROM jardineria.detalle_pedido d
   WHERE EXISTS (SELECT 1 FROM jardineria.detalle_pedido o
                  WHERE o.ID_pedido = d.ID_pedido AND o.ID_producto = d.ID_producto
                    AND o.cantidad = d.cantidad AND o.precio_unidad = d.precio_unidad
                    AND o.numero_linea <=> d.numero_linea
                    AND o.ID_detalle_pedido < d.ID_detalle_pedido)',
 'SELECT "hechos_ventas", MIN(h.id_detalle_pedido_origen), CONCAT("Línea duplicada del pedido ", h.id_pedido, " en hechos")
    FROM dm_jardineria.hechos_ventas h
    JOIN staging.stg_detalle_pedido s ON s.id_detalle_pedido = h.id_detalle_pedido_origen
   GROUP BY h.id_pedido, s.id_producto, h.cantidad, h.precio_unitario, s.numero_linea
  HAVING COUNT(*) > 1',
 0, 0, 'Alta', 'EA3: la repetición se excluye del data mart y se registra en etl_rechazo'),

('DQ-U02', 202, 2, 'Origen', 'jardineria.detalle_pedido',
 'Número de línea repetido dentro de un pedido con productos distintos', 'REGISTROS',
 'SELECT "detalle_pedido", d.ID_detalle_pedido, CONCAT("Pedido ", d.ID_pedido, ": la línea ", d.numero_linea, " se repite con el producto ", d.ID_producto)
    FROM jardineria.detalle_pedido d
   WHERE EXISTS (SELECT 1 FROM jardineria.detalle_pedido o
                  WHERE o.ID_pedido = d.ID_pedido AND o.numero_linea = d.numero_linea
                    AND o.ID_producto <> d.ID_producto
                    AND o.ID_detalle_pedido < d.ID_detalle_pedido)',
 'SELECT "v_hechos_ventas_corregido", MIN(id_detalle_pedido_origen), CONCAT("Pedido ", id_pedido, ": número de línea repetido")
    FROM calidad_jardineria.v_hechos_ventas_corregido
   GROUP BY id_pedido, numero_linea_corregido
  HAVING COUNT(*) > 1',
 0, 0, 'Media', 'COR-02: renumeración consecutiva de las líneas de cada pedido'),

('DQ-U03', 203, 2, 'Origen', 'jardineria.cliente',
 'Posibles clientes duplicados (mismo nombre, teléfono y ciudad)', 'REGISTROS',
 'SELECT "cliente", c.ID_cliente, CONCAT(c.nombre_cliente, ": coincide con un cliente anterior")
    FROM jardineria.cliente c
   WHERE EXISTS (SELECT 1 FROM jardineria.cliente o
                  WHERE o.nombre_cliente = c.nombre_cliente AND o.telefono = c.telefono
                    AND o.ciudad = c.ciudad AND o.ID_cliente < c.ID_cliente)',
 'SELECT "dim_cliente", id_cliente_origen, "Duplicado sin cliente consolidado"
    FROM dm_jardineria.dim_cliente
   WHERE posible_duplicado = 1 AND id_cliente_consolidado_origen = id_cliente_origen',
 0, 0, 'Media', 'EA3: id_cliente_consolidado_origen apunta al cliente original'),

('DQ-U04', 204, 2, 'Origen', 'jardineria.producto',
 'Códigos de producto repetidos', 'REGISTROS',
 'SELECT "producto", MIN(ID_producto), CONCAT("Código ", CodigoProducto, " repetido ", COUNT(*), " veces")
    FROM jardineria.producto GROUP BY CodigoProducto HAVING COUNT(*) > 1',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-U05', 205, 2, 'Origen', 'jardineria.pago',
 'Identificadores de transacción de pago repetidos', 'REGISTROS',
 'SELECT "pago", MIN(ID_pago), CONCAT("Transacción ", id_transaccion, " repetida ", COUNT(*), " veces")
    FROM jardineria.pago GROUP BY id_transaccion HAVING COUNT(*) > 1',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-U06', 206, 2, 'Origen', 'jardineria.empleado',
 'Correos electrónicos de empleado repetidos', 'REGISTROS',
 'SELECT "empleado", MIN(ID_empleado), CONCAT("Correo ", MIN(email), " repetido ", COUNT(*), " veces")
    FROM jardineria.empleado GROUP BY LOWER(TRIM(email)) HAVING COUNT(*) > 1',
 NULL, 0, 0, 'Media', NULL),

('DQ-U07', 207, 2, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Líneas de origen cargadas más de una vez en la tabla de hechos', 'REGISTROS',
 'SELECT "hechos_ventas", id_detalle_pedido_origen, CONCAT("Cargada ", COUNT(*), " veces")
    FROM dm_jardineria.hechos_ventas GROUP BY id_detalle_pedido_origen HAVING COUNT(*) > 1',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-U08', 208, 2, 'Data mart', 'dm_jardineria.dim_*',
 'Claves de negocio repetidas en las dimensiones', 'REGISTROS',
 'SELECT "dim_producto", id_producto_origen, "Clave de origen repetida" FROM dm_jardineria.dim_producto GROUP BY id_producto_origen HAVING COUNT(*) > 1
  UNION ALL
  SELECT "dim_cliente", id_cliente_origen, "Clave de origen repetida" FROM dm_jardineria.dim_cliente GROUP BY id_cliente_origen HAVING COUNT(*) > 1
  UNION ALL
  SELECT "dim_empleado", id_empleado_origen, "Clave de origen repetida" FROM dm_jardineria.dim_empleado GROUP BY id_empleado_origen HAVING COUNT(*) > 1
  UNION ALL
  SELECT "dim_oficina", id_oficina_origen, "Clave de origen repetida" FROM dm_jardineria.dim_oficina GROUP BY id_oficina_origen HAVING COUNT(*) > 1
  UNION ALL
  SELECT "dim_tiempo", fecha, "Fecha repetida" FROM dm_jardineria.dim_tiempo GROUP BY fecha HAVING COUNT(*) > 1
  UNION ALL
  SELECT "dim_estado_pedido", estado, "Estado repetido" FROM dm_jardineria.dim_estado_pedido GROUP BY estado HAVING COUNT(*) > 1',
 NULL, 0, 0, 'Crítica', NULL),

-- =====================================================================
-- 3. VALIDEZ
-- =====================================================================
('DQ-V01', 301, 3, 'Origen', 'jardineria.detalle_pedido',
 'Cantidades o precios unitarios no positivos', 'REGISTROS',
 'SELECT "detalle_pedido", ID_detalle_pedido, CONCAT("cantidad = ", cantidad, ", precio_unidad = ", precio_unidad)
    FROM jardineria.detalle_pedido WHERE cantidad <= 0 OR precio_unidad <= 0',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-V02', 302, 3, 'Origen', 'jardineria.producto',
 'Precio de venta no positivo o existencias negativas', 'REGISTROS',
 'SELECT "producto", ID_producto, CONCAT("precio_venta = ", precio_venta, ", stock = ", cantidad_en_stock)
    FROM jardineria.producto WHERE precio_venta <= 0 OR cantidad_en_stock < 0',
 NULL, 0, 0, 'Alta', NULL),

('DQ-V03', 303, 3, 'Origen', 'jardineria.pedido',
 'Estado de pedido fuera del dominio (Entregado, Pendiente, Rechazado)', 'REGISTROS',
 'SELECT "pedido", ID_pedido, CONCAT("Estado no válido: ", estado)
    FROM jardineria.pedido WHERE estado NOT IN ("Entregado", "Pendiente", "Rechazado")',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-V04', 304, 3, 'Origen', 'jardineria.pago',
 'Forma de pago fuera del dominio (PayPal, Transferencia, Cheque)', 'REGISTROS',
 'SELECT "pago", ID_pago, CONCAT("Forma de pago no válida: ", forma_pago)
    FROM jardineria.pago WHERE forma_pago NOT IN ("PayPal", "Transferencia", "Cheque")',
 NULL, 0, 0, 'Media', NULL),

('DQ-V05', 305, 3, 'Origen', 'jardineria.empleado',
 'Correo electrónico de empleado con formato inválido', 'REGISTROS',
 'SELECT "empleado", ID_empleado, CONCAT("Correo no válido: ", email)
    FROM jardineria.empleado WHERE email NOT REGEXP "^[^@ ]+@[^@ ]+[.][A-Za-z]{2,}$"',
 NULL, 0, 0, 'Media', NULL),

('DQ-V06', 306, 3, 'Origen', 'jardineria.pedido / pago',
 'Fechas fuera del rango válido (antes de 2000 o posteriores a la fecha actual)', 'REGISTROS',
 'SELECT "pedido", ID_pedido, CONCAT("Fechas fuera de rango: ", fecha_pedido, " / ", fecha_esperada, " / ", COALESCE(fecha_entrega, "-"))
    FROM jardineria.pedido
   WHERE fecha_pedido < "2000-01-01" OR fecha_pedido > CURDATE()
      OR fecha_esperada < "2000-01-01" OR fecha_entrega > CURDATE()
  UNION ALL
  SELECT "pago", ID_pago, CONCAT("Fecha de pago fuera de rango: ", fecha_pago)
    FROM jardineria.pago WHERE fecha_pago < "2000-01-01" OR fecha_pago > CURDATE()',
 NULL, 0, 0, 'Alta', NULL),

('DQ-V07', 307, 3, 'Origen', 'jardineria.cliente',
 'Límite de crédito nulo o negativo', 'REGISTROS',
 'SELECT "cliente", ID_cliente, CONCAT(nombre_cliente, ": límite = ", COALESCE(limite_credito, "NULL"))
    FROM jardineria.cliente WHERE limite_credito IS NULL OR limite_credito < 0',
 NULL, 0, 0, 'Media', NULL),

('DQ-V08', 308, 3, 'Data mart', 'dm_jardineria.dim_cliente',
 'Teléfonos de cliente que no cumplen la longitud del país', 'REGISTROS',
 'SELECT "dim_cliente", id_cliente_origen, CONCAT(nombre_cliente, ": ", telefono, " (", pais, ")")
    FROM dm_jardineria.dim_cliente WHERE telefono_valido = 0',
 'SELECT "v_dim_cliente_corregido", id_cliente_origen, "Teléfono inválido sin marca de verificación"
    FROM calidad_jardineria.v_dim_cliente_corregido
   WHERE telefono_valido = 0 AND telefono_estado <> "Requiere verificación"',
 0, 0, 'Media', 'COR-05: el teléfono se marca como "Requiere verificación" (no se inventan dígitos)'),

('DQ-V09', 309, 3, 'Staging', 'staging.stg_cliente / stg_oficina',
 'Países sin estandarizar (no existen en el catálogo ref_pais)', 'REGISTROS',
 'SELECT "stg_cliente", c.id_cliente, CONCAT("País no estandarizado: ", c.pais)
    FROM staging.stg_cliente c LEFT JOIN staging.ref_pais r ON r.pais = c.pais WHERE r.pais IS NULL
  UNION ALL
  SELECT "stg_oficina", o.id_oficina, CONCAT("País no estandarizado: ", o.pais)
    FROM staging.stg_oficina o LEFT JOIN staging.ref_pais r ON r.pais = o.pais WHERE r.pais IS NULL',
 NULL, 0, 0, 'Alta', NULL),

('DQ-V10', 310, 3, 'Origen', 'jardineria.producto / cliente',
 'Textos con caracteres mal codificados (mojibake)', 'REGISTROS',
 'SELECT "producto", ID_producto, CONCAT("Texto mal codificado: ", nombre)
    FROM jardineria.producto WHERE nombre REGEXP "Ã|Â"
  UNION ALL
  SELECT "cliente", ID_cliente, CONCAT("Texto mal codificado: ", nombre_cliente)
    FROM jardineria.cliente WHERE CONCAT(nombre_cliente, COALESCE(nombre_contacto, "")) REGEXP "Ã|Â"',
 'SELECT "dim_producto", id_producto_origen, CONCAT("Texto mal codificado: ", nombre_producto)
    FROM dm_jardineria.dim_producto WHERE nombre_producto REGEXP "Ã|Â"
  UNION ALL
  SELECT "dim_cliente", id_cliente_origen, CONCAT("Texto mal codificado: ", nombre_cliente)
    FROM dm_jardineria.dim_cliente WHERE CONCAT(nombre_cliente, nombre_contacto) REGEXP "Ã|Â"',
 0, 0, 'Baja', 'EA3: limpieza de codificación con ref_codificacion'),

('DQ-V11', 311, 3, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Medidas de la tabla de hechos fuera de rango', 'REGISTROS',
 'SELECT "hechos_ventas", id_detalle_pedido_origen, CONCAT("cantidad = ", cantidad, ", precio = ", precio_unitario, ", importe = ", importe_venta)
    FROM dm_jardineria.hechos_ventas
   WHERE cantidad <= 0 OR precio_unitario <= 0 OR importe_venta <= 0 OR costo_total < 0',
 NULL, 0, 0, 'Crítica', NULL),

-- =====================================================================
-- 4. CONSISTENCIA (reglas del negocio)
-- =====================================================================
('DQ-N01', 401, 4, 'Origen', 'jardineria.pedido',
 'Fecha esperada anterior a la fecha del pedido', 'REGISTROS',
 'SELECT "pedido", ID_pedido, CONCAT("Pedido ", fecha_pedido, ", esperada ", fecha_esperada)
    FROM jardineria.pedido WHERE fecha_esperada < fecha_pedido',
 'SELECT "v_pedido_calidad", id_pedido, "Inconsistencia sin marca de revisión"
    FROM calidad_jardineria.v_pedido_calidad WHERE fecha_esperada < fecha_pedido AND requiere_revision = 0',
 0, 0, 'Alta', 'COR-03: el pedido se marca para revisión'),

('DQ-N02', 402, 4, 'Origen', 'jardineria.pedido',
 'Fecha de entrega anterior a la fecha del pedido', 'REGISTROS',
 'SELECT "pedido", ID_pedido, CONCAT("Pedido ", fecha_pedido, ", entrega ", fecha_entrega)
    FROM jardineria.pedido WHERE fecha_entrega < fecha_pedido',
 'SELECT "v_pedido_calidad", id_pedido, "Fecha de entrega imposible sin corregir"
    FROM calidad_jardineria.v_pedido_calidad
   WHERE fecha_entrega_valida < fecha_pedido OR (fecha_entrega_original < fecha_pedido AND requiere_revision = 0)
  UNION ALL
  SELECT "v_hechos_ventas_corregido", id_detalle_pedido_origen, "Días de entrega negativos"
    FROM calidad_jardineria.v_hechos_ventas_corregido WHERE dias_entrega_corregido < 0',
 0, 0, 'Alta', 'COR-03: la fecha de entrega imposible se anula (NULL) y el pedido se marca para revisión'),

('DQ-N03', 403, 4, 'Origen', 'jardineria.pedido',
 'Pedido entregado sin fecha de entrega', 'REGISTROS',
 'SELECT "pedido", ID_pedido, "Estado Entregado sin fecha de entrega"
    FROM jardineria.pedido WHERE estado = "Entregado" AND fecha_entrega IS NULL',
 'SELECT "v_pedido_calidad", id_pedido, "Inconsistencia sin marca de revisión"
    FROM calidad_jardineria.v_pedido_calidad
   WHERE estado = "Entregado" AND fecha_entrega_original IS NULL AND requiere_revision = 0',
 0, 0, 'Alta', 'COR-03: el pedido se marca para revisión'),

('DQ-N04', 404, 4, 'Origen', 'jardineria.pedido',
 'Pedido pendiente con fecha de entrega registrada', 'REGISTROS',
 'SELECT "pedido", ID_pedido, CONCAT("Pendiente con entrega el ", fecha_entrega)
    FROM jardineria.pedido WHERE estado = "Pendiente" AND fecha_entrega IS NOT NULL',
 'SELECT "v_pedido_calidad", id_pedido, "Inconsistencia sin marca de revisión"
    FROM calidad_jardineria.v_pedido_calidad
   WHERE estado = "Pendiente" AND fecha_entrega_original IS NOT NULL AND requiere_revision = 0',
 0, 0, 'Media', 'COR-03: el pedido se marca para revisión'),

('DQ-N05', 405, 4, 'Origen', 'jardineria.pedido',
 'Pedido rechazado con fecha de entrega registrada', 'REGISTROS',
 'SELECT "pedido", ID_pedido, CONCAT("Rechazado con entrega el ", fecha_entrega)
    FROM jardineria.pedido WHERE estado = "Rechazado" AND fecha_entrega IS NOT NULL',
 'SELECT "v_pedido_calidad", id_pedido, "Inconsistencia sin marca de revisión"
    FROM calidad_jardineria.v_pedido_calidad
   WHERE estado = "Rechazado" AND fecha_entrega_original IS NOT NULL AND requiere_revision = 0',
 0, 0, 'Media', 'COR-03: el pedido se marca para revisión'),

('DQ-N06', 406, 4, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Líneas vendidas por debajo del costo (margen negativo)', 'REGISTROS',
 'SELECT "hechos_ventas", id_detalle_pedido_origen, CONCAT("Pedido ", id_pedido, ": margen ", margen_bruto)
    FROM dm_jardineria.hechos_ventas WHERE margen_bruto < 0',
 'SELECT "v_hechos_ventas_corregido", id_detalle_pedido_origen, "Venta bajo costo sin alerta"
    FROM calidad_jardineria.v_hechos_ventas_corregido
   WHERE margen_bruto_corregido < 0 AND venta_bajo_costo = 0',
 0, 0, 'Media', 'COR-08: alerta venta_bajo_costo para el seguimiento comercial'),

('DQ-N07', 407, 4, 'Origen', 'jardineria.producto',
 'Costo del proveedor mayor que el precio de venta de catálogo', 'REGISTROS',
 'SELECT "producto", ID_producto, CONCAT(CodigoProducto, ": costo ", precio_proveedor, " > venta ", precio_venta)
    FROM jardineria.producto WHERE precio_proveedor > precio_venta',
 NULL, 0, 0, 'Alta', NULL),

('DQ-N08', 408, 4, 'Origen', 'jardineria.cliente / pedido',
 'Clientes con pedidos pendientes por encima de su límite de crédito', 'REGISTROS',
 'SELECT "cliente", c.ID_cliente, CONCAT(c.nombre_cliente, ": pendiente ", x.pendiente, " > límite ", c.limite_credito)
    FROM jardineria.cliente c
    JOIN (SELECT p.ID_cliente, SUM(d.cantidad * d.precio_unidad) AS pendiente
            FROM jardineria.pedido p JOIN jardineria.detalle_pedido d ON d.ID_pedido = p.ID_pedido
           WHERE p.estado = "Pendiente" GROUP BY p.ID_cliente) x ON x.ID_cliente = c.ID_cliente
   WHERE x.pendiente > c.limite_credito',
 'SELECT "v_cartera_cliente", id_cliente_origen, "Exceso de crédito sin alerta"
    FROM calidad_jardineria.v_cartera_cliente
   WHERE total_pendiente > limite_credito AND excede_credito = 0',
 0, 0, 'Media', 'COR-06: alerta excede_credito en la vista de cartera'),

('DQ-N09', 409, 4, 'Origen', 'jardineria.pago / pedido',
 'Clientes que pagaron más de lo comprado en pedidos no rechazados', 'REGISTROS',
 'SELECT "cliente", c.ID_cliente, CONCAT(c.nombre_cliente, ": pagado ", COALESCE(g.pagado, 0), " > comprado ", COALESCE(v.vendido, 0))
    FROM jardineria.cliente c
    LEFT JOIN (SELECT ID_cliente, SUM(total) AS pagado FROM jardineria.pago GROUP BY ID_cliente) g ON g.ID_cliente = c.ID_cliente
    LEFT JOIN (SELECT p.ID_cliente, SUM(d.cantidad * d.precio_unidad) AS vendido
                 FROM jardineria.pedido p JOIN jardineria.detalle_pedido d ON d.ID_pedido = p.ID_pedido
                WHERE p.estado <> "Rechazado" GROUP BY p.ID_cliente) v ON v.ID_cliente = c.ID_cliente
   WHERE COALESCE(g.pagado, 0) > COALESCE(v.vendido, 0)',
 'SELECT "v_cartera_cliente", id_cliente_origen, "Saldo a favor no identificado"
    FROM calidad_jardineria.v_cartera_cliente
   WHERE total_pagado > total_vendido AND situacion <> "Saldo a favor del cliente"',
 0, 0, 'Alta', 'COR-06: vista de cartera que concilia ventas y pagos por cliente'),

('DQ-N10', 410, 4, 'Origen', 'jardineria.pago',
 'Pagos de clientes que no tienen pedidos', 'REGISTROS',
 'SELECT "pago", g.ID_pago, CONCAT("Cliente ", g.ID_cliente, " sin pedidos")
    FROM jardineria.pago g
   WHERE NOT EXISTS (SELECT 1 FROM jardineria.pedido p WHERE p.ID_cliente = g.ID_cliente)',
 NULL, 0, 0, 'Alta', NULL),

('DQ-N11', 411, 4, 'Origen', 'jardineria.empleado',
 'Jerarquía de empleados inválida (jefe de sí mismo o más de un director)', 'REGISTROS',
 'SELECT "empleado", ID_empleado, "Es jefe de sí mismo"
    FROM jardineria.empleado WHERE ID_jefe = ID_empleado
  UNION ALL
  SELECT "empleado", "raíz", CONCAT(COUNT(*), " empleados sin jefe")
    FROM jardineria.empleado WHERE ID_jefe IS NULL HAVING COUNT(*) <> 1',
 NULL, 0, 0, 'Alta', NULL),

('DQ-N12', 412, 4, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Precio cobrado superior al precio de lista (recargo)', 'REGISTROS',
 'SELECT "hechos_ventas", id_detalle_pedido_origen, CONCAT("Cobrado ", precio_unitario, " > lista ", precio_lista)
    FROM dm_jardineria.hechos_ventas WHERE precio_unitario > precio_lista',
 'SELECT "v_hechos_ventas_corregido", id_detalle_pedido_origen, "Recargo sin clasificar"
    FROM calidad_jardineria.v_hechos_ventas_corregido
   WHERE precio_unitario > precio_lista AND tipo_precio <> "Recargo"',
 0, 0, 'Baja', 'COR-07: clasificación tipo_precio (Lista / Descuento / Recargo)'),

('DQ-N13', 413, 4, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Precio cobrado atípico: menos del 50 % o más del 150 % del precio de lista (posible error de registro)', 'REGISTROS',
 'SELECT "hechos_ventas", id_detalle_pedido_origen, CONCAT("Pedido ", id_pedido, ": cobrado ", precio_unitario, " vs. lista ", precio_lista, " (", ROUND(100 * precio_unitario / precio_lista), " %)")
    FROM dm_jardineria.hechos_ventas
   WHERE precio_unitario < 0.5 * precio_lista OR precio_unitario > 1.5 * precio_lista',
 'SELECT "v_hechos_ventas_corregido", id_detalle_pedido_origen, "Precio atípico sin marca o incluido en el margen"
    FROM calidad_jardineria.v_hechos_ventas_corregido
   WHERE (precio_unitario < 0.5 * precio_lista OR precio_unitario > 1.5 * precio_lista)
     AND (precio_atipico = 0 OR incluir_en_margen = 1)',
 0, 0, 'Alta', 'COR-09: marca precio_atipico y exclusión del análisis de margen hasta verificar el precio'),

-- =====================================================================
-- 5. EXACTITUD (medidas calculadas)
-- =====================================================================
('DQ-E01', 501, 5, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Importe de venta distinto de cantidad x precio unitario', 'REGISTROS',
 'SELECT "hechos_ventas", id_detalle_pedido_origen, CONCAT("importe ", importe_venta, " <> ", cantidad * precio_unitario)
    FROM dm_jardineria.hechos_ventas WHERE importe_venta <> cantidad * precio_unitario',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-E02', 502, 5, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Margen bruto distinto de importe - costo', 'REGISTROS',
 'SELECT "hechos_ventas", id_detalle_pedido_origen, CONCAT("margen ", margen_bruto, " <> ", importe_venta - costo_total)
    FROM dm_jardineria.hechos_ventas WHERE margen_bruto <> importe_venta - costo_total',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-E03', 503, 5, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Costo total distinto de cantidad x precio de proveedor', 'REGISTROS',
 'SELECT "hechos_ventas", h.id_detalle_pedido_origen, CONCAT("costo ", h.costo_total, " <> ", h.cantidad * p.precio_proveedor)
    FROM dm_jardineria.hechos_ventas h JOIN dm_jardineria.dim_producto p ON p.id_producto = h.id_producto
   WHERE h.costo_total <> h.cantidad * p.precio_proveedor',
 NULL, 0, 0, 'Alta', NULL),

('DQ-E04', 504, 5, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Descuento distinto de cantidad x (precio de lista - precio cobrado)', 'REGISTROS',
 'SELECT "hechos_ventas", id_detalle_pedido_origen, CONCAT("descuento ", descuento, " <> ", cantidad * (precio_lista - precio_unitario))
    FROM dm_jardineria.hechos_ventas WHERE descuento <> cantidad * (precio_lista - precio_unitario)',
 NULL, 0, 0, 'Alta', NULL),

('DQ-E05', 505, 5, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Días de entrega distintos de la diferencia entre fechas', 'REGISTROS',
 'SELECT "hechos_ventas", h.id_detalle_pedido_origen, CONCAT("dias_entrega ", COALESCE(h.dias_entrega, "NULL"), " <> ", DATEDIFF(p.fecha_entrega, p.fecha_pedido))
    FROM dm_jardineria.hechos_ventas h JOIN staging.stg_pedido p ON p.id_pedido = h.id_pedido
   WHERE p.fecha_entrega >= p.fecha_pedido AND NOT (h.dias_entrega <=> DATEDIFF(p.fecha_entrega, p.fecha_pedido))',
 NULL, 0, 0, 'Media', NULL),

('DQ-E06', 506, 5, 'Data mart', 'dm_jardineria.dim_producto',
 'Margen unitario o porcentual mal calculado en dim_producto', 'REGISTROS',
 'SELECT "dim_producto", id_producto_origen, CONCAT("margen ", margen_unitario, " / ", margen_porcentaje, "%")
    FROM dm_jardineria.dim_producto
   WHERE margen_unitario <> precio_venta_lista - precio_proveedor
      OR ABS(margen_porcentaje - ROUND((precio_venta_lista - precio_proveedor) * 100 / precio_venta_lista, 2)) > 0.01',
 NULL, 0, 0, 'Media', NULL),

('DQ-E07', 507, 5, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Indicador de entrega a tiempo incoherente con las fechas', 'REGISTROS',
 'SELECT "hechos_ventas", h.id_detalle_pedido_origen, CONCAT("entregado_a_tiempo = ", COALESCE(h.entregado_a_tiempo, "NULL"))
    FROM dm_jardineria.hechos_ventas h JOIN staging.stg_pedido p ON p.id_pedido = h.id_pedido
   WHERE NOT (h.entregado_a_tiempo <=> IF(p.fecha_entrega IS NULL, NULL, p.fecha_entrega <= p.fecha_esperada))',
 NULL, 0, 0, 'Media', NULL),

-- =====================================================================
-- 6. INTEGRIDAD REFERENCIAL
-- =====================================================================
('DQ-I01', 601, 6, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Hechos sin dimensión asociada (las seis dimensiones, incluida dim_estado_pedido)', 'REGISTROS',
 'SELECT "hechos_ventas", h.id_detalle_pedido_origen, "Clave foránea sin dimensión"
    FROM dm_jardineria.hechos_ventas h
    LEFT JOIN dm_jardineria.dim_tiempo        t ON t.id_tiempo   = h.id_tiempo
    LEFT JOIN dm_jardineria.dim_producto      p ON p.id_producto = h.id_producto
    LEFT JOIN dm_jardineria.dim_cliente       c ON c.id_cliente  = h.id_cliente
    LEFT JOIN dm_jardineria.dim_empleado      e ON e.id_empleado = h.id_empleado
    LEFT JOIN dm_jardineria.dim_oficina       o ON o.id_oficina  = h.id_oficina
    LEFT JOIN dm_jardineria.dim_estado_pedido s ON s.id_estado   = h.id_estado
   WHERE t.id_tiempo IS NULL OR p.id_producto IS NULL OR c.id_cliente IS NULL
      OR e.id_empleado IS NULL OR o.id_oficina IS NULL OR s.id_estado IS NULL',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-I02', 602, 6, 'Staging', 'staging.stg_*',
 'Registros huérfanos entre las tablas de staging', 'REGISTROS',
 'SELECT "stg_detalle_pedido", d.id_detalle_pedido, "Pedido inexistente" FROM staging.stg_detalle_pedido d LEFT JOIN staging.stg_pedido p ON p.id_pedido = d.id_pedido WHERE p.id_pedido IS NULL
  UNION ALL
  SELECT "stg_detalle_pedido", d.id_detalle_pedido, "Producto inexistente" FROM staging.stg_detalle_pedido d LEFT JOIN staging.stg_producto p ON p.id_producto = d.id_producto WHERE p.id_producto IS NULL
  UNION ALL
  SELECT "stg_pedido", p.id_pedido, "Cliente inexistente" FROM staging.stg_pedido p LEFT JOIN staging.stg_cliente c ON c.id_cliente = p.id_cliente WHERE c.id_cliente IS NULL
  UNION ALL
  SELECT "stg_pago", g.id_pago, "Cliente inexistente" FROM staging.stg_pago g LEFT JOIN staging.stg_cliente c ON c.id_cliente = g.id_cliente WHERE c.id_cliente IS NULL
  UNION ALL
  SELECT "stg_cliente", c.id_cliente, "Representante inexistente" FROM staging.stg_cliente c LEFT JOIN staging.stg_empleado e ON e.id_empleado = c.id_empleado_rep_ventas WHERE c.id_empleado_rep_ventas IS NOT NULL AND e.id_empleado IS NULL
  UNION ALL
  SELECT "stg_empleado", e.id_empleado, "Oficina inexistente" FROM staging.stg_empleado e LEFT JOIN staging.stg_oficina o ON o.id_oficina = e.id_oficina WHERE o.id_oficina IS NULL
  UNION ALL
  SELECT "stg_empleado", e.id_empleado, "Jefe inexistente" FROM staging.stg_empleado e LEFT JOIN staging.stg_empleado j ON j.id_empleado = e.id_jefe WHERE e.id_jefe IS NOT NULL AND j.id_empleado IS NULL
  UNION ALL
  SELECT "stg_producto", p.id_producto, "Categoría inexistente" FROM staging.stg_producto p LEFT JOIN staging.stg_categoria_producto c ON c.id_categoria = p.id_categoria WHERE c.id_categoria IS NULL',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-I03', 603, 6, 'Origen', 'jardineria.*',
 'Registros huérfanos en la base de datos origen', 'REGISTROS',
 'SELECT "detalle_pedido", d.ID_detalle_pedido, "Pedido inexistente" FROM jardineria.detalle_pedido d LEFT JOIN jardineria.pedido p ON p.ID_pedido = d.ID_pedido WHERE p.ID_pedido IS NULL
  UNION ALL
  SELECT "detalle_pedido", d.ID_detalle_pedido, "Producto inexistente" FROM jardineria.detalle_pedido d LEFT JOIN jardineria.producto p ON p.ID_producto = d.ID_producto WHERE p.ID_producto IS NULL
  UNION ALL
  SELECT "pedido", p.ID_pedido, "Cliente inexistente" FROM jardineria.pedido p LEFT JOIN jardineria.cliente c ON c.ID_cliente = p.ID_cliente WHERE c.ID_cliente IS NULL
  UNION ALL
  SELECT "pago", g.ID_pago, "Cliente inexistente" FROM jardineria.pago g LEFT JOIN jardineria.cliente c ON c.ID_cliente = g.ID_cliente WHERE c.ID_cliente IS NULL
  UNION ALL
  SELECT "producto", p.ID_producto, "Categoría inexistente" FROM jardineria.producto p LEFT JOIN jardineria.Categoria_producto c ON c.Id_Categoria = p.Categoria WHERE c.Id_Categoria IS NULL',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-I04', 604, 6, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Líneas de staging que no llegaron a hechos ni quedaron registradas como rechazo', 'REGISTROS',
 'SELECT "stg_detalle_pedido", d.id_detalle_pedido, CONCAT("Línea del pedido ", d.id_pedido, " perdida en el ETL")
    FROM staging.stg_detalle_pedido d
   WHERE NOT EXISTS (SELECT 1 FROM dm_jardineria.hechos_ventas h WHERE h.id_detalle_pedido_origen = d.id_detalle_pedido)
     AND NOT EXISTS (SELECT 1 FROM staging.etl_rechazo r
                      WHERE r.id_registro + 0 = d.id_detalle_pedido
                        AND r.id_ejecucion = (SELECT MAX(id_ejecucion) FROM staging.etl_ejecucion))',
 NULL, 0, 0, 'Crítica', NULL),

-- =====================================================================
-- 7. CONCILIACIÓN ENTRE CAPAS
-- =====================================================================
('DQ-R01', 701, 7, 'Staging', 'jardineria -> staging',
 'Diferencia de filas entre origen y staging (suma de las 8 tablas)', 'VALOR',
 'SELECT ABS((SELECT COUNT(*) FROM jardineria.oficina)            - (SELECT COUNT(*) FROM staging.stg_oficina))
       + ABS((SELECT COUNT(*) FROM jardineria.empleado)           - (SELECT COUNT(*) FROM staging.stg_empleado))
       + ABS((SELECT COUNT(*) FROM jardineria.Categoria_producto) - (SELECT COUNT(*) FROM staging.stg_categoria_producto))
       + ABS((SELECT COUNT(*) FROM jardineria.producto)           - (SELECT COUNT(*) FROM staging.stg_producto))
       + ABS((SELECT COUNT(*) FROM jardineria.cliente)            - (SELECT COUNT(*) FROM staging.stg_cliente))
       + ABS((SELECT COUNT(*) FROM jardineria.pedido)             - (SELECT COUNT(*) FROM staging.stg_pedido))
       + ABS((SELECT COUNT(*) FROM jardineria.detalle_pedido)     - (SELECT COUNT(*) FROM staging.stg_detalle_pedido))
       + ABS((SELECT COUNT(*) FROM jardineria.pago)               - (SELECT COUNT(*) FROM staging.stg_pago))',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-R02', 702, 7, 'Data mart', 'jardineria -> dm_jardineria',
 'Líneas de origen - (hechos + rechazadas) en la última ejecución del ETL', 'VALOR',
 'SELECT (SELECT COUNT(*) FROM jardineria.detalle_pedido)
       - (SELECT COUNT(*) FROM dm_jardineria.hechos_ventas)
       - (SELECT COUNT(*) FROM staging.etl_rechazo WHERE id_ejecucion = (SELECT MAX(id_ejecucion) FROM staging.etl_ejecucion))',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-R03', 703, 7, 'Data mart', 'jardineria -> dm_jardineria',
 'Unidades de origen - (unidades en hechos + unidades rechazadas)', 'VALOR',
 'SELECT (SELECT SUM(cantidad) FROM jardineria.detalle_pedido)
       - (SELECT SUM(cantidad) FROM dm_jardineria.hechos_ventas)
       - (SELECT COALESCE(SUM(d.cantidad), 0) FROM staging.stg_detalle_pedido d
           WHERE d.id_detalle_pedido IN (SELECT r.id_registro + 0 FROM staging.etl_rechazo r
                                                     WHERE r.id_ejecucion = (SELECT MAX(id_ejecucion) FROM staging.etl_ejecucion)))',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-R04', 704, 7, 'Data mart', 'jardineria -> dm_jardineria',
 'Importe de origen - (importe en hechos + importe rechazado)', 'VALOR',
 'SELECT (SELECT SUM(cantidad * precio_unidad) FROM jardineria.detalle_pedido)
       - (SELECT SUM(importe_venta) FROM dm_jardineria.hechos_ventas)
       - (SELECT COALESCE(SUM(d.importe), 0) FROM staging.stg_detalle_pedido d
           WHERE d.id_detalle_pedido IN (SELECT r.id_registro + 0 FROM staging.etl_rechazo r
                                                     WHERE r.id_ejecucion = (SELECT MAX(id_ejecucion) FROM staging.etl_ejecucion)))',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-R05', 705, 7, 'Staging', 'jardineria -> staging',
 'Total pagado: diferencia entre origen y staging', 'VALOR',
 'SELECT (SELECT SUM(total) FROM jardineria.pago) - (SELECT SUM(total) FROM staging.stg_pago)',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-R06', 706, 7, 'Data mart', 'jardineria -> dm_jardineria',
 'Registros de dimensiones: diferencia entre origen y data mart (productos, clientes, empleados, oficinas)', 'VALOR',
 'SELECT ABS((SELECT COUNT(*) FROM jardineria.producto) - (SELECT COUNT(*) FROM dm_jardineria.dim_producto))
       + ABS((SELECT COUNT(*) FROM jardineria.cliente)  - (SELECT COUNT(*) FROM dm_jardineria.dim_cliente))
       + ABS((SELECT COUNT(*) FROM jardineria.empleado) - (SELECT COUNT(*) FROM dm_jardineria.dim_empleado))
       + ABS((SELECT COUNT(*) FROM jardineria.oficina)  - (SELECT COUNT(*) FROM dm_jardineria.dim_oficina))',
 NULL, 0, 0, 'Alta', NULL),

('DQ-R07', 707, 7, 'Data mart', 'jardineria -> dm_jardineria',
 'Pedidos con detalle en el origen - pedidos distintos en hechos', 'VALOR',
 'SELECT (SELECT COUNT(DISTINCT ID_pedido) FROM jardineria.detalle_pedido)
       - (SELECT COUNT(DISTINCT id_pedido) FROM dm_jardineria.hechos_ventas)',
 NULL, 0, 0, 'Alta', NULL),

-- =====================================================================
-- 8. OPORTUNIDAD
-- =====================================================================
('DQ-T01', 801, 8, 'Staging', 'staging.etl_ejecucion',
 'La última ejecución del proceso ETL terminó en estado OK (1 = sí)', 'VALOR',
 'SELECT COALESCE((SELECT estado = "OK" FROM staging.etl_ejecucion ORDER BY id_ejecucion DESC LIMIT 1), 0)',
 NULL, 1, 0, 'Alta', NULL),

('DQ-T02', 802, 8, 'Staging', 'staging.etl_validacion',
 'Validaciones con falla en la última ejecución del ETL', 'VALOR',
 'SELECT COUNT(*) FROM staging.etl_validacion
   WHERE resultado <> "OK" AND id_ejecucion = (SELECT MAX(id_ejecucion) FROM staging.etl_ejecucion)',
 NULL, 0, 0, 'Alta', NULL),

('DQ-T03', 803, 8, 'Data mart', 'dm_jardineria.hechos_ventas',
 'Hechos cargados por una ejecución distinta de la última (datos desactualizados)', 'VALOR',
 'SELECT COUNT(*) FROM dm_jardineria.hechos_ventas
   WHERE id_ejecucion <> (SELECT MAX(id_ejecucion) FROM staging.etl_ejecucion)',
 NULL, 0, 0, 'Media', NULL),

-- =====================================================================
-- 9. ORIGINALIDAD (se evalúan al final, después de la huella FIN)
-- =====================================================================
('DQ-O01', 901, 9, 'Todas', 'jardineria, staging, dm_jardineria',
 'Tablas originales que cambiaron durante la ejecución de las pruebas (huella INICIO vs. FIN)', 'VALOR',
 'SELECT COUNT(*) FROM calidad_jardineria.dq_huella i
    LEFT JOIN calidad_jardineria.dq_huella f
           ON f.id_ejecucion = i.id_ejecucion AND f.momento = "FIN"
          AND f.esquema = i.esquema AND f.tabla = i.tabla
   WHERE i.id_ejecucion = @dq_id_ejecucion AND i.momento = "INICIO"
     AND (f.id_huella IS NULL OR f.filas <> i.filas OR f.huella <> i.huella)',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-O02', 902, 9, 'Todas', 'jardineria, staging, dm_jardineria',
 'Tablas originales distintas de la línea base (primera ejecución de las pruebas)', 'VALOR',
 'SELECT COUNT(*) FROM calidad_jardineria.dq_huella b
    LEFT JOIN calidad_jardineria.dq_huella f
           ON f.id_ejecucion = @dq_id_ejecucion AND f.momento = "FIN"
          AND f.esquema = b.esquema AND f.tabla = b.tabla
   WHERE b.id_ejecucion = (SELECT MIN(id_ejecucion) FROM calidad_jardineria.dq_ejecucion) AND b.momento = "INICIO"
     AND (f.id_huella IS NULL OR f.filas <> b.filas OR f.huella <> b.huella)',
 NULL, 0, 0, 'Crítica', NULL),

('DQ-O03', 903, 9, 'Todas', 'information_schema',
 'Objetos de calidad (dq_ / v_) creados fuera del esquema calidad_jardineria', 'VALOR',
 'SELECT COUNT(*) FROM information_schema.tables
   WHERE table_schema IN ("jardineria", "staging", "dm_jardineria")
     AND (table_name LIKE "dq\\_%" OR table_name LIKE "v\\_%")',
 NULL, 0, 0, 'Media', NULL),

('DQ-O04', 904, 9, 'Todas', 'information_schema',
 'Permisos de escritura del usuario de pruebas sobre las bases originales', 'VALOR',
 'SELECT COUNT(*) FROM information_schema.schema_privileges
   WHERE grantee LIKE CONCAT("%", SUBSTRING_INDEX(CURRENT_USER(), "@", 1), "%")
     AND table_schema IN ("jardineria", "staging", "dm_jardineria")
     AND privilege_type NOT IN ("SELECT", "SHOW VIEW")',
 NULL, 0, 0, 'Crítica', NULL)
AS n
ON DUPLICATE KEY UPDATE
  orden = n.orden, id_dimension = n.id_dimension, capa = n.capa, tabla = n.tabla,
  descripcion = n.descripcion, tipo = n.tipo, consulta = n.consulta,
  consulta_post = n.consulta_post, esperado = n.esperado, umbral = n.umbral,
  severidad = n.severidad, tratamiento = n.tratamiento;

-- Resumen del catálogo
SELECT d.dimension, COUNT(*) AS pruebas,
       SUM(p.capa = 'Origen') AS origen, SUM(p.capa = 'Staging') AS staging,
       SUM(p.capa = 'Data mart') AS data_mart, SUM(p.capa = 'Todas') AS todas
FROM dq_prueba p
JOIN dq_dimension d ON d.id_dimension = p.id_dimension
GROUP BY d.id_dimension, d.dimension
ORDER BY d.id_dimension;
