# Generateur du tableau de bord Power BI (projet .pbip, connexion directe au cube SSAS LightFinanceOLAP).
# Produit : PowerBI\FinanceDashboard.pbip + FinanceDashboard.Report\ (definition.pbir, report.json)
# Les noms de champs sont ceux que Power BI lit dans le cube (metadonnees CSDL du cube multidimensionnel).
# Amorcage seulement : Power BI Desktop a ensuite reenregistre le projet au format PBIR (dossier
# definition\). Relancer ce script sur ce dossier melangerait les deux formats : le faire dans un dossier vide.
param(
    [string]$OutDir = (Join-Path $PSScriptRoot '..\..\PowerBI'),
    [string]$Server = 'localhost',
    [string]$Catalog = 'LightFinanceOLAP',
    [string]$Cube = 'Finance'
)
$ErrorActionPreference = 'Stop'
$OutDir = [IO.Path]::GetFullPath($OutDir)
$name = 'FinanceDashboard'
$reportDir = Join-Path $OutDir "$name.Report"
New-Item -ItemType Directory -Force -Path $reportDir | Out-Null

# ------------------------------------------------------------------ champs
$alias = @{ 'Finance' = 'f'; 'Date' = 'd'; 'Compte' = 'c'; 'Organisation' = 'o'; 'Groupe de départements' = 'g'; 'Scénario' = 's' }
function FMes([string]$p) { @{ kind = 'Measure'; entity = 'Finance'; prop = $p } }
function FCol([string]$e, [string]$p) { @{ kind = 'Column'; entity = $e; prop = $p } }
function FLvl([string]$e, [string]$h, [string]$l) { @{ kind = 'Level'; entity = $e; hier = $h; prop = $l } }

function Expr($f) {
    $src = @{ SourceRef = @{ Source = $alias[$f.entity] } }
    switch ($f.kind) {
        'Measure' { @{ Measure = [ordered]@{ Expression = $src; Property = $f.prop } } }
        'Column'  { @{ Column = [ordered]@{ Expression = $src; Property = $f.prop } } }
        'Level'   { @{ HierarchyLevel = [ordered]@{ Expression = @{ Hierarchy = [ordered]@{ Expression = $src; Hierarchy = $f.hier } }; Level = $f.prop } } }
    }
}
function RefName($f) { if ($f.kind -eq 'Level') { "$($f.entity).$($f.hier).$($f.prop)" } else { "$($f.entity).$($f.prop)" } }
function Lit([string]$v) { @{ expr = @{ Literal = @{ Value = $v } } } }

