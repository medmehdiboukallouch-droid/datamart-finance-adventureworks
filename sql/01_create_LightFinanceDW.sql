SET ANSI_NULLS ON
SET QUOTED_IDENTIFIER ON
GO
/* =====================================================================
   Mini-projet Datamart Finance - 01 : creation de LightFinanceDW
   ---------------------------------------------------------------------
   - Tables du datamart : DDL du sujet (code support), a l'identique.
   - Ajouts, chacun justifie dans le rapport :
       * DimOrganization : cle metier + colonnes d'historisation (SCD 2)
       * FactFinance     : cle primaire + index sur DateKey (rechargement
                           incremental par fenetre de dates)
   - Schema stg : zone de transit (staging) alimentee par SSIS
   - Schema etl : procedures de chargement, journal, rejets
   ATTENTION : le script SUPPRIME puis recree la base (reconstruction
   complete). A n'executer qu'au premier deploiement ou pour repartir
   de zero.
   ===================================================================== */
USE [master]
GO
IF DB_ID(N'LightFinanceDW') IS NOT NULL
BEGIN
    ALTER DATABASE [LightFinanceDW] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE [LightFinanceDW];
END
GO
CREATE DATABASE [LightFinanceDW]
GO
ALTER DATABASE [LightFinanceDW] SET RECOVERY SIMPLE
GO
USE [LightFinanceDW]
GO
CREATE SCHEMA [stg] AUTHORIZATION [dbo]
GO
CREATE SCHEMA [etl] AUTHORIZATION [dbo]
GO

/* ---------------------------------------------------------------------
   1. Tables du datamart (code support du sujet)
   --------------------------------------------------------------------- */
