# Compile les outils C# du projet (RunSsis, BuildSsis, BuildCube) et copie à côté d'eux
# les bibliothèques Analysis Services. Rien de binaire n'est versionné : à lancer une fois après un clone.
# Prérequis : SQL Server 2025 Integration Services (GAC) et Visual Studio 2022 avec
# l'extension « Analysis Services Projects » (bibliothèques AMO/ADOMD 19.x).
# Usage : powershell -ExecutionPolicy Bypass -File tools\Build-Tools.ps1
param(
    [string]$AmoDir = 'C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\SSAS'
)
$ErrorActionPreference = 'Stop'
$tools = $PSScriptRoot
$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$gac = 'C:\Windows\Microsoft.NET\assembly'
$dts = @(
    "$gac\GAC_MSIL\Microsoft.SqlServer.ManagedDTS\v4.0_17.0.0.0__89845dcd8080cc91\Microsoft.SqlServer.ManagedDTS.dll",
    "$gac\GAC_MSIL\Microsoft.SqlServer.DTSPipelineWrap\v4.0_17.0.0.0__89845dcd8080cc91\Microsoft.SqlServer.DTSPipelineWrap.dll",
    "$gac\GAC_64\Microsoft.SqlServer.DTSRuntimeWrap\v4.0_17.0.0.0__89845dcd8080cc91\Microsoft.SqlServer.DTSRuntimeWrap.dll",
    "$gac\GAC_64\Microsoft.SqlServer.SQLTask\v4.0_17.0.0.0__89845dcd8080cc91\Microsoft.SqlServer.SQLTask.dll"
)
foreach ($f in $dts) { if (-not (Test-Path $f)) { throw "Introuvable : $f (installer Integration Services 2025)" } }
if (-not (Test-Path "$AmoDir\Microsoft.AnalysisServices.dll")) { throw "AMO introuvable dans $AmoDir (installer l'extension Analysis Services Projects ou passer -AmoDir)" }

function Compile([string]$out, [string]$src, [string[]]$refs) {
    & $csc /nologo /platform:x64 /target:exe "/out:$out" ($refs | ForEach-Object { "/r:$_" }) $src
    if ($LASTEXITCODE -ne 0) { throw "Échec de compilation : $src" }
    Write-Host "  $out"
}

Write-Host 'Compilation des outils' -ForegroundColor Cyan
Compile "$tools\SsisRunner\RunSsis.exe" "$tools\SsisRunner\RunSsis.cs" @($dts[0])
Compile "$tools\SsisGenerator\BuildSsis.exe" "$tools\SsisGenerator\BuildSsis.cs" ($dts + @('System.IO.Compression.dll', 'System.IO.Compression.FileSystem.dll', 'System.Xml.dll'))

$amo = 'Microsoft.AnalysisServices.dll', 'Microsoft.AnalysisServices.Core.dll', 'Microsoft.AnalysisServices.Tabular.dll',
       'Microsoft.AnalysisServices.Tabular.Json.dll', 'Microsoft.AnalysisServices.AdomdClient.dll', 'Newtonsoft.Json.dll'
foreach ($d in $amo) { Copy-Item "$AmoDir\$d" "$tools\CubeGenerator\" -Force }
Compile "$tools\CubeGenerator\BuildCube.exe" "$tools\CubeGenerator\BuildCube.cs" `
    @("$AmoDir\Microsoft.AnalysisServices.dll", "$AmoDir\Microsoft.AnalysisServices.Core.dll", "$AmoDir\Microsoft.AnalysisServices.Tabular.dll", 'System.Data.dll', 'System.Xml.dll')
Write-Host 'OK' -ForegroundColor Green
