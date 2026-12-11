// Generateur du cube multidimensionnel "LightFinanceOLAP" (mini-projet Datamart Finance).
// Construit la base SSAS avec AMO (objets identiques a ceux du concepteur Visual Studio),
// la deploie et la traite, puis ecrit le projet Visual Studio (.dwproj, .ds, .dsv, .dim,
// .cube, .partitions, .database) en serialisant ces memes objets (ASSL).
// Usage : BuildCube.exe <dossier projet> [serveur SSAS] [serveur SQL]
using System;
using System.Collections.Generic;
using System.Data;
using System.Data.OleDb;
using System.Data.SqlClient;
using System.IO;
using System.Text;
using System.Xml;
using Microsoft.AnalysisServices;

class BuildCube
{
    const string DbName = "LightFinanceOLAP";
    const string DsId = "LightFinanceDW";
    const string DsvId = "LightFinanceDW";
    static string SqlServer = "localhost";
    static DataSet Schema;

    static int Main(string[] args)
    {
        try
        {
            string outDir = Path.GetFullPath(args.Length > 0 ? args[0] : ".");
            string asServer = args.Length > 1 ? args[1] : "localhost";
            if (args.Length > 2) SqlServer = args[2];
            Directory.CreateDirectory(outDir);

            var db = BuildDatabase();

            using (var server = new Server())
            {
                server.Connect("Data Source=" + asServer);
                Console.WriteLine("Serveur SSAS " + server.Version + " (" + server.ServerMode + ")");
                var old = server.Databases.FindByName(DbName);
                if (old != null) { old.Drop(); Console.WriteLine("Ancienne base supprimee"); }
                server.Databases.Add(db);
                db.Update(UpdateOptions.ExpandFull);
                Console.WriteLine("Base deployee, traitement complet...");
                db.Process(ProcessType.ProcessFull);
                Console.WriteLine("Traitement termine : " + db.State);
                WriteProject(db, outDir, asServer);
                server.Disconnect();
            }
            Console.WriteLine("OK : projet ecrit dans " + outDir);
            return 0;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine(ex.ToString());
            return 1;
        }
    }

    // ================================================================== modele
    static Database BuildDatabase()
    {
        var db = new Database(DbName, DbName);
        db.Language = 1036;                       // formats de nombres et de dates francais
        db.Collation = "Latin1_General_CI_AS";
        db.Description = "Datamart Finance AdventureWorks - cube multidimensionnel";
        db.DataSourceImpersonationInfo = new ImpersonationInfo(ImpersonationMode.Default);
        AddAccountTypes(db);

        var ds = new RelationalDataSource(DsId, DsId);
        ds.ConnectionString = "Provider=MSOLEDBSQL19.1;Data Source=" + SqlServer +
            ";Integrated Security=SSPI;Initial Catalog=LightFinanceDW;Use Encryption for Data=Optional";
        ds.ImpersonationInfo = new ImpersonationInfo(ImpersonationMode.ImpersonateServiceAccount);
        db.DataSources.Add(ds);

        var dsv = new DataSourceView(DsvId, DsvId);
        dsv.DataSourceID = DsId;
        dsv.Schema = BuildDsvSchema();
        Schema = dsv.Schema;
        db.DataSourceViews.Add(dsv);

        var dDate = BuildDate(db);
        var dAcc = BuildAccount(db);
        var dCur = BuildCurrency(db);
        var dOrg = BuildOrganization(db);
        var dDep = BuildDepartmentGroup(db);
        var dSce = BuildScenario(db);

        BuildFinanceCube(db, dDate, dAcc, dCur, dOrg, dDep, dSce);
        return db;
    }

    // Comptabilite : les comptes de bilan (stocks) ne s'additionnent pas dans le temps
    static void AddAccountTypes(Database db)
    {
        Action<string, AggregationFunction, string> add = (name, fn, alias) =>
        {
            var t = new Account(name);
            t.AggregationFunction = fn;
            t.Aliases.Add(alias);
            db.Accounts.Add(t);
        };
        add("Asset", AggregationFunction.LastNonEmpty, "Assets");
        add("Liability", AggregationFunction.LastNonEmpty, "Liabilities");
        add("Balance", AggregationFunction.LastNonEmpty, "Balances");
        add("Income", AggregationFunction.Sum, "Revenue");
        add("Expense", AggregationFunction.Sum, "Expenditures");
        add("Flow", AggregationFunction.Sum, "Flow");
        add("Statistical", AggregationFunction.Sum, "Statistical");
    }

