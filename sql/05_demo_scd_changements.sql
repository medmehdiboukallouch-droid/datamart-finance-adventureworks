SET ANSI_NULLS ON
SET QUOTED_IDENTIFIER ON
GO
/* =====================================================================
   05 : scenario de demonstration du mode delta / SCD (pour la video)
   ---------------------------------------------------------------------
   On simule des evenements metier DANS LES SOURCES, puis on relance
   l'ETL : seules les differences doivent etre appliquees.

   Etapes :
     A. executer la partie 1 ci-dessous (modifie les sources)
     B. relancer Master.dtsx avec ScdEffectiveDate = 2013-07-01
        et FactReloadFromDateKey = 20130701
        (changements effectifs au debut de l'exercice fiscal 2013-2014) :
        tools\SsisRunner\RunSsis.exe <ispac> Master.dtsx ScdEffectiveDate=2013-07-01 FactReloadFromDateKey=20130701
        ou, dans Visual Studio, modifier ces deux valeurs dans Project.params
     C. executer 06_controles.sql (requetes 6 et 7) et parcourir le cube
     D. executer 05b_demo_scd_restauration.sql (restaure les sources d'origine)
   ===================================================================== */

/* ---------- PARTIE 1 : changements dans les sources ---------------- */

-- SCD 2 : AdventureWorks porte sa detention de la filiale France de 50 % a 75 %
UPDATE AdventureWorksDW.dbo.DimOrganization SET PercentageOfOwnership = N'.75'
WHERE OrganizationKey = 11;      -- France

-- SCD 2 : la division canadienne passe sous la direction "USA Operations"
UPDATE AdventureWorksDW.dbo.DimOrganization SET ParentOrganizationKey = 14
WHERE OrganizationKey = 8;       -- Canadian Division (parent d'origine : 2)

-- SCD 1 : correction du libelle (pas d'historique)
UPDATE AdventureWorksDW.dbo.DimOrganization SET OrganizationName = N'Germany Division'
WHERE OrganizationKey = 12;      -- Germany

-- SCD 1 sur DimCurrency : le fichier plat est corrige a la main
--   (ouvrir data\SampleCurrencyList.txt et remplacer "EURO" par "Euro",
--    puis relancer : 1 ligne mise a jour dans etl.LoadLog)

-- Nouveau membre dans la base transactionnelle (DimDepartmentGroup, OLTP)
INSERT INTO AdventureWorks.HumanResources.Department (Name, GroupName, ModifiedDate)
VALUES (N'Treasury', N'Finance and Treasury', GETDATE());
GO

/* ---------- PARTIE 2 : restauration des sources -------------------- */
/*
UPDATE AdventureWorksDW.dbo.DimOrganization SET PercentageOfOwnership = N'.50' WHERE OrganizationKey = 11;
UPDATE AdventureWorksDW.dbo.DimOrganization SET ParentOrganizationKey = 2      WHERE OrganizationKey = 8;
UPDATE AdventureWorksDW.dbo.DimOrganization SET OrganizationName = N'Germany'  WHERE OrganizationKey = 12;
DELETE FROM AdventureWorks.HumanResources.Department WHERE Name = N'Treasury' AND GroupName = N'Finance and Treasury';
*/
