<#
.SYNOPSIS
    Inicia la interfaz web de CreaDent (Flask) conectada al PostgreSQL local.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\iniciar_creadent.ps1
    powershell -ExecutionPolicy Bypass -File .\iniciar_creadent.ps1 -PgPort 5433 -WebPort 5050
#>

[CmdletBinding()]
param(
    [string]$PgHost = "127.0.0.1",
    [string]$PgPort = "5432",
    [string]$WebPort = "5050"
)

$ErrorActionPreference = "Stop"
$RootDir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$AppDir     = Join-Path $RootDir "app"
$VenvPython = Join-Path $AppDir "venv\Scripts\python.exe"

if (-not (Test-Path $VenvPython)) {
    Write-Error "No existe app\venv. Ejecuta primero: powershell -ExecutionPolicy Bypass -File .\setup_windows.ps1"
}

$env:CREADENT_DB_HOST = $PgHost
$env:CREADENT_DB_PORT = $PgPort
$env:CREADENT_DB_NAME = "creadent"
$env:CREADENT_APP_NAME = "creadent_web"
$env:PORT = $WebPort

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  CreaDent Web — http://127.0.0.1:$WebPort" -ForegroundColor Cyan
Write-Host "  PostgreSQL: ${PgHost}:${PgPort} (BD: creadent)" -ForegroundColor Cyan
Write-Host "----------------------------------------------------------" -ForegroundColor Cyan
Write-Host "  Usuarios de prueba:" -ForegroundColor Yellow
Write-Host "    admin_clinica / Admin#2026   (Administrador)"
Write-Host "    dr_perez      / Odonto#2026  (Odontologo - 60 pac)"
Write-Host "    dra_lopez     / Odonto#2026  (Odontologa - 60 pac)"
Write-Host "    auditor       / Audit#2026   (Auditor solo lectura)"
Write-Host "  Presiona Ctrl + C para detener el servidor." -ForegroundColor Gray
Write-Host "==========================================================" -ForegroundColor Cyan

Push-Location $AppDir
try {
    & $VenvPython app.py
}
finally {
    Pop-Location
}