    // ------------------------------------------------------------------ DSV
    static DataSet BuildDsvSchema()
    {
        var ds = new DataSet("LightFinanceDW");
        ds.Namespace = "";
        using (var cn = new SqlConnection("Data Source=" + SqlServer + ";Initial Catalog=LightFinanceDW;Integrated Security=SSPI;TrustServerCertificate=True"))
        {
            cn.Open();
            foreach (var t in new[] { "DimDate", "DimAccount", "DimCurrency", "DimOrganization", "DimDepartmentGroup", "DimScenario", "FactFinance" })
            {
                var dt = new DataTable("dbo_" + t);
                new SqlDataAdapter("SELECT * FROM dbo." + t + " WHERE 1 = 0", cn).FillSchema(dt, SchemaType.Source);
                dt.TableName = "dbo_" + t;
                dt.ExtendedProperties["DataSourceID"] = DsId;
                dt.ExtendedProperties["DbSchemaName"] = "dbo";
                dt.ExtendedProperties["DbTableName"] = t;
                dt.ExtendedProperties["FriendlyName"] = t;
                dt.ExtendedProperties["TableType"] = "Table";
                foreach (DataColumn c in dt.Columns)
                {
                    c.ExtendedProperties["DbColumnName"] = c.ColumnName;
                    c.AutoIncrement = false;
                    c.ReadOnly = false;
                }
                ds.Tables.Add(dt);
            }
        }

        // Calculs nommes : libelles lisibles (en francais) sans modifier le datamart
        var date = ds.Tables["dbo_DimDate"];
        Calc(date, "DateLabel", "CONVERT(nvarchar(10), FullDateAlternateKey, 103)", "Date jj/mm/aaaa");
        Calc(date, "YearLabel", "CAST(CalendarYear AS nvarchar(4))", "Annee civile");
        Calc(date, "SemesterLabel", "N'S' + CAST(CalendarSemester AS nvarchar(1)) + N' ' + CAST(CalendarYear AS nvarchar(4))", "Semestre");
        Calc(date, "QuarterLabel", "N'T' + CAST(CalendarQuarter AS nvarchar(1)) + N' ' + CAST(CalendarYear AS nvarchar(4))", "Trimestre");
        Calc(date, "MonthLabel", "FrenchMonthName + N' ' + CAST(CalendarYear AS nvarchar(4))", "Mois");
        Calc(date, "FiscalYearLabel", "N'EF ' + CAST(FiscalYear AS nvarchar(4)) + N'-' + CAST(FiscalYear + 1 AS nvarchar(4))", "Exercice fiscal (juillet -> juin)");
        Calc(date, "FiscalSemesterLabel", "N'S' + CAST(FiscalSemester AS nvarchar(1)) + N' EF ' + CAST(FiscalYear AS nvarchar(4))", "Semestre fiscal");
        Calc(date, "FiscalQuarterLabel", "N'T' + CAST(FiscalQuarter AS nvarchar(1)) + N' EF ' + CAST(FiscalYear AS nvarchar(4))", "Trimestre fiscal");

        var org = ds.Tables["dbo_DimOrganization"];
        Calc(org, "OrganizationLabel",
            "OrganizationName + CASE WHEN IsCurrent = 0 THEN N' (jusqu''au ' + CONVERT(nvarchar(10), RowEndDate, 103) + N')' " +
            "WHEN RowStartDate > '19000101' THEN N' (depuis le ' + CONVERT(nvarchar(10), RowStartDate, 103) + N')' ELSE N'' END",
            "Nom affiche : distingue les versions historisees (SCD 2)");
        Calc(org, "VersionLabel", "CASE WHEN IsCurrent = 1 THEN N'Version courante' ELSE N'Version historique' END", "Statut SCD 2");
        Calc(org, "OwnershipLabel", "CAST(CAST(CAST(PercentageOfOwnership AS decimal(5,2)) * 100 AS int) AS nvarchar(4)) + N' %'", "Pourcentage de detention");

        var acc = ds.Tables["dbo_DimAccount"];
        Calc(acc, "AccountLabel", "CAST(AccountCodeAlternateKey AS nvarchar(10)) + N' - ' + AccountDescription", "Code et libelle du compte");

        // Relations (cles etrangeres du datamart)
        var fact = ds.Tables["dbo_FactFinance"];
        Rel(ds, "FK_FactFinance_DimDate", date, "DateKey", fact, "DateKey");
        Rel(ds, "FK_FactFinance_DimAccount", acc, "AccountKey", fact, "AccountKey");
        Rel(ds, "FK_FactFinance_DimOrganization", org, "OrganizationKey", fact, "OrganizationKey");
        Rel(ds, "FK_FactFinance_DimDepartmentGroup", ds.Tables["dbo_DimDepartmentGroup"], "DepartmentGroupKey", fact, "DepartmentGroupKey");
        Rel(ds, "FK_FactFinance_DimScenario", ds.Tables["dbo_DimScenario"], "ScenarioKey", fact, "ScenarioKey");
        Rel(ds, "FK_DimOrganization_DimCurrency", ds.Tables["dbo_DimCurrency"], "CurrencyKey", org, "CurrencyKey");
        Rel(ds, "FK_DimAccount_DimAccount", acc, "AccountKey", acc, "ParentAccountKey");
        Rel(ds, "FK_DimOrganization_DimOrganization", org, "OrganizationKey", org, "ParentOrganizationKey");
        Rel(ds, "FK_DimDepartmentGroup_DimDepartmentGroup", ds.Tables["dbo_DimDepartmentGroup"], "DepartmentGroupKey",
            ds.Tables["dbo_DimDepartmentGroup"], "ParentDepartmentGroupKey");
        return ds;
    }
    static void Calc(DataTable t, string name, string expression, string description)
    {
        var c = new DataColumn(name, typeof(string));
        c.MaxLength = 100;
        c.ExtendedProperties["DbColumnName"] = name;
        c.ExtendedProperties["ComputedColumnExpression"] = expression;
        c.ExtendedProperties["IsLogical"] = "True";
        c.ExtendedProperties["Description"] = description;
        t.Columns.Add(c);
    }
    static void Rel(DataSet ds, string name, DataTable parent, string pk, DataTable child, string fk)
    {
        ds.Relations.Add(name, parent.Columns[pk], child.Columns[fk], false);
    }

