SET ANSI_NULLS ON
SET QUOTED_IDENTIFIER ON
GO
-- 07 : historique SCD de DimOrganization (France, Canadian Division, Germany) et dernier passage de l'ETL
USE [LightFinanceDW]
GO
SET NOCOUNT ON;
SELECT o.OrganizationAlternateKey AS CleMetier, o.OrganizationKey AS CleSubst, o.OrganizationName AS Entite, o.PercentageOfOwnership AS Detention, o.ParentOrganizationKey AS Parent, o.RowStartDate AS Debut, o.RowEndDate AS Fin, o.IsCurrent AS Courante, (SELECT COUNT(*) FROM dbo.FactFinance f WHERE f.OrganizationKey = o.OrganizationKey) AS NbFaits
FROM dbo.DimOrganization o WHERE o.OrganizationAlternateKey IN (8, 11, 12) ORDER BY 1, 6;

SELECT TOP 7 Step, LoadMode, RowsInserted, RowsUpdated, RowsHistorized, RowsDeleted, Detail FROM etl.LoadLog ORDER BY LoadLogId DESC;
