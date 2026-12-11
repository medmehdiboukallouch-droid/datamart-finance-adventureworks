# Exécute SSAS\Controle_EF2012.mdx sur le cube LightFinanceOLAP et affiche les indicateurs.
# Usage : powershell -ExecutionPolicy Bypass -File tools\Controle-Cube.ps1
$root = Split-Path $PSScriptRoot -Parent
[void][Reflection.Assembly]::LoadFrom((Join-Path $root 'tools\CubeGenerator\Microsoft.AnalysisServices.AdomdClient.dll'))
$mdx = [IO.File]::ReadAllText((Join-Path $root 'SSAS\Controle_EF2012.mdx'), [Text.Encoding]::UTF8)
$cn = New-Object Microsoft.AnalysisServices.AdomdClient.AdomdConnection('Data Source=localhost;Catalog=LightFinanceOLAP')
$cn.Open()
$cmd = $cn.CreateCommand(); $cmd.CommandText = $mdx
$cs = $cmd.ExecuteCellSet()
Write-Host 'Cube LightFinanceOLAP - exercice fiscal 2011-2012 (EF 2011-2012), scénario Réel' -ForegroundColor Yellow
$i = 0
foreach ($m in $cs.Axes[0].Positions) {
    $v = $cs.Cells[$i].Value
    $txt = if ($null -eq $v) { '(vide)' } elseif ($m.Members[0].Caption -like 'Taux*') { '{0:P1}' -f [double]$v } else { '{0:N0}' -f [double]$v }
    '{0,-28} {1,18}' -f $m.Members[0].Caption, $txt
    $i++
}
$cn.Close()