    static DataItem Col(string table, string column)
    {
        var dc = Schema.Tables[table].Columns[column];
        OleDbType t;
        if (dc.DataType == typeof(int)) t = OleDbType.Integer;
        else if (dc.DataType == typeof(short)) t = OleDbType.SmallInt;
        else if (dc.DataType == typeof(byte)) t = OleDbType.UnsignedTinyInt;
        else if (dc.DataType == typeof(double)) t = OleDbType.Double;
        else if (dc.DataType == typeof(DateTime)) t = OleDbType.Date;
        else if (dc.DataType == typeof(bool)) t = OleDbType.Boolean;
        else t = OleDbType.WChar;
        var di = new DataItem(table, column, t);
        if (t == OleDbType.WChar) di.DataSize = dc.MaxLength > 0 ? dc.MaxLength : 100;
        return di;
    }

    // ------------------------------------------------------------------ dimensions
    static Dimension NewDim(Database db, string id, string name, DimensionType type, string description)
    {
        var d = db.Dimensions.Add(name, id);
        d.Source = new DataSourceViewBinding(DsvId);
        d.Type = type;
        d.Description = description;
        d.UnknownMember = UnknownMemberBehavior.None;
        return d;
    }
    static DimensionAttribute Attr(Dimension d, string id, string name, string table, string[] keys, string nameCol)
    {
        var a = d.Attributes.Add(name, id);
        foreach (var k in keys) a.KeyColumns.Add(Col(table, k));
        if (nameCol != null) a.NameColumn = Col(table, nameCol);
        a.OrderBy = OrderBy.Key;
        return a;
    }
    static void Level(Hierarchy h, string name, string attributeId) { h.Levels.Add(name).SourceAttributeID = attributeId; }

    static Dimension BuildDate(Database db)
    {
        const string T = "dbo_DimDate";
        var d = NewDim(db, "Dim Date", "Date", DimensionType.Time, "Dimension Temps generee par SQL (calendrier civil et exercice fiscal juillet-juin)");
        var date = Attr(d, "Date Key", "Date", T, new[] { "DateKey" }, "DateLabel");
        date.Usage = AttributeUsage.Key; date.Type = AttributeType.Date;
        var month = Attr(d, "Month", "Mois", T, new[] { "CalendarYear", "MonthNumberOfYear" }, "MonthLabel"); month.Type = AttributeType.Months;
        var quarter = Attr(d, "Quarter", "Trimestre", T, new[] { "CalendarYear", "CalendarQuarter" }, "QuarterLabel"); quarter.Type = AttributeType.Quarters;
        var semester = Attr(d, "Semester", "Semestre", T, new[] { "CalendarYear", "CalendarSemester" }, "SemesterLabel"); semester.Type = AttributeType.HalfYears;
        var year = Attr(d, "Year", "Année", T, new[] { "CalendarYear" }, "YearLabel"); year.Type = AttributeType.Years;
        var fq = Attr(d, "Fiscal Quarter", "Trimestre fiscal", T, new[] { "FiscalYear", "FiscalQuarter" }, "FiscalQuarterLabel"); fq.Type = AttributeType.FiscalQuarters;
        var fs = Attr(d, "Fiscal Semester", "Semestre fiscal", T, new[] { "FiscalYear", "FiscalSemester" }, "FiscalSemesterLabel"); fs.Type = AttributeType.FiscalHalfYears;
        var fy = Attr(d, "Fiscal Year", "Exercice fiscal", T, new[] { "FiscalYear" }, "FiscalYearLabel"); fy.Type = AttributeType.FiscalYears;
        var moy = Attr(d, "Month Of Year", "Mois de l’année", T, new[] { "MonthNumberOfYear" }, "FrenchMonthName"); moy.Type = AttributeType.MonthOfYear;
        var dow = Attr(d, "Day Of Week", "Jour de la semaine", T, new[] { "DayNumberOfWeek" }, "FrenchDayNameOfWeek"); dow.Type = AttributeType.DayOfWeek;

        // Relations d'attributs (rigides : le calendrier ne change pas) -> agregations efficaces
        Func<DimensionAttribute, DimensionAttribute, AttributeRelationship> rel = (from, to) =>
        {
            var r = from.AttributeRelationships.Add(to.ID);
            r.RelationshipType = RelationshipType.Rigid;
            return r;
        };
        rel(date, month); rel(date, dow);
        rel(month, quarter); rel(month, fq); rel(month, moy);
        rel(quarter, semester); rel(semester, year);
        rel(fq, fs); rel(fs, fy);

        var cal = d.Hierarchies.Add("Calendrier", "Calendar");
        Level(cal, "Année", year.ID); Level(cal, "Semestre", semester.ID); Level(cal, "Trimestre", quarter.ID);
        Level(cal, "Mois", month.ID); Level(cal, "Date", date.ID);
        var fis = d.Hierarchies.Add("Exercice", "Fiscal");
        Level(fis, "Exercice fiscal", fy.ID); Level(fis, "Semestre fiscal", fs.ID); Level(fis, "Trimestre fiscal", fq.ID);
        Level(fis, "Mois", month.ID); Level(fis, "Date", date.ID);
        return d;
    }

