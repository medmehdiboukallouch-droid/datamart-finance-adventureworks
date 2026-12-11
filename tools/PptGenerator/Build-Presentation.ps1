# Genere la presentation du mini-projet (docs\Presentation_Datamart_Finance.pptx) en pilotant PowerPoint (COM).
# Usage : powershell -ExecutionPolicy Bypass -File tools\PptGenerator\Build-Presentation.ps1 [-Name "Prenom Nom"] [-Teacher "Nom"]
param(
    [string]$Name = '[Prénom Nom]',
    [string]$Teacher = '[Nom de l’’enseignant]'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$out = Join-Path $root 'docs\Presentation_Datamart_Finance.pptx'
$cap = Join-Path $root 'docs\captures'

function RGB([string]$hex) { $r = [Convert]::ToInt32($hex.Substring(0, 2), 16); $g = [Convert]::ToInt32($hex.Substring(2, 2), 16); $b = [Convert]::ToInt32($hex.Substring(4, 2), 16); $r + 256 * $g + 65536 * $b }
$NAVY = RGB '15233F'; $WHITE = RGB 'FFFFFF'; $TINT = RGB 'EEF2F7'; $LINE = RGB 'D5DBE3'
$BLUE = RGB '1F5FA8'; $ORANGE = RGB 'C8662B'; $PEACH = RGB 'F2B58A'; $MUTED = RGB '4A5568'; $ICE = RGB 'C9D3E3'; $ROWALT = RGB 'F4F6F9'
$HEAD = 'Cambria'; $BODY = 'Calibri'

$ppt = New-Object -ComObject PowerPoint.Application
$pres = $ppt.Presentations.Add(0)          # sans fenetre
$pres.PageSetup.SlideWidth = 960; $pres.PageSetup.SlideHeight = 540
$script:n = 0

function NewSlide([int]$bg, [string]$notes) {
    $script:n++
    $s = $pres.Slides.Add($script:n, 12)   # ppLayoutBlank
    $s.FollowMasterBackground = 0
    $s.Background.Fill.Solid(); $s.Background.Fill.ForeColor.RGB = $bg
    if ($notes) { $s.NotesPage.Shapes.Placeholders(2).TextFrame.TextRange.Text = $notes }
    $s
}
function Txt($s, [double]$x, [double]$y, [double]$w, [double]$h, [string]$text, [double]$size, [int]$color,
             [string]$font = $BODY, [bool]$bold = $false, [int]$align = 1, [string]$name = '') {
    $text = $text.Replace('« ', '« ').Replace(' »', ' »')
    $t = $s.Shapes.AddTextbox(1, $x, $y, $w, $h)
    if ($name) { $t.Name = $name }
    $f = $t.TextFrame; $f.WordWrap = -1; $f.AutoSize = 0
    $f.MarginLeft = 0; $f.MarginRight = 0; $f.MarginTop = 0; $f.MarginBottom = 0
    $r = $f.TextRange; $r.Text = $text
    $r.Font.Name = $font; $r.Font.Size = $size; $r.Font.Color.RGB = $color; $r.Font.Bold = [int]$bold
    $r.ParagraphFormat.Alignment = $align
    $t
}
function Box($s, [double]$x, [double]$y, [double]$w, [double]$h, [int]$fill, [int]$line = -1, [bool]$round = $true) {
    $b = $s.Shapes.AddShape($(if ($round) { 5 } else { 1 }), $x, $y, $w, $h)
    if ($round) { $b.Adjustments.Item(1) = 0.06 }
    $b.Fill.ForeColor.RGB = $fill
    if ($line -ge 0) { $b.Line.ForeColor.RGB = $line; $b.Line.Weight = 1 } else { $b.Line.Visible = 0 }
    $b.Shadow.Visible = 0
    $b
}
function Header($s, [string]$eyebrow, [string]$title, [int]$eyeColor = $BLUE) {
    Txt $s 48 30 864 16 $eyebrow.ToUpper() 11 $eyeColor $BODY $true | Out-Null
    $tt = Txt $s 48 50 864 70 $title 28 $NAVY $HEAD $true 1 'Titre'
    $tt
}
function Footer($s, [string]$text) {
    Txt $s 48 506 760 16 $text 10 $MUTED | Out-Null
    Txt $s 832 506 80 16 ([string]$script:n) 10 $MUTED $BODY $false 3 | Out-Null
}
function Card($s, [double]$x, [double]$y, [double]$w, [double]$h, [string]$title, [string]$body, [int]$titleColor = $BLUE, [int]$fill = $WHITE) {
    Box $s $x $y $w $h $fill $LINE | Out-Null
    Txt $s ($x + 18) ($y + 16) ($w - 36) 22 $title 15 $titleColor $BODY $true | Out-Null
    Txt $s ($x + 18) ($y + 42) ($w - 36) ($h - 54) $body 13 $MUTED | Out-Null
}
function Table($s, [double]$x, [double]$y, [double]$w, [object[]]$rows, [double[]]$widths, [double]$size = 12, [int[]]$highlight = @()) {
    $nr = $rows.Count; $nc = $rows[0].Count
    $shape = $s.Shapes.AddTable($nr, $nc, $x, $y, $w, 20 * $nr)
    $tb = $shape.Table
    for ($c = 1; $c -le $nc; $c++) { $tb.Columns.Item($c).Width = $w * $widths[$c - 1] }
    for ($r = 1; $r -le $nr; $r++) {
        for ($c = 1; $c -le $nc; $c++) {
            $cell = $tb.Cell($r, $c)
            $cell.Shape.Fill.Solid()
            $cell.Shape.Fill.ForeColor.RGB = $(if ($r -eq 1) { $NAVY } elseif ($highlight -contains $r) { RGB 'FBE9DC' } elseif ($r % 2 -eq 0) { $WHITE } else { $ROWALT })
            $tf = $cell.Shape.TextFrame
            $tf.MarginLeft = 6; $tf.MarginRight = 6; $tf.MarginTop = 4; $tf.MarginBottom = 4
            $tr = $tf.TextRange; $tr.Text = ([string]$rows[$r - 1][$c - 1]).Replace('« ', '« ').Replace(' »', ' »')
            $tr.Font.Name = $BODY; $tr.Font.Size = $size
            $tr.Font.Color.RGB = $(if ($r -eq 1) { $WHITE } else { $NAVY })
            $tr.Font.Bold = [int]($r -eq 1)
        }
    }
    $shape
}
function Bullets($s, [double]$x, [double]$y, [double]$w, [double]$h, [string[]]$items, [double]$size = 14) {
    $t = Txt $s $x $y $w $h ($items -join "`r") $size $MUTED
    $pf = $t.TextFrame.TextRange.ParagraphFormat
    $pf.Bullet.Visible = -1; $pf.Bullet.Character = 8226; $pf.SpaceAfter = 6
    $t.TextFrame.Ruler.Levels(1).FirstMargin = 0; $t.TextFrame.Ruler.Levels(1).LeftMargin = 14
    $t
}
function Bold($shape, [string]$part) {
    $r = $shape.TextFrame.TextRange.Find($part)
    if ($r) { $r.Font.Bold = -1; $r.Font.Color.RGB = $NAVY }
}

# ---------------------------------------------------------------- 1. couverture
$s = NewSlide $NAVY 'Présenter le sujet : le département financier d’’AdventureWorks veut des rapports sur sa situation financière. On a construit la chaîne complète : alimentation (SSIS), entrepôt (LightFinanceDW), cube (SSAS) et tableau de bord (Power BI).'
Txt $s 64 60 832 18 'MINI-PROJET DATA WAREHOUSE · 2026' 13 $PEACH $BODY $true | Out-Null
Txt $s 64 150 832 130 "Datamart Finance`rAdventureWorks" 52 $WHITE $HEAD $true | Out-Null
Txt $s 64 300 760 60 'Du fichier plat au tableau de bord : SSIS, SQL Server 2025, cube SSAS multidimensionnel et Power BI' 20 $ICE | Out-Null
Txt $s 64 440 520 44 "$Name · INE · INPT`rEncadrant : $Teacher" 14 $ICE | Out-Null
Txt $s 600 462 296 20 'LightFinanceDW · LightFinanceOLAP' 14 $ICE $BODY $false 3 | Out-Null

# ---------------------------------------------------------------- 2. cahier des charges
$s = NewSlide $WHITE 'Reprendre le tableau ligne par ligne : chaque exigence du sujet a un objet concret qu’’on montrera dans la démo.'
Header $s 'Cahier des charges' 'Chaque exigence du sujet a sa réponse vérifiable' | Out-Null
Table $s 48 125 864 @(
    @('Exigence du sujet', 'Réponse dans le projet'),
    @('Datamart à 7 tables (LightFinanceDW)', 'DDL du sujet repris à l’’identique + colonnes SCD, clé primaire et index justifiés'),
    @('DimDate générée par code SQL', 'Procédure etl.usp_Generate_DimDate, date de début en paramètre (2010-01-01)'),
    @('Une dimension en mode delta (SCD)', 'DimOrganization : SCD type 1 (nom) + type 2 (détention, devise, rattachement)'),
    @('Une dimension depuis la base OLTP', 'DimDepartmentGroup depuis AdventureWorks.HumanResources.Department'),
    @('DimCurrency depuis le fichier plat', 'SampleCurrencyList.txt (UTF-8, tabulations) → flux SSIS → delta SCD 1'),
    @('Autres dimensions depuis AdventureWorksDW', 'DimAccount, DimScenario, DimOrganization et les faits FactFinance'),
    @('Restitution statique et dynamique', 'Cube SSAS multidimensionnel + tableau de bord Power BI en connexion directe')
) @(0.36, 0.64) 13 | Out-Null
Footer $s 'Outils : SQL Server 2025 Developer · SSIS 2025 · SSAS 2025 multidimensionnel · Power BI Desktop · Visual Studio 2022'

# ---------------------------------------------------------------- 3. architecture
$s = NewSlide $WHITE 'Expliquer le flux de gauche à droite. Le package Master orchestre tout : dimensions indépendantes en parallèle, puis organisation (qui dépend des devises), puis faits, puis traitement du cube.'
Header $s 'Architecture' 'Quatre couches, une seule chaîne automatisée' | Out-Null
$steps = @(
    @('Sources', "AdventureWorksDW`rAdventureWorks (OLTP)`rSampleCurrencyList.txt"),
    @('ETL SSIS', "9 packages`rstaging stg.*`rprocédures etl.*"),
    @('LightFinanceDW', "Schéma en étoile`rjournal etl.LoadLog`rrejets tracés"),
    @('Cube SSAS', "LightFinanceOLAP`rrègles métier`rstockage MOLAP"),
    @('Power BI', "3 pages`rconnexion directe`rau cube")
)
$bw = 148; $gap = 31
for ($i = 0; $i -lt 5; $i++) {
    $x = 48 + $i * ($bw + $gap)
    $dark = ($i -eq 2)
    Box $s $x 150 $bw 120 $(if ($dark) { $NAVY } else { $TINT }) | Out-Null
    Txt $s ($x + 14) 166 ($bw - 28) 22 $steps[$i][0] 15 $(if ($dark) { $PEACH } else { $BLUE }) $BODY $true | Out-Null
    Txt $s ($x + 14) 196 ($bw - 28) 96 $steps[$i][1] 12 $(if ($dark) { $ICE } else { $MUTED }) | Out-Null
    if ($i -lt 4) {
        $a = $s.Shapes.AddShape(33, ($x + $bw + 5), 213, ($gap - 10), 24)   # fleche droite
        $a.Fill.ForeColor.RGB = $BLUE; $a.Line.Visible = 0
    }
}
Txt $s 48 340 864 60 'Le cube est la couche sémantique unique : opérateurs comptables, scénarios et indicateurs y sont définis une fois, et Power BI comme Excel lisent les mêmes chiffres.' 16 $MUTED | Out-Null
Box $s 48 420 864 56 $TINT | Out-Null
$t = Txt $s 66 437 828 24 'Master.dtsx : 5 dimensions en parallèle → DimOrganization (après les devises) → FactFinance → traitement du cube (XMLA ProcessFull)' 13 $NAVY
Bold $t 'Master.dtsx'

# ---------------------------------------------------------------- 4. modele en etoile
$s = NewSlide $WHITE 'DimCurrency n’’est pas reliée directement aux faits : elle passe par l’’organisation (devise fonctionnelle de l’’entité). Dans le cube, c’’est une dimension référencée.'
Header $s 'Modèle en étoile' 'FactFinance au centre, six dimensions autour' | Out-Null
Bullets $s 48 135 350 300 @(
    '3 hiérarchies parent-enfant : comptes, organisations, groupes de départements',
    'DimOrganization : clé métier + RowStartDate, RowEndDate, IsCurrent',
    'FactFinance : clé primaire et index sur DateKey ajoutés',
    'Schémas stg (transit) et etl (procédures, journal, rejets)'
) 15 | Out-Null
# diagramme
$cx = 660; $cy = 300
$f = Box $s ($cx - 80) ($cy - 38) 160 76 $NAVY
Txt $s ($cx - 80) ($cy - 26) 160 22 'FactFinance' 16 $PEACH $BODY $true 2 | Out-Null
Txt $s ($cx - 80) ($cy + 2) 160 20 '39 409 lignes' 12 $ICE $BODY $false 2 | Out-Null
$dims = @(@('DimDate', 520, 140), @('DimAccount', 800, 140), @('DimScenario', 470, 300), @('DimOrganization', 850, 300), @('DimDepartmentGroup', 520, 460), @('DimCurrency', 800, 460))
foreach ($d in $dims) {
    $lineColor = $(if ($d[0] -eq 'DimCurrency') { $ORANGE } else { RGB '8A97AA' })
    $l = $s.Shapes.AddLine($cx, $cy, $d[1], $d[2])
    if ($d[0] -eq 'DimCurrency') { $l.Delete(); $l = $s.Shapes.AddLine(850, 300, 800, 460); $l.Line.DashStyle = 4 }
    $l.Line.ForeColor.RGB = $lineColor; $l.Line.Weight = 1.5; $l.ZOrder(1)
    $bx = Box $s ($d[1] - 72) ($d[2] - 18) 144 36 $WHITE $(if ($d[0] -eq 'DimOrganization') { $ORANGE } else { $BLUE })
    $bx.Line.Weight = 1.5
    Txt $s ($d[1] - 72) ($d[2] - 9) 144 18 $(if ($d[0] -eq 'DimOrganization') { 'DimOrganization (SCD)' } else { $d[0] }) 12 $NAVY $BODY $true 2 | Out-Null
}

# ---------------------------------------------------------------- 5. modes de chargement
$s = NewSlide $WHITE 'Point clé de la notation « choix judicieux full/delta ». Le rechargement complet serait plus simple, mais il renumérote les IDENTITY et détruit l’’historique SCD 2. La fenêtre d’’un mois sur les faits est un compromis courant en finance (clôture mensuelle).'
Header $s 'Modes de chargement' 'Tout en delta : aucune clé de substitution n’’est renumérotée' | Out-Null
Table $s 48 125 864 @(
    @('Table', 'Mode', 'Pourquoi'),
    @('DimDate', 'Incrémental', 'Insère seulement les dates absentes : on étend la plage sans toucher aux faits'),
    @('DimCurrency, DimScenario, DimAccount', 'Delta SCD 1', 'Correction de libellé = écrasement ; un TRUNCATE casserait les clés étrangères'),
    @('DimDepartmentGroup', 'Delta SCD 1', 'Nouveaux groupes de l’’OLTP ajoutés sous la racine « Corporate »'),
    @('DimOrganization', 'SCD 1 + SCD 2', 'Détention, devise et rattachement changent le périmètre : l’’historique est conservé'),
    @('FactFinance', 'Fenêtre glissante', 'Supprime puis recharge depuis le 1er jour du dernier mois chargé : capte les écritures tardives, idempotent')
) @(0.25, 0.15, 0.60) 13 @(5) | Out-Null
Box $s 48 400 864 70 $TINT | Out-Null
Txt $s 66 414 200 44 '33' 34 $ORANGE $HEAD $true | Out-Null
Txt $s 140 418 754 44 'faits rechargés à la 2e exécution (fenêtre de décembre 2013) au lieu de 39 409 ; 0 insertion dans les dimensions inchangées' 14 $NAVY | Out-Null
Footer $s 'Mesuré avec etl.LoadLog après deux exécutions successives de Master.dtsx'

# ---------------------------------------------------------------- 6. SCD
$s = NewSlide $WHITE 'Choix des attributs : ce qui modifie le périmètre de consolidation est historisé ; une simple correction de libellé ne l’’est pas. Les versions courantes sont rattachées à la version courante de leur parent ; les versions fermées gardent leur ancien parent (vision « telle qu’’elle était »).'
Header $s 'Dimension à variation lente' 'France passe de 50 % à 75 % de détention : le passé reste à 50 %' $ORANGE | Out-Null
Table $s 48 125 864 @(
    @('Clé', 'Entité', 'Détention', 'Début', 'Fin', 'Courante', 'Faits'),
    @('11', 'France', '50 %', '1900-01-01', '2013-07-01', 'non', '3 657'),
    @('16', 'France', '75 %', '2013-07-01', '9999-12-31', 'oui', '1 006'),
    @('12', 'Germany Division', '25 %', '1900-01-01', '9999-12-31', 'oui', '2 647')
) @(0.08, 0.22, 0.12, 0.16, 0.16, 0.12, 0.14) 13 @(3) | Out-Null
Card $s 48 260 420 110 'Type 2 : historisation' 'Détention, devise, parent. La version courante est fermée et une nouvelle est ouverte ; chaque fait rejoint la version valide à sa date.' $ORANGE
Card $s 492 260 420 110 'Type 1 : écrasement' 'Le nom « Germany » corrigé en « Germany Division » sur toutes les versions, sans créer d’’historique.' $BLUE
Footer $s 'Démo : sql\05_demo_scd_changements.sql, puis Master avec ScdEffectiveDate = 2013-07-01'

# ---------------------------------------------------------------- 7. SSIS
$s = NewSlide $TINT 'Pourquoi des procédures plutôt que la transformation SCD de SSIS : celle-ci exécute une commande OLE DB par ligne et ne sait pas re-rattacher une hiérarchie parent-enfant après historisation. Le flux SSIS garde l’’extraction, le typage et les lookups.'
Header $s 'Implémentation SSIS' 'Neuf packages, un même schéma : vider, extraire, appliquer' | Out-Null
Card $s 48 135 272 140 'Flux de données' 'Source plate UTF-8 → Data Conversion ; Lookup CurrencyKey ; Row Count ; destinations OLE DB en chargement rapide'
Card $s 344 135 272 140 'Logique ensembliste' 'SCD et résolution des clés dans des procédures T-SQL appelées par des tâches SQL : bien plus rapide que la transformation SCD ligne à ligne'
Card $s 640 135 272 140 'Paramètres de projet' 'Serveur, bases sources, chemin du fichier, date de début de DimDate, date d’’effet SCD, rechargement forcé des faits'
Txt $s 48 300 864 60 'Packages : LoadDimDate · LoadDimCurrency · LoadDimScenario · LoadDimDepartmentGroup · LoadDimAccount · LoadDimOrganization · LoadFactFinance · ProcessCube · Master' 14 $NAVY | Out-Null
Box $s 48 380 864 56 $WHITE $LINE | Out-Null
Txt $s 66 397 828 24 'Chargement complet mesuré : 3,6 s pour l’’ETL, environ 7 s avec le traitement du cube (DTExec SQL Server 2025)' 14 $NAVY | Out-Null

# ---------------------------------------------------------------- 8. qualite
$s = NewSlide $WHITE 'Montrer 06_controles.sql dans SSMS. Insister : ces deux anomalies viennent de la source ; on les a détectées par contrôle, pas corrigées en silence.'
Header $s 'Qualité et compréhension des données' 'Zéro écart avec la source, deux anomalies d’’origine expliquées' | Out-Null
$kpis = @(@('0', 'écart de montant ou de nombre de lignes par scénario (39 409 faits)'), @('0', 'rejet : toute ligne sans clé irait dans etl.FactFinance_Reject'), @('0', 'écart entre notre DimDate et celle d’’AdventureWorksDW sur 2011-2014'))
for ($i = 0; $i -lt 3; $i++) {
    $x = 48 + $i * 296
    Box $s $x 135 272 140 $NAVY | Out-Null
    Txt $s ($x + 20) 145 232 60 $kpis[$i][0] 44 $PEACH $HEAD $true | Out-Null
    Txt $s ($x + 20) 210 232 56 $kpis[$i][1] 13 $ICE | Out-Null
}
$b = Bullets $s 48 305 864 150 @(
    'Exercice fiscal 2010 : AdventureWorksDW range janv.-juin 2010 et janv.-juin 2011 dans le même exercice ; notre règle (exercice ouvert le 1er juillet) reste cohérente.',
    'Décembre 2013 incomplet : 6 lignes de passif et aucun actif ; le bilan de fin 2013 ne s’’équilibre donc pas.'
) 15
Bold $b 'Exercice fiscal 2010 :'; Bold $b 'Décembre 2013 incomplet :'
Footer $s 'Script : sql\06_controles.sql · journal de chaque étape : etl.LoadLog'

# ---------------------------------------------------------------- 9. cube
$s = NewSlide $WHITE 'Le réel n’’est comparé au budget que sur les mois budgétés : sinon 4 ans de réel seraient rapportés à 2 ans de budget (le premier calcul donnait 249 %, le bon est 53,9 %).'
Header $s 'Cube SSAS multidimensionnel' 'Les règles comptables vivent dans le cube' | Out-Null
Card $s 48 130 420 100 'Opérateurs unaires (+, −, ~)' 'Marge brute 2012 = 35,30 M de ventes nettes − 10,73 M de coût des ventes = 24,57 M'
Card $s 492 130 420 100 'Agrégation par type de compte' 'Actif et passif : solde du dernier mois connu (LastNonEmpty) ; produits et charges : somme'
Card $s 48 250 420 100 'Scénario non agrégeable' 'Additionner Réel et Budget n’’a pas de sens : pas de membre « Tous », Réel par défaut'
Card $s 492 250 420 100 'Mesures et KPI (MDX)' 'Réel, Budget, écarts, réel N-1, cumul annuel, CA net, marges, KPI « Réalisation du budget »'
Txt $s 48 380 864 50 'Dimensions : Date (calendrier et exercice juillet-juin), Compte, Organisation, Groupe de départements, Scénario, Devise (dimension référencée via l’’organisation)' 14 $MUTED | Out-Null

# ---------------------------------------------------------------- 10-12. Power BI
$pages = @(
    @('Vue d’’ensemble : six indicateurs, tout est filtrable et explorable', 'pbi_page1_vue_ensemble.jpg', 'Démo : choisir un exercice fiscal dans le segment, cliquer sur une barre pour descendre de l’’année au trimestre puis au mois, déplier Net Income dans la matrice. Connexion directe : aucune donnée copiée dans Power BI.'),
    @('Analyse budgétaire : réel comparé au budget sur les seuls mois budgétés', 'pbi_page2_analyse_budgetaire.jpg', 'Réel 53,9 % du budget. Pour les départements de charges (montants négatifs), plus de 100 % signifie un dépassement.'),
    @('Bilan et entités : soldes de fin de période et versions SCD 2', 'pbi_page3_bilan_scd.jpg', 'Après la démo SCD, la France apparaît deux fois, libellée « jusqu’’au 01/07/2013 » et « depuis le 01/07/2013 », chaque version avec ses propres faits.')
)
foreach ($p in $pages) {
    $s = NewSlide $TINT $p[2]
    Header $s 'Restitution dynamique · Power BI' $p[0] | Out-Null
    $img = $s.Shapes.AddPicture((Join-Path $cap $p[1]), 0, -1, 108, 115, 744, 420)
    $img.Line.Visible = -1; $img.Line.ForeColor.RGB = $LINE; $img.Line.Weight = 1
    $img.AlternativeText = $p[0]
}

# ---------------------------------------------------------------- 13. limites
$s = NewSlide $WHITE 'Le sujet demande trois limites avec une amélioration chacune. La devise est la plus importante : un total consolidé n’’a de sens qu’’en devise unique.'
Header $s 'Analyse critique' 'Trois limites, trois améliorations' $ORANGE | Out-Null
$lims = @(
    @('Devises mélangées', 'Les montants sont en devise locale (USD, CAD, EUR, AUD) et les totaux les additionnent.', 'Charger les taux (FactCurrencyRate) et activer la conversion de devises du cube vers USD.'),
    @('Delta des faits limité', 'Une correction antérieure au dernier mois chargé n’’est pas captée.', 'Capture des changements (CDC ou rowversion) côté source, ou fenêtre paramétrée par clôture.'),
    @('Exploitation manuelle', 'Pas d’’ordonnancement, d’’alerte ni de catalogue de déploiement.', 'Déployer dans SSISDB, planifier Master avec SQL Server Agent, alerter sur etl.LoadLog et les rejets.')
)
for ($i = 0; $i -lt 3; $i++) {
    $y = 125 + $i * 112
    Box $s 48 $y 864 98 $(if ($i % 2) { $WHITE } else { $TINT }) $LINE | Out-Null
    $num = $s.Shapes.AddShape(9, 66, ($y + 27), 44, 44)
    $num.Fill.ForeColor.RGB = $ORANGE; $num.Line.Visible = 0
    $nt = $num.TextFrame.TextRange; $nt.Text = [string]($i + 1); $nt.Font.Size = 18; $nt.Font.Bold = -1; $nt.Font.Color.RGB = $WHITE; $nt.Font.Name = $BODY
    Txt $s 130 ($y + 14) 330 22 $lims[$i][0] 15 $NAVY $BODY $true | Out-Null
    Txt $s 130 ($y + 40) 330 50 $lims[$i][1] 12 $MUTED | Out-Null
    Txt $s 486 ($y + 14) 400 22 'Amélioration' 12 $BLUE $BODY $true | Out-Null
    Txt $s 486 ($y + 36) 400 54 $lims[$i][2] 13 $NAVY | Out-Null
}
Footer $s 'Également noté : Power BI dépend du serveur SSAS local ; le comptage de lignes subit les opérateurs unaires (mesure masquée)'

# ---------------------------------------------------------------- 14. conclusion
$s = NewSlide $NAVY 'Conclure sur les livrables et enchaîner sur la vidéo de démonstration : chargement initial, mise à jour (SCD), restitution.'
Txt $s 64 150 832 110 'Une chaîne reproductible en une commande' 40 $WHITE $HEAD $true | Out-Null
Txt $s 64 270 780 60 'tools\Reset-Tout.ps1 recrée la base, lance l’’ETL, déploie le cube et exécute les contrôles en environ une minute.' 18 $ICE | Out-Null
Txt $s 64 380 832 24 'SSIS · LightFinanceETL      SSAS · LightFinanceOLAP      Power BI · FinanceDashboard' 15 $PEACH $BODY $true | Out-Null

if (Test-Path $out) { Remove-Item $out -Force }
$pres.SaveAs($out)
if ($args -contains '-png' -or $env:PPT_EXPORT_PNG) {
    $png = $env:PPT_EXPORT_PNG
    New-Item -ItemType Directory -Force $png | Out-Null
    for ($i = 1; $i -le $pres.Slides.Count; $i++) { $pres.Slides.Item($i).Export((Join-Path $png ('slide-{0:D2}.png' -f $i)), 'PNG', 1600, 900) }
}
$pres.Close(); $ppt.Quit()
[void][Runtime.InteropServices.Marshal]::ReleaseComObject($ppt)
"OK : $out ($script:n diapositives)"
