SET ANSI_NULLS ON
SET QUOTED_IDENTIFIER ON
GO
/* =====================================================================
   08 : chiffres de référence de l'exercice fiscal 2011-2012 (juillet 2011
   à juin 2012), recalculés en SQL SANS passer par le cube.
   Sert à prouver dans la démo que SQL, SSAS et Power BI concordent.
   - Les sous-totaux appliquent les opérateurs du plan de comptes
     (+ = ajouté, - = retranché, ~ = ignoré), comme le cube.
   - Les comptes de bilan prennent le solde du dernier mois renseigné
     de l'exercice (comme l'agrégation ByAccount / LastNonEmpty du cube).
   ===================================================================== */
USE [LightFinanceDW]
GO
DECLARE @FiscalYear smallint = 2011;      -- EF 2011-2012

-- Signe de chaque compte par rapport à chaque compte ancêtre
WITH Arbre AS (
    SELECT a.AccountKey AS Racine, a.AccountKey AS Compte, CAST(1 AS int) AS Signe
    FROM dbo.DimAccount a
    UNION ALL
    SELECT t.Racine, e.AccountKey,
           t.Signe * CASE e.Operator WHEN '+' THEN 1 WHEN '-' THEN -1 ELSE 0 END
    FROM Arbre t JOIN dbo.DimAccount e ON e.ParentAccountKey = t.Compte
),
Reel AS (
    SELECT f.AccountKey, SUM(f.Amount) AS Montant
    FROM dbo.FactFinance f
    JOIN dbo.DimDate d ON d.DateKey = f.DateKey
    JOIN dbo.DimScenario s ON s.ScenarioKey = f.ScenarioKey
    WHERE s.ScenarioName = N'Actual' AND d.FiscalYear = @FiscalYear
    GROUP BY f.AccountKey
),
Indicateurs AS (
    SELECT r.AccountCodeAlternateKey AS Code, SUM(x.Signe * ISNULL(v.Montant, 0)) AS Valeur
    FROM dbo.DimAccount r
    JOIN Arbre x ON x.Racine = r.AccountKey
    LEFT JOIN Reel v ON v.AccountKey = x.Compte
    WHERE r.AccountCodeAlternateKey IN (4100, 400, 40, 4)
    GROUP BY r.AccountCodeAlternateKey
)
SELECT
    MAX(CASE Code WHEN 4100 THEN Valeur END) AS ChiffreAffairesNet,
    MAX(CASE Code WHEN 400  THEN Valeur END) AS MargeBrute,
    MAX(CASE Code WHEN 40   THEN Valeur END) AS ResultatExploitation,
    MAX(CASE Code WHEN 4    THEN Valeur END) AS ResultatNet,
    CAST(MAX(CASE Code WHEN 400 THEN Valeur END) / MAX(CASE Code WHEN 4100 THEN Valeur END) AS decimal(6,4)) AS TauxMargeBrute
FROM Indicateurs
OPTION (MAXRECURSION 20);

-- Actif total et trésorerie : solde du dernier mois renseigné de l'exercice, compte par compte
WITH Arbre AS (
    SELECT a.AccountKey AS Racine, a.AccountKey AS Compte, CAST(1 AS int) AS Signe
    FROM dbo.DimAccount a
    UNION ALL
    SELECT t.Racine, e.AccountKey,
           t.Signe * CASE e.Operator WHEN '+' THEN 1 WHEN '-' THEN -1 ELSE 0 END
    FROM Arbre t JOIN dbo.DimAccount e ON e.ParentAccountKey = t.Compte
),
Mensuel AS (
    SELECT f.AccountKey, f.DateKey, SUM(f.Amount) AS Montant
    FROM dbo.FactFinance f
    JOIN dbo.DimDate d ON d.DateKey = f.DateKey
    JOIN dbo.DimScenario s ON s.ScenarioKey = f.ScenarioKey
    WHERE s.ScenarioName = N'Actual' AND d.FiscalYear = @FiscalYear
    GROUP BY f.AccountKey, f.DateKey
),
Solde AS (
    SELECT AccountKey, Montant
    FROM (SELECT *, ROW_NUMBER() OVER (PARTITION BY AccountKey ORDER BY DateKey DESC) AS n FROM Mensuel) z
    WHERE n = 1
)
SELECT
    SUM(CASE WHEN r.AccountCodeAlternateKey = 10   THEN x.Signe * s.Montant END) AS TotalActif,
    SUM(CASE WHEN r.AccountCodeAlternateKey = 1110 THEN x.Signe * s.Montant END) AS Tresorerie
FROM dbo.DimAccount r
JOIN Arbre x ON x.Racine = r.AccountKey
JOIN Solde s ON s.AccountKey = x.Compte
WHERE r.AccountCodeAlternateKey IN (10, 1110)
OPTION (MAXRECURSION 20);

-- Réalisation du budget (résultat net) : réel limité aux mois qui ont un budget
WITH Arbre AS (
    SELECT a.AccountKey AS Racine, a.AccountKey AS Compte, CAST(1 AS int) AS Signe
    FROM dbo.DimAccount a
    UNION ALL
    SELECT t.Racine, e.AccountKey,
           t.Signe * CASE e.Operator WHEN '+' THEN 1 WHEN '-' THEN -1 ELSE 0 END
    FROM Arbre t JOIN dbo.DimAccount e ON e.ParentAccountKey = t.Compte
),
Signe AS (
    SELECT x.Compte, x.Signe FROM Arbre x JOIN dbo.DimAccount r ON r.AccountKey = x.Racine
    WHERE r.AccountCodeAlternateKey = 4
),
Lignes AS (
    SELECT s.ScenarioName, d.CalendarYear, d.MonthNumberOfYear, f.Amount * g.Signe AS Montant
    FROM dbo.FactFinance f
    JOIN dbo.DimDate d ON d.DateKey = f.DateKey
    JOIN dbo.DimScenario s ON s.ScenarioKey = f.ScenarioKey
    JOIN Signe g ON g.Compte = f.AccountKey
    WHERE d.FiscalYear = @FiscalYear
),
MoisBudget AS (
    SELECT DISTINCT CalendarYear, MonthNumberOfYear FROM Lignes WHERE ScenarioName = N'Budget'
)
SELECT
    SUM(CASE WHEN l.ScenarioName = N'Actual' THEN l.Montant END) AS ReelMoisBudgetes,
    SUM(CASE WHEN l.ScenarioName = N'Budget' THEN l.Montant END) AS Budget,
    CAST(SUM(CASE WHEN l.ScenarioName = N'Actual' THEN l.Montant END)
       / SUM(CASE WHEN l.ScenarioName = N'Budget' THEN l.Montant END) AS decimal(6,4)) AS TauxRealisation
FROM Lignes l
JOIN MoisBudget m ON m.CalendarYear = l.CalendarYear AND m.MonthNumberOfYear = l.MonthNumberOfYear
OPTION (MAXRECURSION 20);
