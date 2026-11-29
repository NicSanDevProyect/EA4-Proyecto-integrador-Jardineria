# =====================================================================
# EA4 - Proyecto integrador Jardinería
# Ejecuta, en orden, los scripts de pruebas de calidad y de correcciones
# y exporta los resultados a la carpeta resultados/.
#
# Uso (PowerShell):
#   .\Ejecutar_Pruebas_Calidad.ps1 -Cnf "C:\ruta\fuera\del\repo\calidad.cnf"
#
# El archivo .cnf contiene las credenciales del usuario analista_calidad:
#   [client]
#   user=analista_calidad
#   password=********
#   host=127.0.0.1
# Debe guardarse FUERA del repositorio (los .cnf están en .gitignore).
# Requisito previo: scripts/00_Crear_Usuario_y_Esquema_Calidad.sql
# ejecutado con root en MySQL Workbench.
# =====================================================================
param(
    [Parameter(Mandatory = $true)][string]$Cnf,
    [string]$MySql = "C:\Program Files\MySQL\MySQL Server 8.4\bin\mysql.exe"
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [Text.Encoding]::UTF8   # leer la salida de mysql.exe con tildes
$base       = Split-Path -Parent $MyInvocation.MyCommand.Path
$raiz       = Split-Path -Parent $base
$resultados = Join-Path $base "resultados"
New-Item -ItemType Directory -Force $resultados | Out-Null

$scripts = @(
    "04_Pruebas_Calidad_Datos\scripts\01_Estructura_Calidad.sql",
    "04_Pruebas_Calidad_Datos\scripts\02_Catalogo_Pruebas.sql",
    "04_Pruebas_Calidad_Datos\scripts\03_Procedimientos_Calidad.sql",
    "04_Pruebas_Calidad_Datos\scripts\04_Ejecutar_Diagnostico.sql",
    "05_Mejoras_y_Correcciones\scripts\01_Vistas_Corregidas.sql",
    "05_Mejoras_y_Correcciones\scripts\02_Bitacora_Correcciones.sql",
    "05_Mejoras_y_Correcciones\scripts\03_Propuesta_Mejoras_ETL.sql",
    "04_Pruebas_Calidad_Datos\scripts\05_Ejecutar_Post_Correccion.sql"
)

foreach ($s in $scripts) {
    $ruta   = Join-Path $raiz $s
    $nombre = [IO.Path]::GetFileNameWithoutExtension($ruta)
    $salida = Join-Path $resultados ("salida_" + $nombre + ".txt")
    Write-Host "Ejecutando $s"
    cmd /c "`"$MySql`" --defaults-extra-file=`"$Cnf`" --default-character-set=utf8mb4 -t < `"$ruta`" > `"$salida`" 2>&1"
    if ($LASTEXITCODE -ne 0) { throw "Falló $s. Revise $salida" }
}

# Exportación de resultados a CSV (UTF-8)
function Export-Consulta([string]$archivo, [string]$sql) {
    $tsv = & $MySql "--defaults-extra-file=$Cnf" --default-character-set=utf8mb4 -B -e $sql calidad_jardineria
    $tsv | ConvertFrom-Csv -Delimiter "`t" |
        Export-Csv -Path (Join-Path $resultados $archivo) -NoTypeInformation -Encoding UTF8
    Write-Host "Exportado $archivo"
}

$diag = "(SELECT MAX(id_ejecucion) FROM dq_ejecucion WHERE fase = 'DIAGNOSTICO')"
$post = "(SELECT MAX(id_ejecucion) FROM dq_ejecucion WHERE fase = 'POST_CORRECCION')"

Export-Consulta "01_catalogo_pruebas.csv" "SELECT p.codigo, d.dimension, p.capa, p.tabla, p.descripcion, p.tipo, p.severidad, p.umbral, p.esperado, p.tratamiento FROM dq_prueba p JOIN dq_dimension d USING (id_dimension) ORDER BY p.orden"
Export-Consulta "02_resultados_diagnostico.csv" "SELECT r.codigo, p.descripcion, p.severidad, r.esperado, r.obtenido, r.resultado, r.duracion_ms FROM dq_resultado r JOIN dq_prueba p USING (codigo) WHERE r.id_ejecucion = $diag ORDER BY p.orden"
Export-Consulta "03_hallazgos_diagnostico.csv" "SELECT codigo, tabla_afectada, id_registro, descripcion FROM dq_hallazgo WHERE id_ejecucion = $diag ORDER BY codigo, id_hallazgo"
Export-Consulta "04_correcciones_aplicadas.csv" "SELECT codigo_regla, codigo_prueba, objeto, id_registro, campo, valor_original, valor_corregido, regla FROM dq_correccion ORDER BY codigo_regla, codigo_prueba, id_correccion"
Export-Consulta "05_resultados_post_correccion.csv" "SELECT r.codigo, p.descripcion, p.severidad, r.esperado, r.obtenido, r.resultado, r.duracion_ms FROM dq_resultado r JOIN dq_prueba p USING (codigo) WHERE r.id_ejecucion = $post ORDER BY p.orden"
Export-Consulta "06_comparacion_antes_despues.csv" "SELECT p.codigo, p.descripcion, a.obtenido AS antes, a.resultado AS resultado_antes, d.obtenido AS despues, d.resultado AS resultado_despues FROM dq_prueba p JOIN dq_resultado a ON a.codigo = p.codigo AND a.id_ejecucion = $diag JOIN dq_resultado d ON d.codigo = p.codigo AND d.id_ejecucion = $post ORDER BY p.orden"
Export-Consulta "07_huella_originalidad.csv" "SELECT id_ejecucion, momento, esquema, tabla, filas, huella FROM dq_huella ORDER BY id_ejecucion, momento DESC, esquema, tabla"
Export-Consulta "08_ejecuciones.csv" "SELECT id_ejecucion, fase, fecha_inicio, fecha_fin, usuario, pruebas, ok, advertencias, fallas FROM dq_ejecucion ORDER BY id_ejecucion"

Write-Host "Proceso terminado. Resultados en $resultados"
