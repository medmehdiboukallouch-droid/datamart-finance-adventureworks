SET ANSI_NULLS ON
SET QUOTED_IDENTIFIER ON
GO
/* =====================================================================
   09 : contrôle négatif. Une écriture dont la date n'existe pas dans
   DimDate doit être REJETÉE (tracée dans etl.FactFinance_Reject) et ne
   pas toucher aux faits existants. Tout est annulé à la fin (ROLLBACK).
   ===================================================================== */
USE [LightFinanceDW]
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRAN;

SELECT COUNT(*) AS FaitsAvant FROM dbo.FactFinance;

-- Lot simulé : une seule écriture, datée du 31/12/2099 (absente du calendrier)
TRUNCATE TABLE stg.Finance;
INSERT INTO stg.Finance (SourceFinanceKey, DateKey, OrganizationAlternateKey, DepartmentGroupName,
                         ScenarioName, AccountCodeAlternateKey, Amount, [Date])
VALUES (-1, 20991231, 11, N'Sales and Marketing', N'Actual', 4200, 1234.56, '20991231');

-- Chargement de la fenêtre 31/12/2099 : aucun fait existant n'est dans cette fenêtre
EXEC etl.usp_Load_FactFinance @FromDateKey = 20991231;

SELECT TOP 1 Reason AS MotifDuRejet, SourceFinanceKey, DateKey, Amount
FROM etl.FactFinance_Reject ORDER BY RejectId DESC;

SELECT COUNT(*) AS FaitsApres,
       CASE WHEN COUNT(*) = 39409 THEN 'PASS : faits conservés' ELSE 'ÉCHEC' END AS Resultat
FROM dbo.FactFinance;

ROLLBACK;   -- le test ne laisse aucune trace
SELECT COUNT(*) AS RejetsApresRollback FROM etl.FactFinance_Reject;
