SET ANSI_NULLS ON
SET QUOTED_IDENTIFIER ON
GO
/* =====================================================================
   05b : restauration des sources apres la demonstration (05)
   Remet AdventureWorksDW et AdventureWorks dans leur etat d'origine.
   Le datamart garde l'historique (c'est le principe du SCD 2) : pour
   repartir de zero, lancer tools\Reset-Tout.ps1.
   ===================================================================== */
UPDATE AdventureWorksDW.dbo.DimOrganization SET PercentageOfOwnership = N'.50' WHERE OrganizationKey = 11;
UPDATE AdventureWorksDW.dbo.DimOrganization SET ParentOrganizationKey = 2      WHERE OrganizationKey = 8;
UPDATE AdventureWorksDW.dbo.DimOrganization SET OrganizationName = N'Germany'  WHERE OrganizationKey = 12;
DELETE FROM AdventureWorks.HumanResources.Department WHERE Name = N'Treasury' AND GroupName = N'Finance and Treasury';
GO