    // Parent-enfant generique : cle + parent (+ operateur unaire eventuel)
    static Dimension ParentChild(Database db, string id, string name, DimensionType type, string table, string key,
                                 string parentKey, string nameCol, string keyId, string keyAttrName, string parentId, string hierarchyName, string levelNames,
                                 string description)
    {
        var d = NewDim(db, id, name, type, description);
        var k = Attr(d, keyId, keyAttrName, table, new[] { key }, nameCol);
        k.Usage = AttributeUsage.Key;
        k.AttributeHierarchyVisible = false;
        k.OrderBy = OrderBy.Name;
        var p = d.Attributes.Add(hierarchyName, parentId);
        p.Usage = AttributeUsage.Parent;
        p.KeyColumns.Add(Col(table, parentKey));
        p.MembersWithData = MembersWithData.NonLeafDataHidden;
        p.RootMemberIf = RootIfValue.ParentIsBlankSelfOrMissing;
        p.NamingTemplate = levelNames;
        p.OrderBy = OrderBy.Name;
        return d;
    }

    static Dimension BuildAccount(Database db)
    {
        const string T = "dbo_DimAccount";
        var d = ParentChild(db, "Dim Account", "Compte", DimensionType.Accounts, T, "AccountKey", "ParentAccountKey",
            "AccountDescription", "Account Key", "Compte", "Accounts", "Comptes", "Niveau 01;Niveau 02;Niveau 03;Niveau 04;Niveau 05;Niveau 06;Niveau 07;Niveau 08;",
            "Plan de comptes parent-enfant ; operateurs unaires (+, -, ~) pour calculer les sous-totaux (marge, resultat).");
        // type Account porte par l'attribut Parent (exigence SSAS pour ByAccount en parent-enfant)
        var parent = d.Attributes["Accounts"];
        parent.UnaryOperatorColumn = Col(T, "Operator");
        parent.Type = AttributeType.Account;

        var type = Attr(d, "Account Type", "Type de compte", T, new[] { "AccountType" }, null);
        type.Type = AttributeType.AccountType;
        Attr(d, "Value Type", "Type de valeur", T, new[] { "ValueType" }, null);
        var code = Attr(d, "Account Code", "Code et libellé", T, new[] { "AccountCodeAlternateKey" }, "AccountLabel");
        code.OrderBy = OrderBy.Key;
        var key = d.Attributes["Account Key"];
        key.AttributeRelationships.Add(type.ID);
        key.AttributeRelationships.Add("Value Type");
        key.AttributeRelationships.Add(code.ID);
        return d;
    }

    static Dimension BuildCurrency(Database db)
    {
        const string T = "dbo_DimCurrency";
        var d = NewDim(db, "Dim Currency", "Devise", DimensionType.Currency, "Devises (fichier plat SampleCurrencyList)");
        var k = Attr(d, "Currency Key", "Devise", T, new[] { "CurrencyKey" }, "CurrencyName");
        k.Usage = AttributeUsage.Key; k.OrderBy = OrderBy.Name; k.Type = AttributeType.CurrencyName;
        var code = Attr(d, "Currency Code", "Code devise", T, new[] { "CurrencyAlternateKey" }, null);
        code.Type = AttributeType.CurrencyIsoCode;
        k.AttributeRelationships.Add(code.ID);
        return d;
    }

