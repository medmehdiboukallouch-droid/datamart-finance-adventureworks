SET ANSI_NULLS ON
SET QUOTED_IDENTIFIER ON
GO
/* =====================================================================
   02 : generation de la dimension Temps (DimDate) par code SQL
   ---------------------------------------------------------------------
   - Une ligne par jour entre @StartDate (date de debut a preciser) et
     @EndDate (par defaut : 31 decembre de l'annee en cours + 1).
   - Mode de chargement : incremental idempotent. Seules les dates
     absentes sont inserees : on peut relancer la procedure ou etendre
     la plage sans doublon et sans toucher aux faits deja lies.
   - Conventions identiques a AdventureWorksDW (verifiees par
     06_controles.sql) :
       * DayNumberOfWeek : 1 = dimanche
       * Exercice fiscal : commence le 1er juillet ; FiscalYear = annee
         civile du 1er juillet qui ouvre l'exercice
   - Les noms de jours/mois sont ecrits en dur (CHOOSE) au lieu de
     DATENAME : le resultat ne depend pas de la langue de la session.
   ===================================================================== */
USE [LightFinanceDW]
GO
CREATE OR ALTER PROCEDURE [etl].[usp_Generate_DimDate]
    @StartDate date,
    @EndDate   date = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET DATEFIRST 7;   -- semaine commencant le dimanche (WeekNumberOfYear)

    DECLARE @t0 datetime2(0) = SYSDATETIME(), @ins int;
    IF @EndDate IS NULL SET @EndDate = DATEFROMPARTS(YEAR(GETDATE()) + 1, 12, 31);
    IF @EndDate < @StartDate
        THROW 50001, N'@EndDate doit etre posterieure a @StartDate', 1;

    ;WITH n AS (            -- table de nombres : 0 .. nb jours - 1
        SELECT TOP (DATEDIFF(DAY, @StartDate, @EndDate) + 1)
               ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS i
        FROM sys.all_objects a CROSS JOIN sys.all_objects b
    ),
    d AS (
        SELECT DATEADD(DAY, i, @StartDate) AS dt FROM n
    ),
    c AS (
        SELECT dt,
               (DATEDIFF(DAY, '19000107', dt) % 7) + 1 AS dow,   -- 1900-01-07 = dimanche
               MONTH(dt) AS m
        FROM d
    )
    INSERT INTO dbo.DimDate (
        DateKey, FullDateAlternateKey, DayNumberOfWeek,
        EnglishDayNameOfWeek, SpanishDayNameOfWeek, FrenchDayNameOfWeek,
        DayNumberOfMonth, DayNumberOfYear, WeekNumberOfYear,
        EnglishMonthName, SpanishMonthName, FrenchMonthName,
        MonthNumberOfYear, CalendarQuarter, CalendarYear, CalendarSemester,
        FiscalQuarter, FiscalYear, FiscalSemester)
    SELECT
        CONVERT(int, CONVERT(char(8), dt, 112)),
        dt,
        dow,
        CHOOSE(dow, N'Sunday', N'Monday', N'Tuesday', N'Wednesday', N'Thursday', N'Friday', N'Saturday'),
        CHOOSE(dow, N'Domingo', N'Lunes', N'Martes', N'Miércoles', N'Jueves', N'Viernes', N'Sábado'),
        CHOOSE(dow, N'Dimanche', N'Lundi', N'Mardi', N'Mercredi', N'Jeudi', N'Vendredi', N'Samedi'),
        DAY(dt),
        DATEPART(DAYOFYEAR, dt),
        DATEPART(WEEK, dt),
        CHOOSE(m, N'January', N'February', N'March', N'April', N'May', N'June',
                  N'July', N'August', N'September', N'October', N'November', N'December'),
        CHOOSE(m, N'Enero', N'Febrero', N'Marzo', N'Abril', N'Mayo', N'Junio',
                  N'Julio', N'Agosto', N'Septiembre', N'Octubre', N'Noviembre', N'Diciembre'),
        CHOOSE(m, N'Janvier', N'Février', N'Mars', N'Avril', N'Mai', N'Juin',
                  N'Juillet', N'Août', N'Septembre', N'Octobre', N'Novembre', N'Décembre'),
        m,
        DATEPART(QUARTER, dt),
        YEAR(dt),
        CASE WHEN m <= 6 THEN 1 ELSE 2 END,
        ((m + 5) % 12) / 3 + 1,                         -- juillet -> T1 fiscal
        YEAR(DATEADD(MONTH, -6, dt)),                   -- exercice ouvert le 1er juillet
        CASE WHEN m >= 7 THEN 1 ELSE 2 END
    FROM c
    WHERE NOT EXISTS (SELECT 1 FROM dbo.DimDate x WHERE x.FullDateAlternateKey = c.dt);

    SET @ins = @@ROWCOUNT;

    INSERT INTO etl.LoadLog (Step, LoadMode, StartTime, EndTime, RowsRead, RowsInserted, Detail)
    VALUES (N'DimDate', N'Incremental (generation)', @t0, SYSDATETIME(),
            DATEDIFF(DAY, @StartDate, @EndDate) + 1, @ins,
            CONCAT(N'Plage ', @StartDate, N' -> ', @EndDate));
END
GO
