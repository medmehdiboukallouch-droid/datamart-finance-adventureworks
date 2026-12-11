# Reconstruction complete du mini-projet, de zero (PowerShell 5.1) :
#   1. LightFinanceDW recree (scripts SQL 01 a 04)
#   2. chargement initial par le package SSIS Master (sans traitement du cube)
#   3. cube SSAS LightFinanceOLAP deploye et traite
#   4. controles de qualite (06)
# Usage : powershell -ExecutionPolicy Bypass -File tools\Reset-Tout.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

Write-Host '== 1. Base LightFinanceDW' -ForegroundColor Cyan
foreach ($f in '01_create_LightFinanceDW.sql', '02_etl_DimDate.sql', '03_etl_dimensions.sql', '04_etl_FactFinance.sql') {
    sqlcmd -S localhost -E -C -b -I -f 65001 -i (Join-Path $root "sql\$f") | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Echec de $f" }
    Write-Host "   $f OK"
}

Write-Host '== 2. ETL SSIS (Master.dtsx)' -ForegroundColor Cyan
& (Join-Path $root 'tools\SsisRunner\RunSsis.exe') (Join-Path $root 'SSIS\LightFinanceETL\bin\Development\LightFinanceETL.ispac') Master.dtsx ProcessCube=false
if ($LASTEXITCODE -ne 0) { throw 'Echec du package Master' }

Write-Host '== 3. Cube SSAS' -ForegroundColor Cyan
& (Join-Path $root 'tools\CubeGenerator\BuildCube.exe') (Join-Path $root 'SSAS\LightFinanceOLAP') localhost localhost
if ($LASTEXITCODE -ne 0) { throw 'Echec du deploiement du cube' }

Write-Host '== 4. Controles' -ForegroundColor Cyan
sqlcmd -S localhost -E -C -W -s '|' -I -f 65001 -i (Join-Path $root 'sql\06_controles.sql')