# ------------------------------------------------------------------ visuels
$script:z = 0
function Visual {
    param([string]$type, [int]$x, [int]$y, [int]$w, [int]$h, [hashtable]$roles, [string]$title,
          [object[]]$orderBy = $null, [hashtable]$objects = $null, [hashtable]$vcExtra = $null)
    $script:z += 100
    $id = ([guid]::NewGuid().ToString('N')).Substring(0, 20)
    $from = @(); $select = @(); $proj = [ordered]@{}; $seen = @{}
    foreach ($role in $roles.Keys) {
        $list = @()
        $first = $true
        foreach ($f in $roles[$role]) {
            $ref = RefName $f
            if (-not $seen.ContainsKey($ref)) {
                $seen[$ref] = $true
                $e = Expr $f
                $e['Name'] = $ref
                $e['NativeReferenceName'] = $f.prop
                $select += $e
            }
            $p = [ordered]@{ queryRef = $ref }
            if ($f.kind -eq 'Level' -and $first) { $p['active'] = $true }
            $first = $false
            $list += $p
        }
        $proj[$role] = $list
    }
    $entities = @{}
    foreach ($role in $roles.Keys) { foreach ($f in $roles[$role]) { $entities[$f.entity] = $true } }
    foreach ($e in $entities.Keys) { $from += [ordered]@{ Name = $alias[$e]; Entity = $e; Type = 0 } }
    $query = [ordered]@{ Version = 2; From = $from; Select = $select }
    if ($orderBy) { $query['OrderBy'] = @($orderBy | ForEach-Object { [ordered]@{ Direction = 1; Expression = (Expr $_) } }) }

    $vc = [ordered]@{
        title = @(@{ properties = [ordered]@{ show = (Lit 'true'); text = (Lit "'$($title.Replace("'", "''"))'") } })
        dropShadow = @(@{ properties = @{ show = (Lit 'true') } })
        border = @(@{ properties = [ordered]@{ show = (Lit 'true'); radius = (Lit '8D') } })
    }
    if ($vcExtra) { foreach ($k in $vcExtra.Keys) { $vc[$k] = $vcExtra[$k] } }
    $single = [ordered]@{
        visualType = $type
        projections = $proj
        prototypeQuery = $query
        drillFilterOtherVisuals = $true
        vcObjects = $vc
    }
    if ($objects) { $single['objects'] = $objects }
    $pos = [ordered]@{ x = $x; y = $y; z = $script:z; width = $w; height = $h; tabOrder = $script:z }
    $config = [ordered]@{ name = $id; layouts = @(@{ id = 0; position = $pos }); singleVisual = $single }
    [ordered]@{ x = $x; y = $y; z = $script:z; width = $w; height = $h
                config = (ConvertTo-Json -InputObject $config -Depth 40 -Compress); filters = '[]' }
}

function TextBox([int]$x, [int]$y, [int]$w, [int]$h, [string]$text, [string]$sub) {
    $script:z += 100
    $runs = @(@{ value = $text; textStyle = [ordered]@{ fontWeight = 'bold'; fontSize = '20pt'; color = '#1F3864' } })
    $paras = @(@{ textRuns = $runs })
    if ($sub) { $paras += @{ textRuns = @(@{ value = $sub; textStyle = [ordered]@{ fontSize = '10pt'; color = '#595959' } }) } }
    $single = [ordered]@{ visualType = 'textbox'; drillFilterOtherVisuals = $true
        objects = @{ general = @(@{ properties = @{ paragraphs = $paras } }) } }
    $pos = [ordered]@{ x = $x; y = $y; z = $script:z; width = $w; height = $h; tabOrder = $script:z }
    $config = [ordered]@{ name = ([guid]::NewGuid().ToString('N')).Substring(0, 20); layouts = @(@{ id = 0; position = $pos }); singleVisual = $single }
    [ordered]@{ x = $x; y = $y; z = $script:z; width = $w; height = $h; config = (ConvertTo-Json -InputObject $config -Depth 40 -Compress); filters = '[]' }
}

function Card([int]$x, [string]$measure, [string]$title, [int]$y = 90) {
    Visual -type 'card' -x $x -y $y -w 196 -h 100 -roles @{ Values = @(FMes $measure) } -title $title `
        -objects @{ labels = @(@{ properties = [ordered]@{ fontSize = (Lit '22D'); color = @{ solid = @{ color = (Lit "'#1F3864'") } } } }) ;
                    categoryLabels = @(@{ properties = @{ show = (Lit 'false') } }) }
}
function Slicer([int]$x, [int]$y, [int]$w, [int]$h, [object[]]$fields, [string]$title, [string]$mode = 'Dropdown') {
    Visual -type 'slicer' -x $x -y $y -w $w -h $h -roles @{ Values = $fields } -title $title `
        -objects @{ data = @(@{ properties = @{ mode = (Lit "'$mode'") } }) }
}

$cal = @((FLvl 'Date' 'Calendrier' 'Année'), (FLvl 'Date' 'Calendrier' 'Trimestre'), (FLvl 'Date' 'Calendrier' 'Mois'))
$fis = @((FLvl 'Date' 'Exercice' 'Exercice fiscal'), (FLvl 'Date' 'Exercice' 'Trimestre fiscal'), (FLvl 'Date' 'Exercice' 'Mois'))
$org = @((FLvl 'Organisation' 'Organisations' 'Groupe'), (FLvl 'Organisation' 'Organisations' 'Région'),
         (FLvl 'Organisation' 'Organisations' 'Division'), (FLvl 'Organisation' 'Organisations' 'Filiale'))
$acc = @(1..6 | ForEach-Object { FLvl 'Compte' 'Comptes' ('Niveau 0' + $_) })
$dep = @((FLvl 'Groupe de départements' 'Départements' 'Entreprise'), (FLvl 'Groupe de départements' 'Départements' 'Groupe'))
$slicers = {
    Slicer 760 12 160 62 @(FCol 'Date' 'Exercice fiscal') 'Exercice fiscal'
    Slicer 930 12 160 62 $org 'Organisation'
    Slicer 1100 12 160 62 $dep 'Département'
}

# ------------------------------------------------------------------ page 1 : vue d'ensemble
$p1 = @(
    (TextBox 16 8 730 70 'Situation financière AdventureWorks' 'Cube LightFinanceOLAP - montants réels (scénario Actual) en devise locale de chaque entité')
) + (& $slicers) + @(
    (Card 16 "Chiffre d'affaires net" "Chiffre d'affaires net"),
    (Card 222 'Marge brute' 'Marge brute'),
    (Card 428 "Résultat d'exploitation" "Résultat d'exploitation"),
    (Card 634 'Résultat net' 'Résultat net'),
    (Card 840 'Taux de marge brute' 'Taux de marge brute'),
    (Card 1046 'Taux de réalisation' 'Taux de réalisation du budget'),
    (Visual 'clusteredColumnChart' 16 202 744 250 @{ Category = $cal; Y = @((FMes 'Résultat net'), (FMes 'Résultat net budgété')) } `
        'Résultat net : réel vs budget (cliquez pour descendre au trimestre / mois)' -orderBy @($cal[0])),
    (Visual 'clusteredBarChart' 772 202 492 250 @{ Category = $org[1..3]; Y = @(FMes "Chiffre d'affaires net") } `
        "Chiffre d'affaires net par organisation"),
    (Visual 'pivotTable' 16 462 744 250 @{ Rows = $acc; Values = @((FMes 'Réel'), (FMes 'Budget'), (FMes 'Écart Réel - Budget'), (FMes 'Écart % / Budget')) } `
        'Compte de résultat et bilan (dépliez avec +)'),
    (Visual 'lineChart' 772 462 492 250 @{ Category = @((FLvl 'Date' 'Calendrier' 'Année'), (FLvl 'Date' 'Calendrier' 'Trimestre')); Y = @((FMes 'Taux de marge brute'), (FMes "Taux de marge d'exploitation")) } `
        'Rentabilité (taux de marge)' -orderBy @((FLvl 'Date' 'Calendrier' 'Année')))
)

# ------------------------------------------------------------------ page 2 : analyse budgetaire
$p2 = @(
    (TextBox 16 8 730 70 'Analyse budgétaire' 'Réel vs Budget sur les seuls mois budgétés, par département et par exercice fiscal (juillet -> juin)')
) + (& $slicers) + @(
    (Card 16 'Réel (mois budgétés)' 'Réel (mois budgétés)'),
    (Card 222 'Budget' 'Budget (résultat net)'),
    (Card 428 'Écart Réel - Budget' 'Écart Réel - Budget'),
    (Card 634 'Écart % / Budget' 'Écart en %'),
    (Visual 'gauge' 840 90 422 362 @{ Y = @(FMes 'Réel (mois budgétés)'); TargetValue = @(FMes 'Budget') } 'Réel par rapport au budget'),
    (Visual 'pivotTable' 16 202 812 250 @{ Rows = @($dep[1]); Values = @((FMes 'Réel (mois budgétés)'), (FMes 'Budget'), (FMes 'Écart Réel - Budget'), (FMes 'Taux de réalisation')) } `
        'Réalisation du budget par groupe de départements'),
    (Visual 'clusteredColumnChart' 16 462 620 250 @{ Category = $fis; Y = @((FMes 'Réel (mois budgétés)'), (FMes 'Budget')) } `
        'Réel vs budget par exercice fiscal' -orderBy @($fis[0])),
    (Visual 'pivotTable' 646 462 616 250 @{ Rows = $acc; Columns = @(FCol 'Date' 'Exercice fiscal'); Values = @(FMes 'Écart Réel - Budget') } `
        'Écarts par compte et par exercice')
)

# ------------------------------------------------------------------ page 3 : bilan et organisations (SCD)
$p3 = @(
    (TextBox 16 8 730 70 'Bilan et organisations' 'Soldes de fin de période (agrégation par type de compte) et historique SCD 2 des entités')
) + (& $slicers) + @(
    (Card 16 'Total actif' 'Total actif (fin de période)'),
    (Card 222 'Trésorerie' 'Trésorerie (fin de période)'),
    (Card 428 'Charges d''exploitation' 'Charges d''exploitation'),
    (Card 634 "Taux de marge d'exploitation" "Taux de marge d'exploitation"),
    (Visual 'lineChart' 840 90 422 300 @{ Category = $cal; Y = @((FMes 'Total actif'), (FMes 'Trésorerie')) } `
        'Évolution des soldes de bilan' -orderBy @($cal[0])),
    (Visual 'tableEx' 16 202 812 250 @{ Values = @((FCol 'Organisation' 'Entité'), (FCol 'Organisation' 'Code organisation'), (FCol 'Organisation' 'Statut de version'), (FCol 'Organisation' 'Détention'), (FMes "Chiffre d'affaires net"), (FMes 'Résultat net')) } `
        'Entités : versions SCD 2, détention et résultats'),
    (Visual 'pivotTable' 16 462 1246 250 @{ Rows = $acc; Columns = @(FLvl 'Date' 'Calendrier' 'Année'); Values = @(FMes 'Réel') } `
        'Plan de comptes par année (bilan : solde de fin d''année ; résultat : cumul)')
)

# ------------------------------------------------------------------ assemblage
function Section([string]$display, [int]$ordinal, [object[]]$visuals) {
    [ordered]@{ name = ([guid]::NewGuid().ToString('N')).Substring(0, 20); displayName = $display; filters = '[]'; ordinal = $ordinal
                visualContainers = $visuals; config = '{}'; displayOption = 1; width = 1280; height = 720 }
}
$reportConfig = [ordered]@{
    version = '5.59'
    themeCollection = @{ baseTheme = [ordered]@{ name = 'CY26SU10'; version = [ordered]@{ visual = '2.9.0'; report = '3.3.0'; page = '2.1.0' }; type = 2 } }
    activeSectionIndex = 0; defaultDrillFilterOtherVisuals = $true; linguisticSchemaSyncVersion = 0
    settings = [ordered]@{ useNewFilterPaneExperience = $true; allowChangeFilterTypes = $true; useStylableVisualContainerHeader = $true; exportDataMode = 1 }
    objects = @{ section = @(@{ properties = @{ verticalAlignment = (Lit "'Top'") } }) }
}
$report = [ordered]@{
    config = (ConvertTo-Json -InputObject $reportConfig -Depth 20 -Compress)
    layoutOptimization = 0
    resourcePackages = @(@{ resourcePackage = [ordered]@{ disabled = $false; name = 'SharedResources'; type = 2
        items = @(@{ name = 'CY26SU10'; path = 'BaseThemes/CY26SU10.json'; type = 202 }) } })
    sections = @((Section "Vue d'ensemble" 0 $p1), (Section 'Analyse budgétaire' 1 $p2), (Section 'Bilan et organisations' 2 $p3))
}

$utf8 = New-Object Text.UTF8Encoding $false
# Theme de base livre avec Power BI Desktop (reference par le rapport)
$themeDir = Join-Path $reportDir 'StaticResources\SharedResources\BaseThemes'
New-Item -ItemType Directory -Force -Path $themeDir | Out-Null
Copy-Item 'C:\Program Files\Microsoft Power BI Desktop\bin\WebView2Resources\minerva\sharedresources\BaseThemes\CY26SU10.json' $themeDir -Force
[IO.File]::WriteAllText((Join-Path $reportDir 'report.json'), (ConvertTo-Json -InputObject $report -Depth 40), $utf8)
$pbir = [ordered]@{
    version = '1.0'
    datasetReference = [ordered]@{
        byPath = $null
        byConnection = [ordered]@{
            connectionString = "Data Source=$Server;Initial Catalog=$Catalog;Cube=$Cube"
            pbiServiceModelId = $null; pbiModelVirtualServerName = 'sobe_wowvirtualserver'; pbiModelDatabaseName = $null
            name = 'EntityDataSource'; connectionType = 'analysisServicesDatabaseLive'
        }
    }
}
[IO.File]::WriteAllText((Join-Path $reportDir 'definition.pbir'), (ConvertTo-Json -InputObject $pbir -Depth 10), $utf8)
$platform = [ordered]@{
    '$schema' = 'https://developer.microsoft.com/json-schemas/fabric/gitIntegration/platformProperties/2.0.0/schema.json'
    metadata = [ordered]@{ type = 'Report'; displayName = $name }
    config = [ordered]@{ version = '2.0'; logicalId = [guid]::NewGuid().ToString() }
}
[IO.File]::WriteAllText((Join-Path $reportDir '.platform'), (ConvertTo-Json -InputObject $platform -Depth 10), $utf8)
$pbip = [ordered]@{ version = '1.0'; artifacts = @(@{ report = @{ path = "$name.Report" } }); settings = @{ enableAutoRecovery = $true } }
[IO.File]::WriteAllText((Join-Path $OutDir "$name.pbip"), (ConvertTo-Json -InputObject $pbip -Depth 10), $utf8)
"OK : $OutDir\$name.pbip"
