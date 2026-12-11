SET ANSI_NULLS ON
SET QUOTED_IDENTIFIER ON
GO
/* =====================================================================
   03 : procedures de chargement des dimensions (staging -> datamart)
   ---------------------------------------------------------------------
   SSIS extrait les sources vers stg.*, puis appelle ces procedures.
   Elles comparent le staging au datamart sur la CLE METIER et
   n'appliquent que la difference (mode delta) :

   Dimension          Source                         Mode
   -----------------  -----------------------------  --------------------------
   DimCurrency        fichier plat SampleCurrencyList delta SCD 1 (insert + update)
   DimScenario        AdventureWorksDW                delta SCD 1
   DimDepartmentGroup AdventureWorks (OLTP)          delta SCD 1
   DimAccount         AdventureWorksDW                delta SCD 1 + parent-enfant
   DimOrganization    AdventureWorksDW                delta SCD 1 + SCD 2

   Pourquoi pas de TRUNCATE + rechargement complet : les cles de
   substitution (IDENTITY) sont referencees par FactFinance. Un
   rechargement complet les renumeroterait et casserait les faits.
   Aucune ligne n'est supprimee d'une dimension : un membre qui
   disparait de la source peut encore porter des faits historiques.
   ===================================================================== */
USE [LightFinanceDW]
GO

