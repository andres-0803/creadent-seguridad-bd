<#
.SYNOPSIS
    Instalador automático local de CreaDent para Windows (1 sola PC, sin VMs).
.DESCRIPTION
    Carga todos los scripts SQL (00a -> 07a -> 07b_fdw_local) en PostgreSQL local,
    verifica RLS/enmascaramiento/FDW, crea el entorno virtual app\venv e instala
    Flask y psycopg2-binary.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\setup_windows.ps1
    powershell -ExecutionPolicy Bypass -File .\setup_windows.ps1 -PgPort 5433
#>

[CmdletBinding()]
param(
    [string]$PgHost = "127.0.0.1",
    [string]$PgPort = "5432",
    [string]$PgUser = "postgres"
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$env:PGCLIENTENCODING = "UTF8"

$RootDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$SqlDir  = Join-Path $RootDir "sql"
$AppDir  = Join-Path $RootDir "app"
$VenvDir = Join-Path $AppDir "venv"

function Write-Step($msg) {
    Write-Host "`n==> $msg" -ForegroundColor Cyan
}

function Find-Psql {
    $cmd = Get-Command "psql" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $candidates = Get-ChildItem "C:\Program Files\PostgreSQL\*\bin\psql.exe" -ErrorAction SilentlyContinue |
        Sort-Object { [int]((Split-Path (Split-Path $_.FullName -Parent) -Leaf) -replace '\D','') } -Descending
    if ($candidates -and $candidates.Count -gt 0) {
        return $candidates[0].FullName
    }
    return $null
}

function Find-Python {
    $py = Get-Command "py" -ErrorAction SilentlyContinue
    if ($py) {
        try {
            $ver = & $py.Source -3 -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')" 2>$null
            if ($LASTEXITCODE -eq 0 -and $ver) {
                return @{ Cmd = $py.Source; Args = @("-3"); Version = $ver.Trim() }
            }
        } catch {}
    }

    $python = Get-Command "python" -ErrorAction SilentlyContinue
    if ($python) {
        try {
            $ver = & $python.Source -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')" 2>$null
            if ($LASTEXITCODE -eq 0 -and $ver) {
                return @{ Cmd = $python.Source; Args = @(); Version = $ver.Trim() }
            }
        } catch {}
    }
    return $null
}

Write-Host "==========================================================" -ForegroundColor Green
Write-Host "  CreaDent — Instalación Local Automática (Windows)" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Green

# 1. Localizar PostgreSQL (psql.exe) y Python 3.10+
$psqlExe = Find-Psql
if (-not $psqlExe) {
    Write-Error "No se encontró 'psql.exe'. Instala PostgreSQL (15+) desde https://www.postgresql.org/download/windows/ y vuelve a intentar."
}
Write-Host "PostgreSQL CLI: $psqlExe"

$pyInfo = Find-Python
if (-not $pyInfo) {
    Write-Error "No se encontró Python 3. Instala Python 3.10+ desde https://www.python.org/downloads/ marcando 'Add Python to PATH'."
}
$verParts = $pyInfo.Version.Split('.')
if ([int]$verParts[0] -lt 3 -or ([int]$verParts[0] -eq 3 -and [int]$verParts[1] -lt 10)) {
    Write-Error "Se requiere Python 3.10 o superior (detectado: $($pyInfo.Version))."
}
Write-Host "Python detectado: $($pyInfo.Cmd) $($pyInfo.Args -join ' ') (v$($pyInfo.Version))"

# 2. Solicitar contraseña de 'postgres' sin dejar secretos guardados
$secPass = Read-Host -Prompt "Ingresa la contraseña del usuario '$PgUser' en PostgreSQL (${PgHost}:${PgPort})" -AsSecureString
$bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secPass)
$plainPass = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
[System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)

if ([string]::IsNullOrWhiteSpace($plainPass)) {
    Write-Error "La contraseña de '$PgUser' no puede estar vacía."
}

$env:PGPASSWORD = $plainPass