    static Dimension BuildOrganization(Database db)
    {
        const string T = "dbo_DimOrganization";
        var d = ParentChild(db, "Dim Organization", "Organisation", DimensionType.Organization, T, "OrganizationKey",
            "ParentOrganizationKey", "OrganizationLabel", "Organization Key", "Organisation", "Organizations", "Organisations",
            "Groupe;Région;Division;Filiale;Entité;",
            "Structure juridique ; SCD 2 sur detention, devise et rattachement (une version par periode).");
        var key = d.Attributes["Organization Key"];
        // Attribut technique (cache) : sert de pont vers la dimension Devise (dimension referencee)
        var cur = Attr(d, "Currency Key", "Devise (clé)", T, new[] { "CurrencyKey" }, null);
        cur.AttributeHierarchyVisible = false;
        var own = Attr(d, "Ownership", "Détention", T, new[] { "PercentageOfOwnership" }, "OwnershipLabel");
        var ver = Attr(d, "Version", "Statut de version", T, new[] { "IsCurrent" }, "VersionLabel");
        var code = Attr(d, "Organization Code", "Code organisation", T, new[] { "OrganizationAlternateKey" }, null);
        key.AttributeRelationships.Add(cur.ID);
        key.AttributeRelationships.Add(own.ID);
        key.AttributeRelationships.Add(ver.ID);
        key.AttributeRelationships.Add(code.ID);
        // Liste a plat des entites (une ligne par version SCD 2, libelle date) : lisible dans Power BI
        var ent = Attr(d, "Entity", "Entité", T, new[] { "OrganizationKey" }, "OrganizationLabel");
        ent.OrderBy = OrderBy.Name;
        key.AttributeRelationships.Add(ent.ID);
        return d;
    }

    static Dimension BuildDepartmentGroup(Database db)
    {
        return ParentChild(db, "Dim Department Group", "Groupe de départements", DimensionType.Regular, "dbo_DimDepartmentGroup",
            "DepartmentGroupKey", "ParentDepartmentGroupKey", "DepartmentGroupName", "Department Group Key", "Groupe de départements", "Department Groups",
            "Départements", "Entreprise;Groupe;", "Groupes de departements (base transactionnelle AdventureWorks)");
    }

    static Dimension BuildScenario(Database db)
    {
        var d = NewDim(db, "Dim Scenario", "Scénario", DimensionType.Scenario, "Reel / Budget / Prevision");
        var k = Attr(d, "Scenario Key", "Scénario", "dbo_DimScenario", new[] { "ScenarioKey" }, "ScenarioName");
        k.Usage = AttributeUsage.Key;
        k.Type = AttributeType.Scenario;
        // Additionner Reel + Budget + Prevision n'a pas de sens : pas de membre (Tous), Reel par defaut
        k.IsAggregatable = false;
        k.DefaultMember = "[Scénario].[Scénario].&[1]";
        return d;
    }

    // ------------------------------------------------------------------ cube
    static void BuildFinanceCube(Database db, Dimension dDate, Dimension dAcc, Dimension dCur, Dimension dOrg,
                                 Dimension dDep, Dimension dSce)
    {
        var cube = db.Cubes.Add("Finance", "Finance");
        cube.Source = new DataSourceViewBinding(DsvId);
        cube.StorageMode = StorageMode.Molap;
        cube.Language = 1036;
        cube.Collation = "Latin1_General_CI_AS";
        cube.Description = "Situation financiere AdventureWorks : reel, budget, prevision par compte, organisation, departement et periode";

        foreach (var d in new[] { dDate, dAcc, dOrg, dDep, dSce, dCur })
        {
            var cd = cube.Dimensions.Add(d.ID);
            cd.Name = d.Name;
        }

        var mg = cube.MeasureGroups.Add("Finance", "Fact Finance");
        mg.StorageMode = StorageMode.Molap;
        mg.Type = MeasureGroupType.Regular;
        var amount = mg.Measures.Add("Montant", "Amount");
        amount.AggregateFunction = AggregationFunction.ByAccount;   // somme ou dernier solde selon le type de compte
        amount.Source = Col("dbo_FactFinance", "Amount");
        amount.FormatString = "#,##0";
        var count = mg.Measures.Add("Nb lignes", "Fact Finance Count");
        count.AggregateFunction = AggregationFunction.Count;
        count.Source = new DataItem(new RowBinding("dbo_FactFinance"));
        count.Source.DataType = OleDbType.Integer;
        count.Visible = false;   // les operateurs unaires du plan de comptes s'appliqueraient aussi au comptage
        count.FormatString = "#,##0";

        Regular(mg, dDate, "Date Key", "DateKey");
        Regular(mg, dAcc, "Account Key", "AccountKey");
        Regular(mg, dOrg, "Organization Key", "OrganizationKey");
        Regular(mg, dDep, "Department Group Key", "DepartmentGroupKey");
        Regular(mg, dSce, "Scenario Key", "ScenarioKey");

        // Devise : dimension referencee, via l'organisation (FactFinance n'a pas de devise)
        var refDim = new ReferenceMeasureGroupDimension();
        refDim.CubeDimensionID = dCur.ID;
        refDim.IntermediateCubeDimensionID = dOrg.ID;
        refDim.IntermediateGranularityAttributeID = "Currency Key";
        refDim.Materialization = ReferenceDimensionMaterialization.Regular;
        var rga = refDim.Attributes.Add("Currency Key");
        rga.Type = MeasureGroupAttributeType.Granularity;
        rga.KeyColumns.Add(Col("dbo_DimOrganization", "CurrencyKey"));
        mg.Dimensions.Add(refDim);

        var part = mg.Partitions.Add("Finance", "Fact Finance");
        part.Source = new DsvTableBinding(DsvId, "dbo_FactFinance");
        part.StorageMode = StorageMode.Molap;

        var script = cube.MdxScripts.Add("MdxScript", "MdxScript");
        script.Commands.Add(new Command(ResolveAccountKeys(MdxScript)));
    }