/* ---------------------------------------------------------------------
   DimCurrency : fichier plat -> SCD type 1
   Les cles sont inserees dans l'ordre de l'identifiant du fichier : avec
   une base vide, CurrencyKey = identifiant du fichier (1..105), comme
   dans AdventureWorksDW.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE [etl].[usp_Load_DimCurrency]
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @t0 datetime2(0) = SYSDATETIME(), @read int, @upd int, @ins int, @rej int;

    -- Nettoyage : BOM UTF-8 eventuel sur la 1re ligne, espaces, majuscules
    DECLARE @src TABLE (SourceId int NULL, Code nchar(3) NOT NULL PRIMARY KEY, Name nvarchar(50) NOT NULL);
    INSERT INTO @src (SourceId, Code, Name)
    SELECT MIN(TRY_CAST(REPLACE(REPLACE(LTRIM(RTRIM(SourceId)), NCHAR(65279), N''), N'ï»¿', N'') AS int)),
           UPPER(LTRIM(RTRIM(CurrencyAlternateKey))),
           MAX(LTRIM(RTRIM(CurrencyName)))
    FROM stg.Currency
    WHERE LEN(LTRIM(RTRIM(CurrencyAlternateKey))) = 3
      AND LEN(LTRIM(RTRIM(CurrencyName))) > 0
    GROUP BY UPPER(LTRIM(RTRIM(CurrencyAlternateKey)));

    SELECT @read = COUNT(*) FROM stg.Currency;
    SELECT @rej = @read - COUNT(*) FROM @src;   -- lignes invalides ou doublons

    BEGIN TRAN;
        UPDATE d SET d.CurrencyName = s.Name
        FROM dbo.DimCurrency d
        JOIN @src s ON s.Code = d.CurrencyAlternateKey
        WHERE d.CurrencyName <> s.Name COLLATE Latin1_General_BIN;   -- detecte aussi un changement de casse
        SET @upd = @@ROWCOUNT;

        INSERT INTO dbo.DimCurrency (CurrencyAlternateKey, CurrencyName)
        SELECT s.Code, s.Name
        FROM @src s
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DimCurrency d WHERE d.CurrencyAlternateKey = s.Code)
        ORDER BY s.SourceId;
        SET @ins = @@ROWCOUNT;
    COMMIT;

    INSERT INTO etl.LoadLog (Step, LoadMode, StartTime, EndTime, RowsRead, RowsInserted, RowsUpdated, RowsRejected)
    VALUES (N'DimCurrency', N'Delta SCD1', @t0, SYSDATETIME(), @read, @ins, @upd, @rej);
END
GO

/* ---------------------------------------------------------------------
   DimScenario : AdventureWorksDW -> SCD type 1 (cle metier = nom)
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE [etl].[usp_Load_DimScenario]
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @t0 datetime2(0) = SYSDATETIME(), @read int, @ins int;
    SELECT @read = COUNT(*) FROM stg.Scenario;

    INSERT INTO dbo.DimScenario (ScenarioName)
    SELECT s.ScenarioName
    FROM stg.Scenario s
    WHERE s.ScenarioName IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM dbo.DimScenario d WHERE d.ScenarioName = s.ScenarioName)
    ORDER BY s.SourceScenarioKey;
    SET @ins = @@ROWCOUNT;

    INSERT INTO etl.LoadLog (Step, LoadMode, StartTime, EndTime, RowsRead, RowsInserted, RowsUpdated)
    VALUES (N'DimScenario', N'Delta SCD1', @t0, SYSDATETIME(), @read, @ins, 0);
END
GO

/* ---------------------------------------------------------------------
   DimDepartmentGroup : base transactionnelle AdventureWorks
   HumanResources.Department.GroupName donne les groupes ; la racine
   "Corporate" (l'entreprise entiere) n'existe pas dans l'OLTP : elle
   est creee par l'ETL et devient le parent de tous les groupes.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE [etl].[usp_Load_DimDepartmentGroup]
    @RootName nvarchar(50) = N'Corporate'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @t0 datetime2(0) = SYSDATETIME(), @read int, @ins int = 0, @upd int, @root int;
    SELECT @read = COUNT(*) FROM stg.DepartmentGroup;

    BEGIN TRAN;
        SELECT @root = DepartmentGroupKey FROM dbo.DimDepartmentGroup
        WHERE DepartmentGroupName = @RootName AND ParentDepartmentGroupKey IS NULL;
        IF @root IS NULL
        BEGIN
            INSERT INTO dbo.DimDepartmentGroup (ParentDepartmentGroupKey, DepartmentGroupName)
            VALUES (NULL, @RootName);
            SET @root = SCOPE_IDENTITY();
            SET @ins = 1;
        END

        INSERT INTO dbo.DimDepartmentGroup (ParentDepartmentGroupKey, DepartmentGroupName)
        SELECT @root, s.DepartmentGroupName
        FROM stg.DepartmentGroup s
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DimDepartmentGroup d WHERE d.DepartmentGroupName = s.DepartmentGroupName)
        ORDER BY s.DepartmentGroupName;
        SET @ins += @@ROWCOUNT;

        -- SCD 1 sur le rattachement : tout groupe orphelin est rattache a la racine
        UPDATE dbo.DimDepartmentGroup SET ParentDepartmentGroupKey = @root
        WHERE ParentDepartmentGroupKey IS NULL AND DepartmentGroupKey <> @root;
        SET @upd = @@ROWCOUNT;
    COMMIT;

    INSERT INTO etl.LoadLog (Step, LoadMode, StartTime, EndTime, RowsRead, RowsInserted, RowsUpdated)
    VALUES (N'DimDepartmentGroup', N'Delta SCD1 (OLTP)', @t0, SYSDATETIME(), @read, @ins, @upd);
END
GO

/* ---------------------------------------------------------------------
   DimAccount : AdventureWorksDW -> SCD type 1, hierarchie parent-enfant
   1) mise a jour des attributs modifies ; 2) insertion des nouveaux
   comptes ; 3) resolution de ParentAccountKey via la cle metier du
   parent (les cles de substitution different de celles de la source).
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE [etl].[usp_Load_DimAccount]
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @t0 datetime2(0) = SYSDATETIME(), @read int, @ins int, @upd int;
    SELECT @read = COUNT(*) FROM stg.Account;

    BEGIN TRAN;
        UPDATE d SET
            d.ParentAccountCodeAlternateKey = s.ParentAccountCodeAlternateKey,
            d.AccountDescription  = s.AccountDescription,
            d.AccountType         = s.AccountType,
            d.Operator            = s.Operator,
            d.CustomMembers       = s.CustomMembers,
            d.ValueType           = s.ValueType,
            d.CustomMemberOptions = s.CustomMemberOptions
        FROM dbo.DimAccount d
        JOIN stg.Account s ON s.AccountCodeAlternateKey = d.AccountCodeAlternateKey
        WHERE EXISTS (SELECT d.ParentAccountCodeAlternateKey, d.AccountDescription, d.AccountType, d.Operator,
                             d.CustomMembers, d.ValueType, d.CustomMemberOptions
                      EXCEPT
                      SELECT s.ParentAccountCodeAlternateKey, s.AccountDescription, s.AccountType, s.Operator,
                             s.CustomMembers, s.ValueType, s.CustomMemberOptions);   -- comparaison NULL-safe
        SET @upd = @@ROWCOUNT;

        INSERT INTO dbo.DimAccount (AccountCodeAlternateKey, ParentAccountCodeAlternateKey, AccountDescription,
                                    AccountType, Operator, CustomMembers, ValueType, CustomMemberOptions)
        SELECT s.AccountCodeAlternateKey, s.ParentAccountCodeAlternateKey, s.AccountDescription,
               s.AccountType, s.Operator, s.CustomMembers, s.ValueType, s.CustomMemberOptions
        FROM stg.Account s
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DimAccount d WHERE d.AccountCodeAlternateKey = s.AccountCodeAlternateKey)
        ORDER BY s.SourceAccountKey;
        SET @ins = @@ROWCOUNT;

        UPDATE c SET c.ParentAccountKey = p.AccountKey
        FROM dbo.DimAccount c
        LEFT JOIN dbo.DimAccount p ON p.AccountCodeAlternateKey = c.ParentAccountCodeAlternateKey
        WHERE ISNULL(c.ParentAccountKey, -1) <> ISNULL(p.AccountKey, -1);
    COMMIT;

    INSERT INTO etl.LoadLog (Step, LoadMode, StartTime, EndTime, RowsRead, RowsInserted, RowsUpdated)
    VALUES (N'DimAccount', N'Delta SCD1', @t0, SYSDATETIME(), @read, @ins, @upd);
END
GO

/* ---------------------------------------------------------------------
   DimOrganization : AdventureWorksDW -> SCD type 1 + type 2
   - Cle metier : OrganizationAlternateKey (= OrganizationKey source)
   - Type 1 (ecrasement, sur toutes les versions) : OrganizationName
     -> une correction de libelle ne cree pas d'historique.
   - Type 2 (historisation) : PercentageOfOwnership, CurrencyKey,
     ParentOrganizationAlternateKey
     -> le pourcentage de detention, la devise et le rattachement
        changent le perimetre de consolidation : les faits passes
        doivent rester rattaches a l'ancienne version.
   - Intervalles semi-ouverts [RowStartDate, RowEndDate[ ; la 1re
     version d'un membre commence au 1900-01-01 pour couvrir tous
     les faits historiques.
   - @EffectiveDate : date d'effet des changements (par defaut
     aujourd'hui ; parametrable pour la demo).
   - Hierarchie : apres historisation, les versions COURANTES pointent
     vers la version courante de leur parent ; les versions fermees
     gardent leur ancien parent (vision "telle qu'elle etait").
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE [etl].[usp_Load_DimOrganization]
    @EffectiveDate date = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @t0 datetime2(0) = SYSDATETIME(), @read int, @ins int, @t1 int, @t2 int, @rej int;
    IF @EffectiveDate IS NULL SET @EffectiveDate = CAST(GETDATE() AS date);
    SELECT @read = COUNT(*) FROM stg.Organization;
    SELECT @rej = COUNT(*) FROM stg.Organization WHERE CurrencyAlternateKey IS NOT NULL AND CurrencyKey IS NULL;

    DECLARE @changed TABLE (OrganizationAlternateKey int PRIMARY KEY);

    BEGIN TRAN;
        -- 1) SCD type 1 : libelle, sur toutes les versions du membre
        UPDATE d SET d.OrganizationName = s.OrganizationName
        FROM dbo.DimOrganization d
        JOIN stg.Organization s ON s.OrganizationAlternateKey = d.OrganizationAlternateKey
        WHERE ISNULL(d.OrganizationName, N'') <> ISNULL(s.OrganizationName, N'');
        SET @t1 = @@ROWCOUNT;

        -- 2) SCD type 2 : fermeture de la version courante si un attribut historise change
        UPDATE d SET d.RowEndDate = @EffectiveDate, d.IsCurrent = 0
        OUTPUT inserted.OrganizationAlternateKey INTO @changed
        FROM dbo.DimOrganization d
        JOIN stg.Organization s ON s.OrganizationAlternateKey = d.OrganizationAlternateKey
        WHERE d.IsCurrent = 1
          AND d.RowStartDate < @EffectiveDate        -- pas deux versions le meme jour
          AND EXISTS (SELECT d.PercentageOfOwnership, d.CurrencyKey, d.ParentOrganizationAlternateKey
                      EXCEPT
                      SELECT s.PercentageOfOwnership, s.CurrencyKey, s.ParentOrganizationAlternateKey);
        SET @t2 = @@ROWCOUNT;

        -- 2 bis) changement le jour meme de la creation de la version : simple mise a jour
        UPDATE d SET d.PercentageOfOwnership = s.PercentageOfOwnership,
                     d.CurrencyKey = s.CurrencyKey,
                     d.ParentOrganizationAlternateKey = s.ParentOrganizationAlternateKey
        FROM dbo.DimOrganization d
        JOIN stg.Organization s ON s.OrganizationAlternateKey = d.OrganizationAlternateKey
        WHERE d.IsCurrent = 1 AND d.RowStartDate >= @EffectiveDate
          AND EXISTS (SELECT d.PercentageOfOwnership, d.CurrencyKey, d.ParentOrganizationAlternateKey
                      EXCEPT
                      SELECT s.PercentageOfOwnership, s.CurrencyKey, s.ParentOrganizationAlternateKey);
        SET @t1 += @@ROWCOUNT;

        -- 3) nouvelle version pour les membres historises
        INSERT INTO dbo.DimOrganization (PercentageOfOwnership, OrganizationName, CurrencyKey,
                                         OrganizationAlternateKey, ParentOrganizationAlternateKey,
                                         RowStartDate, RowEndDate, IsCurrent)
        SELECT s.PercentageOfOwnership, s.OrganizationName, s.CurrencyKey,
               s.OrganizationAlternateKey, s.ParentOrganizationAlternateKey,
               @EffectiveDate, '99991231', 1
        FROM stg.Organization s
        JOIN @changed c ON c.OrganizationAlternateKey = s.OrganizationAlternateKey
        ORDER BY s.OrganizationAlternateKey;

        -- 4) nouveaux membres (jamais vus) : premiere version ouverte depuis 1900
        INSERT INTO dbo.DimOrganization (PercentageOfOwnership, OrganizationName, CurrencyKey,
                                         OrganizationAlternateKey, ParentOrganizationAlternateKey,
                                         RowStartDate, RowEndDate, IsCurrent)
        SELECT s.PercentageOfOwnership, s.OrganizationName, s.CurrencyKey,
               s.OrganizationAlternateKey, s.ParentOrganizationAlternateKey,
               '19000101', '99991231', 1
        FROM stg.Organization s
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DimOrganization d WHERE d.OrganizationAlternateKey = s.OrganizationAlternateKey)
        ORDER BY s.OrganizationAlternateKey;
        SET @ins = @@ROWCOUNT;

        -- 5) hierarchie : versions courantes -> version courante du parent
        UPDATE c SET c.ParentOrganizationKey = p.OrganizationKey
        FROM dbo.DimOrganization c
        LEFT JOIN dbo.DimOrganization p
               ON p.OrganizationAlternateKey = c.ParentOrganizationAlternateKey AND p.IsCurrent = 1
        WHERE c.IsCurrent = 1
          AND ISNULL(c.ParentOrganizationKey, -1) <> ISNULL(p.OrganizationKey, -1);
    COMMIT;

    INSERT INTO etl.LoadLog (Step, LoadMode, StartTime, EndTime, RowsRead, RowsInserted, RowsUpdated, RowsHistorized, RowsRejected, Detail)
    VALUES (N'DimOrganization', N'Delta SCD1+SCD2', @t0, SYSDATETIME(), @read, @ins, @t1, @t2, @rej,
            CONCAT(N'Date d''effet ', @EffectiveDate));
END
GO
