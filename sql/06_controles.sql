SET ANSI_NULLS ON
SET QUOTED_IDENTIFIER ON
GO
/* =====================================================================
   06 : controles de qualite apres chargement (a montrer dans la demo)
   Chaque requete doit renvoyer le resultat indique en commentaire.
   ===================================================================== */
USE [LightFinanceDW]
GO

-- 1. Volumetrie du datamart
SELECT 'DimDate' AS TableName, COUNT(*) AS NbLignes FROM dbo.DimDate
UNION ALL SELECT 'DimCurrency', COUNT(*) FROM dbo.DimCurrency
UNION ALL SELECT 'DimScenario', COUNT(*) FROM dbo.DimScenario
UNION ALL SELECT 'DimDepartmentGroup', COUNT(*) FROM dbo.DimDepartmentGroup
UNION ALL SELECT 'DimAccount', COUNT(*) FROM dbo.DimAccount
UNION ALL SELECT 'DimOrganization', COUNT(*) FROM dbo.DimOrganization
UNION ALL SELECT 'FactFinance', COUNT(*) FROM dbo.FactFinance;

-- 2. DimDate generee comparee a DimDate d'AdventureWorksDW
--    attendu : 0 ecart sur 2011-2014 ; 365 ecarts en 2010, tous sur FiscalYear.
--    Anomalie de la SOURCE : AdventureWorksDW range janv.-juin 2010 ET janv.-juin 2011
--    dans l'exercice 2010 (donnees decalees de 5 ans dans les versions recentes).
--    Notre regle (exercice ouvert le 1er juillet) est appliquee de facon coherente.
SELECT YEAR(m.FullDateAlternateKey) AS Annee,
       SUM(CASE WHEN m.FiscalYear <> a.FiscalYear THEN 1 ELSE 0 END) AS EcartsFiscalYear
FROM dbo.DimDate m JOIN AdventureWorksDW.dbo.DimDate a ON a.DateKey = m.DateKey
GROUP BY YEAR(m.FullDateAlternateKey) ORDER BY 1;

SELECT COUNT(*) AS EcartsDimDate_2011_2014 FROM (
    SELECT DateKey, FullDateAlternateKey, DayNumberOfWeek, EnglishDayNameOfWeek, FrenchDayNameOfWeek,
           DayNumberOfMonth, DayNumberOfYear, WeekNumberOfYear, EnglishMonthName, FrenchMonthName,
           MonthNumberOfYear, CalendarQuarter, CalendarYear, CalendarSemester, FiscalQuarter, FiscalYear, FiscalSemester
    FROM dbo.DimDate
    WHERE FullDateAlternateKey BETWEEN '2011-01-01' AND '2014-12-31'
    EXCEPT
    SELECT DateKey, FullDateAlternateKey, DayNumberOfWeek, EnglishDayNameOfWeek, FrenchDayNameOfWeek,
           DayNumberOfMonth, DayNumberOfYear, WeekNumberOfYear, EnglishMonthName, FrenchMonthName,
           MonthNumberOfYear, CalendarQuarter, CalendarYear, CalendarSemester, FiscalQuarter, FiscalYear, FiscalSemester
    FROM AdventureWorksDW.dbo.DimDate
) x;

-- 3. Rapprochement source / cible : meme nombre de lignes et meme total
--    par scenario (attendu : ecart 0)
SELECT s.ScenarioName,
       src.NbLignes AS NbSource, tgt.NbLignes AS NbCible,
       src.Total AS TotalSource, tgt.Total AS TotalCible,
       ROUND(src.Total - tgt.Total, 2) AS Ecart
FROM dbo.DimScenario s
CROSS APPLY (SELECT COUNT(*) AS NbLignes, SUM(f.Amount) AS Total
             FROM AdventureWorksDW.dbo.FactFinance f
             JOIN AdventureWorksDW.dbo.DimScenario ss ON ss.ScenarioKey = f.ScenarioKey
             WHERE ss.ScenarioName = s.ScenarioName) src
CROSS APPLY (SELECT COUNT(*) AS NbLignes, SUM(f.Amount) AS Total
             FROM dbo.FactFinance f WHERE f.ScenarioKey = s.ScenarioKey) tgt;

-- 4. Integrite : faits orphelins (attendu : 0) et rejets
SELECT COUNT(*) AS FaitsSansDate FROM dbo.FactFinance f WHERE NOT EXISTS (SELECT 1 FROM dbo.DimDate d WHERE d.DateKey = f.DateKey);
SELECT Reason, COUNT(*) AS NbRejets FROM etl.FactFinance_Reject GROUP BY Reason;

-- 5. Hierarchies parent-enfant : nombre de racines
--    attendu : 3 pour les comptes (Bilan, Resultat net, Comptes statistiques), 1 sinon
SELECT 'DimAccount' AS Dim, COUNT(*) AS Racines FROM dbo.DimAccount WHERE ParentAccountKey IS NULL
UNION ALL SELECT 'DimOrganization (courante)', COUNT(*) FROM dbo.DimOrganization WHERE ParentOrganizationKey IS NULL AND IsCurrent = 1
UNION ALL SELECT 'DimDepartmentGroup', COUNT(*) FROM dbo.DimDepartmentGroup WHERE ParentDepartmentGroupKey IS NULL;

-- 6. SCD 2 : historique des organisations (plusieurs versions = changement historise)
SELECT OrganizationAlternateKey, OrganizationKey, OrganizationName, PercentageOfOwnership,
       c.CurrencyAlternateKey, ParentOrganizationKey, RowStartDate, RowEndDate, IsCurrent
FROM dbo.DimOrganization o
LEFT JOIN dbo.DimCurrency c ON c.CurrencyKey = o.CurrencyKey
ORDER BY OrganizationAlternateKey, RowStartDate;

-- 7. Journal des chargements (full / delta, lignes inserees, mises a jour, historisees)
SELECT LoadLogId, Step, LoadMode, StartTime, RowsRead, RowsInserted, RowsUpdated,
       RowsHistorized, RowsDeleted, RowsRejected, Detail
FROM etl.LoadLog ORDER BY LoadLogId;