CREATE TABLE [dbo].[DimAccount](
    [AccountKey] [int] IDENTITY(1,1) NOT NULL,
    [ParentAccountKey] [int] NULL,
    [AccountCodeAlternateKey] [int] NULL,
    [ParentAccountCodeAlternateKey] [int] NULL,
    [AccountDescription] [nvarchar](50) NULL,
    [AccountType] [nvarchar](50) NULL,
    [Operator] [nvarchar](50) NULL,
    [CustomMembers] [nvarchar](300) NULL,
    [ValueType] [nvarchar](50) NULL,
    [CustomMemberOptions] [nvarchar](200) NULL,
    CONSTRAINT [PK_DimAccount] PRIMARY KEY CLUSTERED ([AccountKey] ASC)
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[DimAccount] WITH CHECK ADD CONSTRAINT [FK_DimAccount_DimAccount]
    FOREIGN KEY([ParentAccountKey]) REFERENCES [dbo].[DimAccount] ([AccountKey])
GO

CREATE TABLE [dbo].[DimScenario](
    [ScenarioKey] [int] IDENTITY(1,1) NOT NULL,
    [ScenarioName] [nvarchar](50) NULL,
    CONSTRAINT [PK_DimScenario] PRIMARY KEY CLUSTERED ([ScenarioKey] ASC)
) ON [PRIMARY]
GO

CREATE TABLE [dbo].[DimDate](
    [DateKey] [int] NOT NULL,
    [FullDateAlternateKey] [date] NOT NULL,
    [DayNumberOfWeek] [tinyint] NOT NULL,
    [EnglishDayNameOfWeek] [nvarchar](10) NOT NULL,
    [SpanishDayNameOfWeek] [nvarchar](10) NOT NULL,
    [FrenchDayNameOfWeek] [nvarchar](10) NOT NULL,
    [DayNumberOfMonth] [tinyint] NOT NULL,
    [DayNumberOfYear] [smallint] NOT NULL,
    [WeekNumberOfYear] [tinyint] NOT NULL,
    [EnglishMonthName] [nvarchar](10) NOT NULL,
    [SpanishMonthName] [nvarchar](10) NOT NULL,
    [FrenchMonthName] [nvarchar](10) NOT NULL,
    [MonthNumberOfYear] [tinyint] NOT NULL,
    [CalendarQuarter] [tinyint] NOT NULL,
    [CalendarYear] [smallint] NOT NULL,
    [CalendarSemester] [tinyint] NOT NULL,
    [FiscalQuarter] [tinyint] NOT NULL,
    [FiscalYear] [smallint] NOT NULL,
    [FiscalSemester] [tinyint] NOT NULL,
    CONSTRAINT [PK_DimDate_DateKey] PRIMARY KEY CLUSTERED ([DateKey] ASC),
    CONSTRAINT [AK_DimDate_FullDateAlternateKey] UNIQUE NONCLUSTERED ([FullDateAlternateKey] ASC)
) ON [PRIMARY]
GO

CREATE TABLE [dbo].[DimCurrency](
    [CurrencyKey] [int] IDENTITY(1,1) NOT NULL,
    [CurrencyAlternateKey] [nchar](3) NOT NULL,
    [CurrencyName] [nvarchar](50) NOT NULL,
    CONSTRAINT [PK_DimCurrency_CurrencyKey] PRIMARY KEY CLUSTERED ([CurrencyKey] ASC),
    CONSTRAINT [AK_DimCurrency_CurrencyAlternateKey] UNIQUE NONCLUSTERED ([CurrencyAlternateKey] ASC)
) ON [PRIMARY]
GO

CREATE TABLE [dbo].[DimOrganization](
    [OrganizationKey] [int] IDENTITY(1,1) NOT NULL,
    [ParentOrganizationKey] [int] NULL,
    [PercentageOfOwnership] [nvarchar](16) NULL,
    [OrganizationName] [nvarchar](50) NULL,
    [CurrencyKey] [int] NULL,
    -- Ajouts pour la dimension a variation lente (SCD type 1 + type 2)
    [OrganizationAlternateKey] [int] NULL,              -- cle metier (cle de la source)
    [ParentOrganizationAlternateKey] [int] NULL,        -- parent exprime en cle metier
    [RowStartDate] [date] NOT NULL CONSTRAINT [DF_DimOrganization_RowStartDate] DEFAULT ('19000101'),
    [RowEndDate] [date] NOT NULL CONSTRAINT [DF_DimOrganization_RowEndDate] DEFAULT ('99991231'),
    [IsCurrent] [bit] NOT NULL CONSTRAINT [DF_DimOrganization_IsCurrent] DEFAULT (1),
    CONSTRAINT [PK_DimOrganization] PRIMARY KEY CLUSTERED ([OrganizationKey] ASC)
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[DimOrganization] WITH CHECK ADD CONSTRAINT [FK_DimOrganization_DimCurrency]
    FOREIGN KEY([CurrencyKey]) REFERENCES [dbo].[DimCurrency] ([CurrencyKey])
GO
ALTER TABLE [dbo].[DimOrganization] WITH CHECK ADD CONSTRAINT [FK_DimOrganization_DimOrganization]
    FOREIGN KEY([ParentOrganizationKey]) REFERENCES [dbo].[DimOrganization] ([OrganizationKey])
GO
-- Une seule version courante par cle metier
CREATE UNIQUE NONCLUSTERED INDEX [UX_DimOrganization_Current]
    ON [dbo].[DimOrganization] ([OrganizationAlternateKey]) WHERE [IsCurrent] = 1
GO

CREATE TABLE [dbo].[DimDepartmentGroup](
    [DepartmentGroupKey] [int] IDENTITY(1,1) NOT NULL,
    [ParentDepartmentGroupKey] [int] NULL,
    [DepartmentGroupName] [nvarchar](50) NULL,
    CONSTRAINT [PK_DimDepartmentGroup] PRIMARY KEY CLUSTERED ([DepartmentGroupKey] ASC)
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[DimDepartmentGroup] WITH CHECK ADD CONSTRAINT [FK_DimDepartmentGroup_DimDepartmentGroup]
    FOREIGN KEY([ParentDepartmentGroupKey]) REFERENCES [dbo].[DimDepartmentGroup] ([DepartmentGroupKey])
GO

CREATE TABLE [dbo].[FactFinance](
    [FinanceKey] [int] IDENTITY(1,1) NOT NULL,
    [DateKey] [int] NOT NULL,
    [OrganizationKey] [int] NOT NULL,
    [DepartmentGroupKey] [int] NOT NULL,
    [ScenarioKey] [int] NOT NULL,
    [AccountKey] [int] NOT NULL,
    [Amount] [float] NOT NULL,
    [Date] [datetime] NULL,
    -- Ajout : cle primaire (absente du code support)
    CONSTRAINT [PK_FactFinance] PRIMARY KEY CLUSTERED ([FinanceKey] ASC)
) ON [PRIMARY]
GO
ALTER TABLE [dbo].[FactFinance] WITH CHECK ADD CONSTRAINT [FK_FactFinance_DimAccount]
    FOREIGN KEY([AccountKey]) REFERENCES [dbo].[DimAccount] ([AccountKey])
GO
ALTER TABLE [dbo].[FactFinance] WITH CHECK ADD CONSTRAINT [FK_FactFinance_DimDate]
    FOREIGN KEY([DateKey]) REFERENCES [dbo].[DimDate] ([DateKey])
GO
ALTER TABLE [dbo].[FactFinance] WITH CHECK ADD CONSTRAINT [FK_FactFinance_DimDepartmentGroup]
    FOREIGN KEY([DepartmentGroupKey]) REFERENCES [dbo].[DimDepartmentGroup] ([DepartmentGroupKey])
GO
ALTER TABLE [dbo].[FactFinance] WITH CHECK ADD CONSTRAINT [FK_FactFinance_DimOrganization]
    FOREIGN KEY([OrganizationKey]) REFERENCES [dbo].[DimOrganization] ([OrganizationKey])
GO
ALTER TABLE [dbo].[FactFinance] WITH CHECK ADD CONSTRAINT [FK_FactFinance_DimScenario]
    FOREIGN KEY([ScenarioKey]) REFERENCES [dbo].[DimScenario] ([ScenarioKey])
GO
-- Ajout : le chargement delta supprime/recharge une fenetre de dates
CREATE NONCLUSTERED INDEX [IX_FactFinance_DateKey] ON [dbo].[FactFinance] ([DateKey])
GO

/* ---------------------------------------------------------------------
   2. Zone de transit (staging) : copie brute des sources, videe a
      chaque execution. Les cles de la source y sont conservees.
   --------------------------------------------------------------------- */
CREATE TABLE [stg].[Currency](
    [SourceId] [nvarchar](10) NULL,
    [CurrencyAlternateKey] [nvarchar](10) NULL,
    [CurrencyName] [nvarchar](100) NULL
)
GO
CREATE TABLE [stg].[Scenario](
    [SourceScenarioKey] [int] NOT NULL,
    [ScenarioName] [nvarchar](50) NULL
)
GO
CREATE TABLE [stg].[DepartmentGroup](
    [DepartmentGroupName] [nvarchar](50) NOT NULL,
    [FirstDepartmentID] [smallint] NULL,
    [DepartmentCount] [int] NULL
)
GO
CREATE TABLE [stg].[Account](
    [SourceAccountKey] [int] NOT NULL,
    [AccountCodeAlternateKey] [int] NULL,
    [ParentAccountCodeAlternateKey] [int] NULL,
    [AccountDescription] [nvarchar](50) NULL,
    [AccountType] [nvarchar](50) NULL,
    [Operator] [nvarchar](50) NULL,
    [CustomMembers] [nvarchar](300) NULL,
    [ValueType] [nvarchar](50) NULL,
    [CustomMemberOptions] [nvarchar](200) NULL
)
GO
CREATE TABLE [stg].[Organization](
    [OrganizationAlternateKey] [int] NOT NULL,
    [ParentOrganizationAlternateKey] [int] NULL,
    [PercentageOfOwnership] [nvarchar](16) NULL,
    [OrganizationName] [nvarchar](50) NULL,
    [CurrencyAlternateKey] [nchar](3) NULL,
    [CurrencyKey] [int] NULL                 -- resolue par le Lookup SSIS
)
GO
CREATE TABLE [stg].[Finance](
    [SourceFinanceKey] [int] NOT NULL,
    [DateKey] [int] NOT NULL,
    [OrganizationAlternateKey] [int] NOT NULL,
    [DepartmentGroupName] [nvarchar](50) NULL,
    [ScenarioName] [nvarchar](50) NULL,
    [AccountCodeAlternateKey] [int] NULL,
    [Amount] [float] NOT NULL,
    [Date] [datetime] NULL
)
GO

/* ---------------------------------------------------------------------
   3. Tables techniques de l'ETL
   --------------------------------------------------------------------- */
CREATE TABLE [etl].[LoadLog](
    [LoadLogId] [int] IDENTITY(1,1) NOT NULL CONSTRAINT [PK_LoadLog] PRIMARY KEY,
    [Step] [nvarchar](50) NOT NULL,
    [LoadMode] [nvarchar](30) NOT NULL,
    [StartTime] [datetime2](0) NOT NULL,
    [EndTime] [datetime2](0) NULL,
    [RowsRead] [int] NULL,
    [RowsInserted] [int] NULL,
    [RowsUpdated] [int] NULL,
    [RowsHistorized] [int] NULL,
    [RowsDeleted] [int] NULL,
    [RowsRejected] [int] NULL,
    [Detail] [nvarchar](400) NULL
)
GO
CREATE TABLE [etl].[FactFinance_Reject](
    [RejectId] [int] IDENTITY(1,1) NOT NULL CONSTRAINT [PK_FactFinance_Reject] PRIMARY KEY,
    [RejectTime] [datetime2](0) NOT NULL CONSTRAINT [DF_FactFinance_Reject_Time] DEFAULT (SYSDATETIME()),
    [Reason] [nvarchar](200) NOT NULL,
    [SourceFinanceKey] [int] NULL,
    [DateKey] [int] NULL,
    [OrganizationAlternateKey] [int] NULL,
    [DepartmentGroupName] [nvarchar](50) NULL,
    [ScenarioName] [nvarchar](50) NULL,
    [AccountCodeAlternateKey] [int] NULL,
    [Amount] [float] NULL
)
GO

/* ---------------------------------------------------------------------
   4. Acces en lecture pour le compte de service SSAS (traitement du cube)
   --------------------------------------------------------------------- */
BEGIN TRY
    IF SUSER_ID(N'NT Service\MSSQLServerOLAPService') IS NULL
        CREATE LOGIN [NT Service\MSSQLServerOLAPService] FROM WINDOWS;
    CREATE USER [NT Service\MSSQLServerOLAPService] FOR LOGIN [NT Service\MSSQLServerOLAPService];
    ALTER ROLE [db_datareader] ADD MEMBER [NT Service\MSSQLServerOLAPService];
    PRINT 'Acces SSAS accorde.';
END TRY
BEGIN CATCH
    PRINT 'SSAS non installe : acces a accorder plus tard (' + ERROR_MESSAGE() + ')';
END CATCH
GO
