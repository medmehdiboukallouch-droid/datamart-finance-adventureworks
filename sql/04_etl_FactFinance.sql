SET ANSI_NULLS ON
SET QUOTED_IDENTIFIER ON
GO
/* =====================================================================
   04 : chargement de la table de faits FactFinance
   ---------------------------------------------------------------------
   Mode : DELTA par fenetre glissante (delete + insert).
   - Le filigrane (watermark) est le 1er jour du mois de la derniere
     date chargee. SSIS n'extrait de la source que les lignes dont
     DateKey >= filigrane ; la procedure supprime puis recharge cette
     meme fenetre.
   - Recharger le dernier mois (et pas seulement les nouvelles lignes)
     capte les ecritures tardives et les corrections du mois en cours,
     frequentes en finance (cloture mensuelle).
   - Relancer le chargement ne cree pas de doublon (idempotent).
   - @FromDateKey > 0 force le rechargement a partir d'une date
     (parametre de projet SSIS FactReloadFromDateKey) ; 0 = automatique,
     et une table vide donne un chargement complet.
   Resolution des cles : par cle metier ; l'organisation est cherchee
   dans la version SCD2 valide a la date du fait. Les lignes sans
   correspondance vont dans etl.FactFinance_Reject (pas de perte
   silencieuse).
   ===================================================================== */
USE [LightFinanceDW]
GO

CREATE OR ALTER PROCEDURE [etl].[usp_Get_FactFinance_FromDateKey]
    @ForcedFromDateKey int = 0
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @maxDate date;
    SELECT @maxDate = MAX(d.FullDateAlternateKey)
    FROM dbo.FactFinance f JOIN dbo.DimDate d ON d.DateKey = f.DateKey;

    SELECT CASE
             WHEN @ForcedFromDateKey > 0 THEN @ForcedFromDateKey
             WHEN @maxDate IS NULL       THEN 0                     -- table vide : chargement complet
             ELSE CONVERT(int, CONVERT(char(8), DATEFROMPARTS(YEAR(@maxDate), MONTH(@maxDate), 1), 112))
           END AS FromDateKey;
END
GO

CREATE OR ALTER PROCEDURE [etl].[usp_Load_FactFinance]
    @FromDateKey int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @t0 datetime2(0) = SYSDATETIME(), @read int, @del int, @ins int, @rej int;
    SELECT @read = COUNT(*) FROM stg.Finance;

    -- Resolution des cles de substitution
    SELECT s.SourceFinanceKey, s.DateKey, s.OrganizationAlternateKey, s.DepartmentGroupName,
           s.ScenarioName, s.AccountCodeAlternateKey, s.Amount, s.[Date],
           dd.DateKey AS DimDateKey, o.OrganizationKey, g.DepartmentGroupKey, sc.ScenarioKey, a.AccountKey
    INTO #resolved
    FROM stg.Finance s
    LEFT JOIN dbo.DimDate dd             ON dd.DateKey = s.DateKey
    LEFT JOIN dbo.DimOrganization o      ON o.OrganizationAlternateKey = s.OrganizationAlternateKey
                                        AND dd.FullDateAlternateKey >= o.RowStartDate
                                        AND dd.FullDateAlternateKey <  o.RowEndDate
    LEFT JOIN dbo.DimDepartmentGroup g   ON g.DepartmentGroupName = s.DepartmentGroupName
    LEFT JOIN dbo.DimScenario sc         ON sc.ScenarioName = s.ScenarioName
    LEFT JOIN dbo.DimAccount a           ON a.AccountCodeAlternateKey = s.AccountCodeAlternateKey;

    BEGIN TRAN;
        DELETE FROM dbo.FactFinance WHERE DateKey >= @FromDateKey;
        SET @del = @@ROWCOUNT;

        INSERT INTO dbo.FactFinance (DateKey, OrganizationKey, DepartmentGroupKey, ScenarioKey, AccountKey, Amount, [Date])
        SELECT DimDateKey, OrganizationKey, DepartmentGroupKey, ScenarioKey, AccountKey, Amount, [Date]
        FROM #resolved
        WHERE DimDateKey IS NOT NULL AND OrganizationKey IS NOT NULL AND DepartmentGroupKey IS NOT NULL
          AND ScenarioKey IS NOT NULL AND AccountKey IS NOT NULL
        ORDER BY DimDateKey, SourceFinanceKey;
        SET @ins = @@ROWCOUNT;

        INSERT INTO etl.FactFinance_Reject (Reason, SourceFinanceKey, DateKey, OrganizationAlternateKey,
                                            DepartmentGroupName, ScenarioName, AccountCodeAlternateKey, Amount)
        SELECT CONCAT_WS(N', ',
                   CASE WHEN DimDateKey IS NULL THEN N'date absente de DimDate' END,
                   CASE WHEN OrganizationKey IS NULL THEN N'organisation inconnue' END,
                   CASE WHEN DepartmentGroupKey IS NULL THEN N'groupe de departements inconnu' END,
                   CASE WHEN ScenarioKey IS NULL THEN N'scenario inconnu' END,
                   CASE WHEN AccountKey IS NULL THEN N'compte inconnu' END),
               SourceFinanceKey, DateKey, OrganizationAlternateKey, DepartmentGroupName, ScenarioName,
               AccountCodeAlternateKey, Amount
        FROM #resolved
        WHERE DimDateKey IS NULL OR OrganizationKey IS NULL OR DepartmentGroupKey IS NULL
           OR ScenarioKey IS NULL OR AccountKey IS NULL;
        SET @rej = @@ROWCOUNT;
    COMMIT;

    INSERT INTO etl.LoadLog (Step, LoadMode, StartTime, EndTime, RowsRead, RowsInserted, RowsDeleted, RowsRejected, Detail)
    VALUES (N'FactFinance', CASE WHEN @FromDateKey = 0 THEN N'Complet (initial)' ELSE N'Delta fenetre glissante' END,
            @t0, SYSDATETIME(), @read, @ins, @del, @rej, CONCAT(N'DateKey >= ', @FromDateKey));
END
GO