    // Remplace #ACCnnnn# par la cle de substitution du compte de code nnnn
    static string ResolveAccountKeys(string mdx)
    {
        using (var cn = new SqlConnection("Data Source=" + SqlServer + ";Initial Catalog=LightFinanceDW;Integrated Security=SSPI;TrustServerCertificate=True"))
        {
            cn.Open();
            foreach (System.Text.RegularExpressions.Match m in System.Text.RegularExpressions.Regex.Matches(mdx, "#ACC([0-9]+)#"))
            {
                var cmd = new SqlCommand("SELECT AccountKey FROM dbo.DimAccount WHERE AccountCodeAlternateKey = @c", cn);
                cmd.Parameters.AddWithValue("@c", int.Parse(m.Groups[1].Value));
                var key = cmd.ExecuteScalar();
                if (key == null) throw new Exception("Compte de code " + m.Groups[1].Value + " absent de DimAccount");
                mdx = mdx.Replace(m.Value, key.ToString());
            }
        }
        return mdx;
    }

    static void Regular(MeasureGroup mg, Dimension d, string keyAttrId, string factColumn)
    {
        var rmd = new RegularMeasureGroupDimension(d.ID);
        var a = rmd.Attributes.Add(keyAttrId);
        a.Type = MeasureGroupAttributeType.Granularity;
        a.KeyColumns.Add(Col("dbo_FactFinance", factColumn));
        mg.Dimensions.Add(rmd);
    }