try {
    Write-Step "[1/4] Verificando conexión con PostgreSQL (${PgHost}:${PgPort})..."
    & $psqlExe -h $PgHost -p $PgPort -U $PgUser -d postgres -v ON_ERROR_STOP=1 -c "SELECT version();"
    if ($LASTEXITCODE -ne 0) {
        throw "No se pudo conectar a PostgreSQL. Revisa que el servicio esté iniciado, el puerto ($PgPort) y la contraseña."
    }

    function Invoke-SqlFile([string]$Database, [string]$FileName) {
        $fullPath = Join-Path $SqlDir $FileName
        if (-not (Test-Path $fullPath)) {
            throw "No se encontró el archivo SQL: $fullPath"
        }
        Write-Host "  -> Ejecutando $FileName en '$Database'..."
        & $psqlExe -h $PgHost -p $PgPort -U $PgUser -d $Database -v ON_ERROR_STOP=1 -f $fullPath
        if ($LASTEXITCODE -ne 0) {
            throw "Falló la ejecución de $FileName."
        }
    }

    Write-Step "[2/4] Creando roles, base de datos 'creadent' y laboratorio FDW local..."
    Invoke-SqlFile "postgres" "00a_borrar_bd.sql"
    Invoke-SqlFile "postgres" "00b_roles.sql"
    Invoke-SqlFile "postgres" "00c_crear_bd.sql"
    Invoke-SqlFile "creadent" "01_esquema_tablas.sql"
    Invoke-SqlFile "creadent" "02_poblado_masivo.sql"
    Invoke-SqlFile "creadent" "03_privilegios.sql"
    Invoke-SqlFile "creadent" "04_rls.sql"
    Invoke-SqlFile "creadent" "05_enmascaramiento_cifrado.sql"
    Invoke-SqlFile "creadent" "06_auditoria.sql"
    Invoke-SqlFile "postgres" "07a_vm2_laboratorio.sql"
    Invoke-SqlFile "creadent" "07b_fdw_local.sql"

    # Si el usuario instaló PostgreSQL en un puerto distinto (ej. 5433) o host distinto, actualizar srv_laboratorio
    if ($PgHost -ne "127.0.0.1" -or $PgPort -ne "5432") {
        Write-Host "  -> Ajustando servidor FDW srv_laboratorio a ${PgHost}:${PgPort}..."
        & $psqlExe -h $PgHost -p $PgPort -U $PgUser -d creadent -v ON_ERROR_STOP=1 `
            -c "ALTER SERVER srv_laboratorio OPTIONS (SET host '$PgHost', SET port '$PgPort');"
        if ($LASTEXITCODE -ne 0) { throw "No se pudo actualizar el puerto/host del servidor FDW." }
    }

    Write-Step "[3/4] Validando RLS, enmascaramiento y FDW con usuarios reales..."
    $env:PGPASSWORD = "Admin#2026"
    & $psqlExe -h $PgHost -p $PgPort -U admin_clinica -d creadent -v ON_ERROR_STOP=1 `
        -c "SELECT 'admin_clinica' AS rol, (SELECT count(*) FROM odonto.v_pacientes) AS pacientes, (SELECT count(*) FROM odonto.insumos_remotos) AS insumos_fdw;"
    if ($LASTEXITCODE -ne 0) { throw "Falló la validación con admin_clinica." }

    $env:PGPASSWORD = "Odonto#2026"
    & $psqlExe -h $PgHost -p $PgPort -U dr_perez -d creadent -v ON_ERROR_STOP=1 `
        -c "SELECT 'dr_perez' AS rol, (SELECT count(*) FROM odonto.v_pacientes) AS pacientes_rls, (SELECT count(*) FROM odonto.citas_historiales) AS citas_rls;"
    if ($LASTEXITCODE -ne 0) { throw "Falló la validación con dr_perez." }
}
finally {
    Remove-Item Env:\PGPASSWORD -ErrorAction SilentlyContinue
}

Write-Step "[4/4] Configurando entorno virtual Python (app\venv) e instalando dependencias..."
$venvPython = Join-Path $VenvDir "Scripts\python.exe"
if (-not (Test-Path $venvPython)) {
    & $pyInfo.Cmd @($pyInfo.Args) -m venv $VenvDir
    if ($LASTEXITCODE -ne 0) { throw "Error creando el entorno virtual en $VenvDir." }
}

& $venvPython -m pip install --upgrade pip
& $venvPython -m pip install -r (Join-Path $AppDir "requirements.txt")
if ($LASTEXITCODE -ne 0) { throw "Error instalando dependencias de requirements.txt." }

& $venvPython -c "import flask, psycopg2; print('Dependencias OK: Flask', flask.__version__, '| psycopg2', psycopg2.__version__)"
if ($LASTEXITCODE -ne 0) { throw "No se pudieron importar flask o psycopg2." }

Write-Host "`n==========================================================" -ForegroundColor Green
Write-Host "  ¡Instalación completada con éxito!" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Green
Write-Host "Para iniciar CreaDent en http://127.0.0.1:5050 ejecuta:" -ForegroundColor Yellow
if ($PgPort -ne "5432" -or $PgHost -ne "127.0.0.1") {
    Write-Host "  powershell -ExecutionPolicy Bypass -File .\iniciar_creadent.ps1 -PgHost $PgHost -PgPort $PgPort"
} else {
    Write-Host "  powershell -ExecutionPolicy Bypass -File .\iniciar_creadent.ps1"
}