    const string MdxScript =
@"/* Script de calcul du cube Finance */
CALCULATE;

-- Mesures par scenario (le scenario n'est pas agregeable : on lit chaque scenario explicitement)
CREATE MEMBER CURRENTCUBE.[Measures].[Réel]
 AS ([Measures].[Montant], [Scénario].[Scénario].&[1]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Analyse budgétaire', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Budget]
 AS ([Measures].[Montant], [Scénario].[Scénario].&[2]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Analyse budgétaire', ASSOCIATED_MEASURE_GROUP = 'Finance';

-- Le budget n'existe que pour certains mois : on ne compare le reel qu'aux mois budgetes
-- (sinon le reel de toutes les annees serait rapporte au budget de deux annees). Sum et non Aggregate :
-- le budget ne porte que sur des comptes de resultat (flux), et Aggregate ne s'applique pas a ByAccount ici.
CREATE MEMBER CURRENTCUBE.[Measures].[Réel (mois budgétés)]
 AS Sum(Filter(EXISTING [Date].[Mois].[Mois].Members, NOT IsEmpty([Measures].[Budget])), [Measures].[Réel]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Analyse budgétaire', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Écart Réel - Budget]
 AS IIF(IsEmpty([Measures].[Budget]), NULL, [Measures].[Réel (mois budgétés)] - [Measures].[Budget]),
FORMAT_STRING = ""#,##0;-#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Analyse budgétaire', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Écart % / Budget]
 AS IIF([Measures].[Budget] = 0, NULL, ([Measures].[Réel (mois budgétés)] - [Measures].[Budget]) / ABS([Measures].[Budget])),
FORMAT_STRING = ""0.0 %;-0.0 %"", VISIBLE = 1, DISPLAY_FOLDER = 'Analyse budgétaire', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Taux de réalisation]
 AS IIF([Measures].[Budget] = 0, NULL, [Measures].[Réel (mois budgétés)] / [Measures].[Budget]),
FORMAT_STRING = ""0.0 %"", VISIBLE = 1, DISPLAY_FOLDER = 'Analyse budgétaire', ASSOCIATED_MEASURE_GROUP = 'Finance';

-- Intelligence temporelle (hierarchie Calendrier)
CREATE MEMBER CURRENTCUBE.[Measures].[Réel N-1]
 AS ([Measures].[Réel], ParallelPeriod([Date].[Calendrier].[Année], 1, [Date].[Calendrier].CurrentMember)),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Évolution', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Évolution % N/N-1]
 AS IIF([Measures].[Réel N-1] = 0, NULL, ([Measures].[Réel] - [Measures].[Réel N-1]) / ABS([Measures].[Réel N-1])),
FORMAT_STRING = ""0.0 %;-0.0 %"", VISIBLE = 1, DISPLAY_FOLDER = 'Évolution', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Réel cumul annuel]
 AS Aggregate(PeriodsToDate([Date].[Calendrier].[Année], [Date].[Calendrier].CurrentMember), [Measures].[Réel]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Évolution', ASSOCIATED_MEASURE_GROUP = 'Finance';

-- Indicateurs cles (comptes du plan AdventureWorks ; #ACCnnnn# = cle du compte de code nnnn,
-- resolue au deploiement a partir de la cle metier : le script ne depend pas des IDENTITY)
CREATE MEMBER CURRENTCUBE.[Measures].[Chiffre d'affaires net]
 AS ([Measures].[Réel], [Compte].[Comptes].&[#ACC4100#]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Indicateurs clés', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Marge brute]
 AS ([Measures].[Réel], [Compte].[Comptes].&[#ACC400#]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Indicateurs clés', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Charges d'exploitation]
 AS ([Measures].[Réel], [Compte].[Comptes].&[#ACC60#]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Indicateurs clés', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Résultat d'exploitation]
 AS ([Measures].[Réel], [Compte].[Comptes].&[#ACC40#]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Indicateurs clés', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Résultat net]
 AS ([Measures].[Réel], [Compte].[Comptes].&[#ACC4#]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Indicateurs clés', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Résultat net budgété]
 AS ([Measures].[Budget], [Compte].[Comptes].&[#ACC4#]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Indicateurs clés', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Taux de marge brute]
 AS IIF([Measures].[Chiffre d'affaires net] = 0, NULL, [Measures].[Marge brute] / [Measures].[Chiffre d'affaires net]),
FORMAT_STRING = ""0.0 %"", VISIBLE = 1, DISPLAY_FOLDER = 'Indicateurs clés', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Taux de marge d'exploitation]
 AS IIF([Measures].[Chiffre d'affaires net] = 0, NULL, [Measures].[Résultat d'exploitation] / [Measures].[Chiffre d'affaires net]),
FORMAT_STRING = ""0.0 %"", VISIBLE = 1, DISPLAY_FOLDER = 'Indicateurs clés', ASSOCIATED_MEASURE_GROUP = 'Finance';

-- Bilan : solde de fin de periode (agregation ByAccount -> LastNonEmpty pour les actifs)
CREATE MEMBER CURRENTCUBE.[Measures].[Total actif]
 AS ([Measures].[Réel], [Compte].[Comptes].&[#ACC10#]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Indicateurs clés', ASSOCIATED_MEASURE_GROUP = 'Finance';

CREATE MEMBER CURRENTCUBE.[Measures].[Trésorerie]
 AS ([Measures].[Réel], [Compte].[Comptes].&[#ACC1110#]),
FORMAT_STRING = ""#,##0"", VISIBLE = 1, DISPLAY_FOLDER = 'Indicateurs clés', ASSOCIATED_MEASURE_GROUP = 'Finance';

-- Indicateur : le reel atteint-il le budget ?
CREATE KPI CURRENTCUBE.[Réalisation du budget] AS [Measures].[Réel (mois budgétés)] * 1,
GOAL = [Measures].[Budget] * 1,
STATUS = CASE WHEN IsEmpty([Measures].[Taux de réalisation]) THEN NULL
              WHEN [Measures].[Taux de réalisation] >= 1 THEN 1
              WHEN [Measures].[Taux de réalisation] >= 0.9 THEN 0
              ELSE -1 END,
STATUS_GRAPHIC = 'Traffic Light',
DISPLAY_FOLDER = 'Analyse budgétaire',
ASSOCIATED_MEASURE_GROUP = 'Finance';
";

    // ================================================================== projet VS
    static void WriteProject(Database db, string dir, string asServer)
    {
        var files = new List<string[]>(); // {type, fichier}
        Save(Path.Combine(dir, DsId + ".ds"), db.DataSources[0]); files.Add(new[] { "DataSources", DsId + ".ds" });
        Save(Path.Combine(dir, DsvId + ".dsv"), db.DataSourceViews[0]); files.Add(new[] { "DataSourceViews", DsvId + ".dsv" });
        foreach (Dimension d in db.Dimensions)
        {
            var f = d.ID.Replace("Dim ", "").Replace(" ", "") + ".dim";
            Save(Path.Combine(dir, f), d); files.Add(new[] { "Dimensions", f });
        }
        foreach (Cube c in db.Cubes)
        {
            var cubeXml = Serialize(c);
            var doc = new XmlDocument(); doc.LoadXml(cubeXml);
            var ns = new XmlNamespaceManager(doc.NameTable);
            ns.AddNamespace("a", "http://schemas.microsoft.com/analysisservices/2003/engine");
            // Les partitions vont dans le fichier .partitions (convention du concepteur VS)
            var parts = new StringBuilder();
            parts.Append("<Cube xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" ");
            parts.Append("xmlns=\"http://schemas.microsoft.com/analysisservices/2003/engine\">\r\n  <ID>" + c.ID + "</ID>\r\n  <MeasureGroups>\r\n");
            foreach (XmlElement mg in doc.SelectNodes("/a:Cube/a:MeasureGroups/a:MeasureGroup", ns))
            {
                var p = mg.SelectSingleNode("a:Partitions", ns);
                parts.Append("    <MeasureGroup>\r\n      <ID>" + mg.SelectSingleNode("a:ID", ns).InnerText + "</ID>\r\n      ");
                parts.Append(p.OuterXml.Replace(" xmlns=\"http://schemas.microsoft.com/analysisservices/2003/engine\"", ""));
                parts.Append("\r\n    </MeasureGroup>\r\n");
                mg.RemoveChild(p);
            }
            parts.Append("  </MeasureGroups>\r\n</Cube>\r\n");
            WriteXml(Path.Combine(dir, c.ID + ".cube"), doc);
            File.WriteAllText(Path.Combine(dir, c.ID + ".partitions"), parts.ToString(), new UTF8Encoding(true));
        }

        // .database : proprietes de la base seulement (sans les objets enfants)
        var shell = new Database(db.Name, db.ID);
        shell.Language = db.Language; shell.Collation = db.Collation; shell.Description = db.Description;
        shell.DataSourceImpersonationInfo = db.DataSourceImpersonationInfo.Clone();
        foreach (Account t in db.Accounts)
        {
            var c = new Account(t.AccountType); c.AggregationFunction = t.AggregationFunction;
            foreach (string a in t.Aliases) c.Aliases.Add(a);
            shell.Accounts.Add(c);
        }
        Save(Path.Combine(dir, DbName + ".database"), shell);

        var sb = new StringBuilder();
        sb.Append("<?xml version=\"1.0\" encoding=\"utf-8\"?>\r\n");
        sb.Append("<Project xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">\r\n");
        sb.Append("  <ProductVersion>17.0.0.0</ProductVersion>\r\n  <SchemaVersion>9.0.2.10</SchemaVersion>\r\n");
        sb.Append("  <Database>\r\n    <Name>" + DbName + ".database</Name>\r\n    <FullPath>" + DbName + ".database</FullPath>\r\n  </Database>\r\n");
        foreach (var group in new[] { "Cubes", "Dimensions", "DataSources", "DataSourceViews" })
        {
            sb.Append("  <" + group + ">\r\n");
            foreach (var f in files.FindAll(x => x[0] == group))
                sb.Append("    <ProjectItem>\r\n      <Name>" + f[1] + "</Name>\r\n      <FullPath>" + f[1] + "</FullPath>\r\n    </ProjectItem>\r\n");
            if (group == "Cubes")
                foreach (Cube c in db.Cubes)
                    sb.Append("    <ProjectItem>\r\n      <Name>" + c.ID + ".cube</Name>\r\n      <FullPath>" + c.ID + ".cube</FullPath>\r\n" +
                              "      <Dependencies>\r\n        <ProjectItem>\r\n          <Name>" + c.ID + ".partitions</Name>\r\n" +
                              "          <FullPath>" + c.ID + ".partitions</FullPath>\r\n        </ProjectItem>\r\n      </Dependencies>\r\n    </ProjectItem>\r\n");
            sb.Append("  </" + group + ">\r\n");
        }
        sb.Append("  <MiningModels />\r\n  <Roles />\r\n  <Assemblies />\r\n  <DTSPackages />\r\n  <Miscellaneous />\r\n");
        sb.Append("  <Configurations>\r\n    <Configuration>\r\n      <Name>Development</Name>\r\n      <Options>\r\n");
        sb.Append("        <ConnectionMappings />\r\n        <ConnectionSecurityMappings />\r\n");
        sb.Append("        <DeploymentServerName>" + asServer + "</DeploymentServerName>\r\n");
        sb.Append("        <DeploymentServerDatabase>" + DbName + "</DeploymentServerDatabase>\r\n");
        sb.Append("        <ProcessingOption>Default</ProcessingOption>\r\n");
        sb.Append("      </Options>\r\n    </Configuration>\r\n  </Configurations>\r\n</Project>\r\n");
        File.WriteAllText(Path.Combine(dir, DbName + ".dwproj"), sb.ToString(), new UTF8Encoding(true));
    }

    static string Serialize(MajorObject o)
    {
        var sw = new StringWriter();
        using (var w = new XmlTextWriter(sw))
        {
            w.Formatting = Formatting.Indented;
            Utils.Serialize(w, o, false);
        }
        return sw.ToString();
    }
    static void Save(string file, MajorObject o)
    {
        var doc = new XmlDocument(); doc.LoadXml(Serialize(o));
        WriteXml(file, doc);
    }
    static void WriteXml(string file, XmlDocument doc)
    {
        var settings = new XmlWriterSettings { Indent = true, Encoding = new UTF8Encoding(true) };
        using (var w = XmlWriter.Create(file, settings)) doc.Save(w);
    }
}
