// Generateur du projet SSIS "LightFinanceETL" (mini-projet Datamart Finance).
// Construit les packages avec le modele objet SSIS 2025 (ManagedDTS 17), comme le
// ferait le concepteur Visual Studio, puis ecrit :
//   - les .dtsx + Project.params + LightFinanceETL.dtproj (ouvrables dans VS 2022)
//   - bin\Development\LightFinanceETL.ispac (executable par DTExec / deployable)
// Les metadonnees des flux sont lues sur les vraies bases (ReinitializeMetaData) :
// LightFinanceDW doit exister (sql\01..04) avant de lancer le generateur.
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Xml;
using Microsoft.SqlServer.Dts.Runtime;
using Microsoft.SqlServer.Dts.Pipeline.Wrapper;
using Microsoft.SqlServer.Dts.Tasks.ExecuteSQLTask;
using Wrap = Microsoft.SqlServer.Dts.Runtime.Wrapper;

class BuildSsis
{
    const string ProjectName = "LightFinanceETL";
    static string OutDir;
    const string SsisTasksDir = @"C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\SSIS\170\Tasks";
    static readonly Application App = new Application();

    // Valeurs par defaut des parametres de projet (modifiables dans VS ou a l'execution)
    static string ServerName = "localhost";
    static string CurrencyFile;
    const string SourceDw = "AdventureWorksDW";
    const string SourceOltp = "AdventureWorks";
    const string TargetDw = "LightFinanceDW";
    const string OlapDatabase = "LightFinanceOLAP";

    // Disposition des noeuds pour le concepteur (id -> position)
    static Dictionary<string, List<KeyValuePair<string, string>>> Layouts;

    static int Main(string[] args)
    {
        try
        {
            AppDomain.CurrentDomain.AssemblyResolve += (s, e) =>
            {
                var n = new System.Reflection.AssemblyName(e.Name).Name;
                var dll = Path.Combine(SsisTasksDir, n + ".dll");
                return File.Exists(dll) ? System.Reflection.Assembly.LoadFrom(dll) : null;
            };
            OutDir = Path.GetFullPath(args.Length > 0 ? args[0] : ".");
            CurrencyFile = args.Length > 1 ? args[1] : Path.Combine(OutDir, @"..\..\data\SampleCurrencyList.txt");
            CurrencyFile = Path.GetFullPath(CurrencyFile);
            Directory.CreateDirectory(OutDir);

            var packages = new List<KeyValuePair<string, Package>>();
            packages.Add(Build("LoadDimDate", BuildDimDate));
            packages.Add(Build("LoadDimCurrency", BuildDimCurrency));
            packages.Add(Build("LoadDimScenario", BuildDimScenario));
            packages.Add(Build("LoadDimDepartmentGroup", BuildDimDepartmentGroup));
            packages.Add(Build("LoadDimAccount", BuildDimAccount));
            packages.Add(Build("LoadDimOrganization", BuildDimOrganization));
            packages.Add(Build("LoadFactFinance", BuildFactFinance));
            packages.Add(Build("ProcessCube", BuildProcessCube));
            packages.Add(Build("Master", BuildMaster));

            WriteProject(packages);
            Console.WriteLine("OK : projet ecrit dans " + OutDir);
            return 0;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine(ex.ToString());
            return 1;
        }
    }

    static KeyValuePair<string, Package> Build(string name, Action<Package> body)
    {
        Console.WriteLine("Construction de " + name + ".dtsx");
        Layouts = new Dictionary<string, List<KeyValuePair<string, string>>>();
        var p = new Package();
        p.Name = name;
        p.ProtectionLevel = DTSProtectionLevel.DontSaveSensitive;   // authentification Windows : aucun secret
        p.CreatorName = "Mini-projet DWH";
        body(p);

        var file = Path.Combine(OutDir, name + ".dtsx");
        App.SaveToXml(file, p, null);
        AddDesignLayout(file);
        // relecture : verifie que le .dtsx est valide et recupere la disposition
        var reloaded = App.LoadPackage(file, null);
        return new KeyValuePair<string, Package>(name + ".dtsx", reloaded);
    }

    // ------------------------------------------------------------------ connexions
    static ConnectionManager OleDb(Package p, string name, string database, string databaseParam)
    {
        if (p.Connections.Contains(name)) return p.Connections[name];
        var cm = p.Connections.Add("OLEDB");
        cm.Name = name;
        cm.ConnectionString = "Data Source=" + ServerName + ";Initial Catalog=" + database +
            ";Provider=MSOLEDBSQL19;Integrated Security=SSPI;Use Encryption for Data=Optional;Auto Translate=False;" +
            "Application Name=SSIS-" + ProjectName + "-" + p.Name + ";";
        cm.SetExpression("ServerName", "@[$Project::ServerName]");
        if (databaseParam != null) cm.SetExpression("InitialCatalog", "@[$Project::" + databaseParam + "]");
        return cm;
    }
    static ConnectionManager Target(Package p) { return OleDb(p, "CM_LightFinanceDW", TargetDw, null); }
    static ConnectionManager SourceDW(Package p) { return OleDb(p, "CM_AdventureWorksDW", SourceDw, "SourceDwDatabase"); }
    static ConnectionManager SourceOLTP(Package p) { return OleDb(p, "CM_AdventureWorks_OLTP", SourceOltp, "SourceOltpDatabase"); }

    // ------------------------------------------------------------------ taches
    static TaskHost Sql(Package p, string name, ConnectionManager cm, string sql, string description)
    {
        var th = (TaskHost)p.Executables.Add("STOCK:SQLTask");
        th.Name = name;
        th.Description = description;
        var t = (ExecuteSQLTask)th.InnerObject;
        t.Connection = cm.ID;
        t.SqlStatementSource = sql;
        return th;
    }

    static TaskHost DataFlow(Package p, string name, string description)
    {
        var th = (TaskHost)p.Executables.Add("STOCK:PipelineTask");
        th.Name = name;
        th.Description = description;
        return th;
    }

    static void Chain(Package p, params Executable[] steps)
    {
        for (int i = 1; i < steps.Length; i++) p.PrecedenceConstraints.Add(steps[i - 1], steps[i]);
    }

    static void Place(string container, string id, int x, int y, int w)
    {
        List<KeyValuePair<string, string>> l;
        if (!Layouts.TryGetValue(container, out l)) { l = new List<KeyValuePair<string, string>>(); Layouts[container] = l; }
        l.Add(new KeyValuePair<string, string>(id, x + "," + y + "|" + w));
    }
    static void PlaceVertical(Package p, params Executable[] steps)
    {
        for (int i = 0; i < steps.Length; i++)
            Place("Package", @"Package\" + ((DtsContainer)steps[i]).Name, 40, 30 + i * 100, 290);
    }

    // ------------------------------------------------------------------ composants de flux
    static IDTSComponentMetaData100 Comp(MainPipe pipe, string classId, string name)
    {
        var c = pipe.ComponentMetaDataCollection.New();
        c.ComponentClassID = classId;
        var inst = c.Instantiate();
        inst.ProvideComponentProperties();
        c.Name = name;
        return c;
    }
    static void UseConnection(IDTSComponentMetaData100 c, ConnectionManager cm)
    {
        c.RuntimeConnectionCollection[0].ConnectionManager = DtsConvert.GetExtendedInterface(cm);
        c.RuntimeConnectionCollection[0].ConnectionManagerID = cm.ID;
    }
    static void Reinit(IDTSComponentMetaData100 c)
    {
        var inst = c.Instantiate();
        inst.AcquireConnections(null);
        inst.ReinitializeMetaData();
        inst.ReleaseConnections();
    }
    static void Link(MainPipe pipe, IDTSOutput100 from, IDTSComponentMetaData100 to)
    {
        var path = pipe.PathCollection.New();
        path.AttachPathAndPropagateNotifications(from, to.InputCollection[0]);
    }
    static IDTSVirtualInputColumn100 VCol(IDTSVirtualInput100 vin, string name)
    {
        foreach (IDTSVirtualInputColumn100 vc in vin.VirtualInputColumnCollection)
            if (string.Equals(vc.Name, name, StringComparison.OrdinalIgnoreCase)) return vc;
        throw new Exception("Colonne introuvable dans le flux : " + name);
    }

    static IDTSComponentMetaData100 OleDbSource(MainPipe pipe, string name, ConnectionManager cm, string sql)
    {
        var c = Comp(pipe, "Microsoft.OLEDBSource", name);
        UseConnection(c, cm);
        var inst = c.Instantiate();
        inst.SetComponentProperty("AccessMode", 2);          // commande SQL
        inst.SetComponentProperty("SqlCommand", sql);
        Reinit(c);
        return c;
    }

    // Destination OLE DB en chargement rapide ; colonnes associees par nom
    static IDTSComponentMetaData100 OleDbDestination(MainPipe pipe, string name, ConnectionManager cm, string table, IDTSOutput100 upstream)
    {
        var c = Comp(pipe, "Microsoft.OLEDBDestination", name);
        UseConnection(c, cm);
        var inst = c.Instantiate();
        inst.SetComponentProperty("AccessMode", 3);          // OpenRowset Using FastLoad
        inst.SetComponentProperty("OpenRowset", table);
        inst.SetComponentProperty("FastLoadKeepNulls", true);
        inst.SetComponentProperty("FastLoadOptions", "TABLOCK,CHECK_CONSTRAINTS");
        Link(pipe, upstream, c);
        Reinit(c);

        var input = c.InputCollection[0];
        var vin = input.GetVirtualInput();
        foreach (IDTSExternalMetadataColumn100 ext in input.ExternalMetadataColumnCollection)
        {
            IDTSVirtualInputColumn100 match = null;
            foreach (IDTSVirtualInputColumn100 vc in vin.VirtualInputColumnCollection)
                if (string.Equals(vc.Name, ext.Name, StringComparison.OrdinalIgnoreCase)) match = vc;
            if (match == null) continue;
            var ic = inst.SetUsageType(input.ID, vin, match.LineageID, DTSUsageType.UT_READONLY);
            inst.MapInputColumn(input.ID, ic.ID, ext.ID);
        }
        return c;
    }

    // Paquet type d'une dimension : vider le staging -> extraire -> appliquer le delta
    static void StagingThenProc(Package p, ConnectionManager source, string sourceName, string query,
                                string stagingTable, string procCall, string procTitle, string procDescription,
                                Func<MainPipe, IDTSComponentMetaData100, IDTSOutput100> middle)
    {
        var target = Target(p);
        var label = stagingTable.Replace("[", "").Replace("]", "").Replace(".", "_");
        var truncate = Sql(p, "Vider " + label, target, "TRUNCATE TABLE " + stagingTable + ";",
            "Le staging ne contient que l'extraction du jour.");
        var dft = DataFlow(p, "Extraire vers " + label, "Copie de la source vers la zone de transit.");
        var pipe = (MainPipe)dft.InnerObject;

        var src = OleDbSource(pipe, sourceName, source, query);
        IDTSOutput100 last = src.OutputCollection[0];
        if (middle != null) last = middle(pipe, src);
        var dst = OleDbDestination(pipe, "Staging " + label, target, stagingTable, last);

        var proc = Sql(p, procTitle, target, procCall, procDescription);
        Chain(p, truncate, dft, proc);
        PlaceVertical(p, truncate, dft, proc);
        PlaceFlow(dft, src, middle != null ? pipe.ComponentMetaDataCollection[1] : null, dst);
    }

    static void PlaceFlow(TaskHost dft, params IDTSComponentMetaData100[] comps)
    {
        int y = 30;
        foreach (var c in comps)
        {
            if (c == null) continue;
            Place(@"Package\" + dft.Name, @"Package\" + dft.Name + @"\" + c.Name, 60, y, 280);
            y += 100;
        }
    }

    // ================================================================== packages
    static void BuildDimDate(Package p)
    {
        p.Description = "Generation de la dimension Temps par code SQL, a partir de la date de debut du parametre DimDateStartDate.";
        var target = Target(p);
        var t = Sql(p, "Generer DimDate", target, "EXEC etl.usp_Generate_DimDate @StartDate = '2010-01-01', @EndDate = '2014-12-31';",
            "Insere uniquement les dates absentes : idempotent.");
        t.SetExpression("SqlStatementSource",
            "\"EXEC etl.usp_Generate_DimDate @StartDate = '\" + @[$Project::DimDateStartDate] + \"', @EndDate = \" + " +
            "(@[$Project::DimDateEndDate] == \"\" ? \"NULL\" : \"'\" + @[$Project::DimDateEndDate] + \"'\") + \";\"");
        PlaceVertical(p, t);
    }

    static void BuildDimCurrency(Package p)
    {
        p.Description = "DimCurrency depuis le fichier plat SampleCurrencyList (UTF-8, tabulations, sans en-tete) ; delta SCD 1.";
        var target = Target(p);

        var ff = p.Connections.Add("FLATFILE");
        ff.Name = "CM_SampleCurrencyList";
        ff.ConnectionString = CurrencyFile;
        ff.Properties["Format"].SetValue(ff, "Delimited");
        ff.Properties["ColumnNamesInFirstDataRow"].SetValue(ff, false);
        ff.Properties["CodePage"].SetValue(ff, 65001);
        ff.Properties["Unicode"].SetValue(ff, false);
        ff.Properties["HeaderRowDelimiter"].SetValue(ff, "\r\n");
        ff.Properties["TextQualifier"].SetValue(ff, "<none>");
        var ffc = (Wrap.IDTSConnectionManagerFlatFile100)ff.InnerObject;
        string[] names = { "Col_Id", "Col_Code", "Col_Name" };
        for (int i = 0; i < names.Length; i++)
        {
            var col = ffc.Columns.Add();
            col.ColumnType = "Delimited";
            col.ColumnDelimiter = i == names.Length - 1 ? "\r\n" : "\t";
            col.DataType = Wrap.DataType.DT_STR;
            col.MaximumWidth = 100;
            col.TextQualified = false;
            ((Wrap.IDTSName100)col).Name = names[i];
        }
        ff.SetExpression("ConnectionString", "@[$Project::CurrencyFilePath]");

        var truncate = Sql(p, "Vider stg_Currency", target, "TRUNCATE TABLE stg.Currency;", "Le staging ne contient que l'extraction du jour.");
        var dft = DataFlow(p, "Fichier plat vers stg_Currency", "Lecture du fichier, conversion UTF-8 -> Unicode, chargement du staging.");
        var pipe = (MainPipe)dft.InnerObject;

        var src = Comp(pipe, "Microsoft.FlatFileSource", "Fichier SampleCurrencyList");
        UseConnection(src, ff);
        src.Instantiate().SetComponentProperty("RetainNulls", false);
        Reinit(src);

        var dc = Comp(pipe, "Microsoft.DataConvert", "Conversion en Unicode");
        Link(pipe, src.OutputCollection[0], dc);
        var dci = dc.Instantiate();
        var vin = dc.InputCollection[0].GetVirtualInput();
        string[,] conv = { { "Col_Id", "SourceId", "10" }, { "Col_Code", "CurrencyAlternateKey", "10" }, { "Col_Name", "CurrencyName", "100" } };
        int outId = dc.OutputCollection[0].ID;
        for (int i = 0; i < conv.GetLength(0); i++)
        {
            var vc = VCol(vin, conv[i, 0]);
            dci.SetUsageType(dc.InputCollection[0].ID, vin, vc.LineageID, DTSUsageType.UT_READONLY);
            var oc = dci.InsertOutputColumnAt(outId, i, conv[i, 1], "Conversion de " + conv[i, 0]);
            dci.SetOutputColumnDataTypeProperties(outId, oc.ID, Wrap.DataType.DT_WSTR, int.Parse(conv[i, 2]), 0, 0, 0);
            dci.SetOutputColumnProperty(outId, oc.ID, "SourceInputColumnLineageID", vc.LineageID);
            dci.SetOutputColumnProperty(outId, oc.ID, "FastParse", false);
        }

        var dst = OleDbDestination(pipe, "Staging stg_Currency", target, "[stg].[Currency]", dc.OutputCollection[0]);
        var proc = Sql(p, "Delta SCD1 DimCurrency", target, "EXEC etl.usp_Load_DimCurrency;",
            "Nettoyage (BOM, espaces), mise a jour des libelles modifies, insertion des nouvelles devises.");
        Chain(p, truncate, dft, proc);
        PlaceVertical(p, truncate, dft, proc);
        PlaceFlow(dft, src, dc, dst);
    }

    static void BuildDimScenario(Package p)
    {
        p.Description = "DimScenario depuis AdventureWorksDW ; delta SCD 1 (cle metier = nom du scenario).";
        StagingThenProc(p, SourceDW(p), "AdventureWorksDW DimScenario",
            "SELECT ScenarioKey AS SourceScenarioKey, ScenarioName FROM dbo.DimScenario",
            "[stg].[Scenario]", "EXEC etl.usp_Load_DimScenario;", "Delta SCD1 DimScenario",
            "Insere les scenarios absents du datamart.", null);
    }

    static void BuildDimDepartmentGroup(Package p)
    {
        p.Description = "DimDepartmentGroup depuis la base transactionnelle AdventureWorks (HumanResources.Department) ; delta SCD 1.";
        StagingThenProc(p, SourceOLTP(p), "OLTP HumanResources Department",
            "SELECT CAST(GroupName AS nvarchar(50)) AS DepartmentGroupName, MIN(DepartmentID) AS FirstDepartmentID, " +
            "COUNT(*) AS DepartmentCount FROM HumanResources.Department GROUP BY GroupName",
            "[stg].[DepartmentGroup]", "EXEC etl.usp_Load_DimDepartmentGroup;", "Delta SCD1 DimDepartmentGroup",
            "Cree la racine Corporate si besoin et insere les nouveaux groupes.", null);
    }

    static void BuildDimAccount(Package p)
    {
        p.Description = "DimAccount (plan de comptes parent-enfant) depuis AdventureWorksDW ; delta SCD 1.";
        StagingThenProc(p, SourceDW(p), "AdventureWorksDW DimAccount",
            "SELECT AccountKey AS SourceAccountKey, AccountCodeAlternateKey, ParentAccountCodeAlternateKey, AccountDescription, " +
            "AccountType, Operator, CustomMembers, ValueType, CustomMemberOptions FROM dbo.DimAccount",
            "[stg].[Account]", "EXEC etl.usp_Load_DimAccount;", "Delta SCD1 DimAccount",
            "Met a jour les comptes modifies, insere les nouveaux, resout ParentAccountKey.", null);
    }

    static void BuildDimOrganization(Package p)
    {
        p.Description = "DimOrganization depuis AdventureWorksDW ; SCD 1 (nom) + SCD 2 (detention, devise, rattachement).";
        var target = Target(p);
        Func<MainPipe, IDTSComponentMetaData100, IDTSOutput100> lookup = (pipe, src) =>
        {
            var lk = Comp(pipe, "Microsoft.Lookup", "Lookup CurrencyKey");
            UseConnection(lk, target);
            var li = lk.Instantiate();
            li.SetComponentProperty("SqlCommand", "SELECT CurrencyKey, CurrencyAlternateKey FROM dbo.DimCurrency");
            li.SetComponentProperty("CacheType", 0);         // cache complet : 105 lignes
            Link(pipe, src.OutputCollection[0], lk);
            Reinit(lk);
            var input = lk.InputCollection[0];
            var vin = input.GetVirtualInput();
            var key = li.SetUsageType(input.ID, vin, VCol(vin, "CurrencyAlternateKey").LineageID, DTSUsageType.UT_READONLY);
            li.SetInputColumnProperty(input.ID, key.ID, "JoinToReferenceColumn", "CurrencyAlternateKey");
            var match = lk.OutputCollection[0];
            var oc = li.InsertOutputColumnAt(match.ID, 0, "CurrencyKey", "Cle de substitution de la devise dans le datamart");
            li.SetOutputColumnProperty(match.ID, oc.ID, "CopyFromReferenceColumn", "CurrencyKey");
            oc.SetDataTypeProperties(Wrap.DataType.DT_I4, 0, 0, 0, 0);
            return match;
        };
        var effective = "\"EXEC etl.usp_Load_DimOrganization @EffectiveDate = \" + " +
            "(@[$Project::ScdEffectiveDate] == \"\" ? \"NULL\" : \"'\" + @[$Project::ScdEffectiveDate] + \"'\") + \";\"";
        StagingThenProc(p, SourceDW(p), "AdventureWorksDW DimOrganization",
            "SELECT o.OrganizationKey AS OrganizationAlternateKey, o.ParentOrganizationKey AS ParentOrganizationAlternateKey, " +
            "o.PercentageOfOwnership, o.OrganizationName, c.CurrencyAlternateKey " +
            "FROM dbo.DimOrganization o LEFT JOIN dbo.DimCurrency c ON c.CurrencyKey = o.CurrencyKey",
            "[stg].[Organization]", "EXEC etl.usp_Load_DimOrganization @EffectiveDate = NULL;", "SCD1 + SCD2 DimOrganization",
            "Type 1 : nom. Type 2 : pourcentage de detention, devise, parent. Date d'effet : parametre ScdEffectiveDate (vide = aujourd'hui).",
            lookup);
        foreach (Executable e in p.Executables)
        {
            var th = e as TaskHost;
            if (th != null && th.Name == "SCD1 + SCD2 DimOrganization") th.SetExpression("SqlStatementSource", effective);
        }
    }

    const string FactQuery =
        "SELECT f.FinanceKey AS SourceFinanceKey, f.DateKey, f.OrganizationKey AS OrganizationAlternateKey, " +
        "g.DepartmentGroupName, s.ScenarioName, a.AccountCodeAlternateKey, f.Amount, f.[Date] " +
        "FROM dbo.FactFinance f " +
        "LEFT JOIN dbo.DimDepartmentGroup g ON g.DepartmentGroupKey = f.DepartmentGroupKey " +
        "LEFT JOIN dbo.DimScenario s ON s.ScenarioKey = f.ScenarioKey " +
        "LEFT JOIN dbo.DimAccount a ON a.AccountKey = f.AccountKey ";

    static void BuildFactFinance(Package p)
    {
        p.Description = "FactFinance : delta par fenetre glissante (filigrane = 1er jour du mois de la derniere date chargee).";
        var target = Target(p);
        var source = SourceDW(p);

        p.Variables.Add("FromDateKey", false, "User", 0);
        p.Variables.Add("RowsExtracted", false, "User", 0);
        var q = p.Variables.Add("SourceQuery", false, "User", FactQuery + "WHERE f.DateKey >= 0");
        q.EvaluateAsExpression = true;
        q.Expression = "\"" + FactQuery + "WHERE f.DateKey >= \" + (DT_WSTR, 12) @[User::FromDateKey]";

        var wm = Sql(p, "Lire le filigrane", target, "EXEC etl.usp_Get_FactFinance_FromDateKey @ForcedFromDateKey = 0;",
            "Calcule la date de debut de la fenetre a recharger (0 = chargement complet).");
        wm.SetExpression("SqlStatementSource",
            "\"EXEC etl.usp_Get_FactFinance_FromDateKey @ForcedFromDateKey = \" + (DT_WSTR, 12) @[$Project::FactReloadFromDateKey] + \";\"");
        var wmt = (ExecuteSQLTask)wm.InnerObject;
        wmt.ResultSetType = ResultSetType.ResultSetType_SingleRow;
        var rb = (IDTSResultBinding)wmt.ResultSetBindings.Add();
        rb.ResultName = "0";
        rb.DtsVariableName = "User::FromDateKey";

        var truncate = Sql(p, "Vider stg_Finance", target, "TRUNCATE TABLE stg.Finance;", "Le staging ne contient que la fenetre extraite.");
        var dft = DataFlow(p, "Extraire la fenetre vers stg_Finance", "Seules les lignes de la fenetre sont lues dans la source.");
        var pipe = (MainPipe)dft.InnerObject;
        var src = OleDbSource(pipe, "AdventureWorksDW FactFinance (fenetre)", source, FactQuery + "WHERE f.DateKey >= 0");
        var si = src.Instantiate();
        si.SetComponentProperty("AccessMode", 3);           // commande SQL depuis une variable
        si.SetComponentProperty("SqlCommandVariable", "User::SourceQuery");

        var rc = Comp(pipe, "Microsoft.RowCount", "Compter les lignes extraites");
        rc.Instantiate().SetComponentProperty("VariableName", "User::RowsExtracted");
        Link(pipe, src.OutputCollection[0], rc);
        var dst = OleDbDestination(pipe, "Staging stg_Finance", target, "[stg].[Finance]", rc.OutputCollection[0]);

        var load = Sql(p, "Charger FactFinance", target, "EXEC etl.usp_Load_FactFinance @FromDateKey = 0;",
            "Supprime puis recharge la fenetre ; resolution des cles (SCD2 a la date du fait) ; rejets journalises.");
        load.SetExpression("SqlStatementSource", "\"EXEC etl.usp_Load_FactFinance @FromDateKey = \" + (DT_WSTR, 12) @[User::FromDateKey] + \";\"");

        Chain(p, wm, truncate, dft, load);
        PlaceVertical(p, wm, truncate, dft, load);
        PlaceFlow(dft, src, rc, dst);
    }

    static void BuildProcessCube(Package p)
    {
        p.Description = "Retraitement complet de la base multidimensionnelle LightFinanceOLAP apres le chargement.";
        var cm = p.Connections.Add("MSOLAP100");
        cm.Name = "CM_SSAS_LightFinanceOLAP";
        cm.ConnectionString = "Data Source=" + ServerName + ";Initial Catalog=" + OlapDatabase + ";Provider=MSOLAP;Integrated Security=SSPI;Impersonation Level=Impersonate;";
        cm.SetExpression("ServerName", "@[$Project::SsasServerName]");

        var th = (TaskHost)p.Executables.Add("Microsoft.DataTransformationServices.Tasks.DTSProcessingTask.ASExecuteDDLTask, Microsoft.SqlServer.ASTasks, Version=17.0.0.0, Culture=neutral, PublicKeyToken=89845dcd8080cc91");
        th.Name = "Traiter le cube (ProcessFull)";
        th.Description = "Commande XMLA : ProcessFull de la base LightFinanceOLAP.";
        th.Properties["ConnectionName"].SetValue(th, cm.Name);
        th.DelayValidation = true;                         // la base OLAP peut ne pas encore exister
        th.Properties["SourceType"].SetValue(th, 0);       // DirectInput
        th.Properties["Source"].SetValue(th,
            "<Batch xmlns=\"http://schemas.microsoft.com/analysisservices/2003/engine\">\r\n" +
            "  <Process>\r\n    <Object><DatabaseID>" + OlapDatabase + "</DatabaseID></Object>\r\n" +
            "    <Type>ProcessFull</Type>\r\n  </Process>\r\n</Batch>");
        PlaceVertical(p, th);
    }

    static void BuildMaster(Package p)
    {
        p.Description = "Orchestration : dimensions independantes en parallele, puis organisation (depend des devises), faits, cube.";
        Func<string, string, TaskHost> run = (child, title) =>
        {
            var th = (TaskHost)p.Executables.Add("STOCK:ExecutePackageTask");
            th.Name = title;
            th.Properties["UseProjectReference"].SetValue(th, true);
            th.Properties["PackageName"].SetValue(th, child + ".dtsx");
            return th;
        };
        var date = run("LoadDimDate", "DimDate");
        var cur = run("LoadDimCurrency", "DimCurrency");
        var sce = run("LoadDimScenario", "DimScenario");
        var dep = run("LoadDimDepartmentGroup", "DimDepartmentGroup");
        var acc = run("LoadDimAccount", "DimAccount");
        var org = run("LoadDimOrganization", "DimOrganization (SCD)");
        var fact = run("LoadFactFinance", "FactFinance");
        var cube = run("ProcessCube", "Traiter le cube SSAS");

        // org attend les devises ; les faits attendent toutes les dimensions
        p.PrecedenceConstraints.Add(cur, org);
        foreach (var d in new Executable[] { date, sce, dep, acc, org }) p.PrecedenceConstraints.Add(d, fact);
        var toCube = p.PrecedenceConstraints.Add(fact, cube);
        toCube.EvalOp = DTSPrecedenceEvalOp.ExpressionAndConstraint;
        toCube.Value = DTSExecResult.Success;
        toCube.Expression = "@[$Project::ProcessCube]";

        string[] dims = { "DimDate", "DimCurrency", "DimScenario", "DimDepartmentGroup", "DimAccount" };
        for (int i = 0; i < dims.Length; i++) Place("Package", @"Package\" + dims[i], 20 + i * 230, 30, 200);
        Place("Package", @"Package\DimOrganization (SCD)", 250, 150, 200);
        Place("Package", @"Package\FactFinance", 480, 270, 200);
        Place("Package", @"Package\Traiter le cube SSAS", 480, 390, 200);
    }

    // ================================================================== disposition
    static void AddDesignLayout(string file)
    {
        var sb = new StringBuilder();
        sb.Append("<!--This CDATA section contains the layout information of the package. The section includes information such as (x,y) coordinates, width, and height.-->\r\n");
        sb.Append("<!--If you manually edit this section and make a mistake, you can delete it. -->\r\n");
        sb.Append("<!--The package will still be able to load normally but the previous layout information will be lost and the designer will automatically re-arrange the elements on the design surface.-->\r\n");
        sb.Append("<Objects Version=\"8\">\r\n");
        foreach (var kv in Layouts)
        {
            bool isPackage = kv.Key == "Package";
            sb.Append(isPackage ? "  <Package design-time-name=\"Package\">\r\n" : "  <TaskHost design-time-name=\"" + Esc(kv.Key) + "\">\r\n");
            sb.Append("    <LayoutInfo>\r\n");
            sb.Append("      <GraphLayout Capacity=\"8\" xmlns=\"clr-namespace:Microsoft.SqlServer.IntegrationServices.Designer.Model.Serialization;assembly=Microsoft.SqlServer.IntegrationServices.Graph\">\r\n");
            foreach (var node in kv.Value)
            {
                var parts = node.Value.Split('|');
                sb.Append("        <NodeLayout Size=\"" + parts[1] + ",42\" Id=\"" + Esc(node.Key) + "\" TopLeft=\"" + parts[0] + "\" />\r\n");
            }
            sb.Append("      </GraphLayout>\r\n    </LayoutInfo>\r\n");
            sb.Append(isPackage ? "  </Package>\r\n" : "  </TaskHost>\r\n");
        }
        sb.Append("</Objects>");

        var doc = new XmlDocument();
        doc.PreserveWhitespace = true;
        doc.Load(file);
        const string dts = "www.microsoft.com/SqlServer/Dts";
        var el = doc.CreateElement("DTS", "DesignTimeProperties", dts);
        el.AppendChild(doc.CreateCDataSection(sb.ToString()));
        doc.DocumentElement.AppendChild(el);
        doc.Save(file);
    }
    static string Esc(string s) { return s.Replace("&", "&amp;").Replace("\"", "&quot;").Replace("<", "&lt;"); }

    // ================================================================== projet
    static void WriteProject(List<KeyValuePair<string, Package>> packages)
    {
        var binDir = Path.Combine(OutDir, @"bin\Development");
        Directory.CreateDirectory(binDir);
        var ispac = Path.Combine(binDir, ProjectName + ".ispac");
        if (File.Exists(ispac)) File.Delete(ispac);

        var proj = Project.CreateProject(ispac);
        proj.Name = ProjectName;
        proj.Description = "Mini-projet Datamart Finance : alimentation de LightFinanceDW";
        proj.ProtectionLevel = DTSProtectionLevel.DontSaveSensitive;
        AddParam(proj, "ServerName", TypeCode.String, ServerName, "Instance SQL Server (sources et datamart)");
        AddParam(proj, "SourceDwDatabase", TypeCode.String, SourceDw, "Base AdventureWorksDW installee");
        AddParam(proj, "SourceOltpDatabase", TypeCode.String, SourceOltp, "Base transactionnelle AdventureWorks installee");
        AddParam(proj, "CurrencyFilePath", TypeCode.String, CurrencyFile, "Chemin du fichier plat SampleCurrencyList");
        AddParam(proj, "DimDateStartDate", TypeCode.String, "2010-01-01", "Date de debut de DimDate (aaaa-mm-jj)");
        AddParam(proj, "DimDateEndDate", TypeCode.String, "2014-12-31", "Date de fin de DimDate (vide = 31/12 de l'annee prochaine)");
        AddParam(proj, "ScdEffectiveDate", TypeCode.String, "", "Date d'effet des changements SCD2 (vide = aujourd'hui)");
        AddParam(proj, "FactReloadFromDateKey", TypeCode.Int32, 0, "Forcer le rechargement des faits depuis cette DateKey (0 = filigrane automatique)");
        AddParam(proj, "SsasServerName", TypeCode.String, ServerName, "Instance Analysis Services");
        AddParam(proj, "ProcessCube", TypeCode.Boolean, true, "Traiter le cube a la fin du Master");

        foreach (var kv in packages) proj.PackageItems.Add(kv.Value, kv.Key);
        proj.Save();
        proj.Dispose();

        // Extraction du manifeste et des parametres pour le projet Visual Studio
        string manifest = null;
        using (var zip = ZipFile.OpenRead(ispac))
        {
            foreach (var entry in zip.Entries)
            {
                if (entry.FullName == "@Project.manifest")
                    using (var r = new StreamReader(entry.Open())) manifest = r.ReadToEnd();
                if (entry.FullName == "Project.params")
                    entry.ExtractToFile(Path.Combine(OutDir, "Project.params"), true);
                if (entry.FullName.EndsWith(".dtsx"))
                    entry.ExtractToFile(Path.Combine(OutDir, entry.FullName), true);
            }
        }
        var mdoc = new XmlDocument();
        mdoc.LoadXml(manifest);

        var sb = new StringBuilder();
        sb.Append("<?xml version=\"1.0\" encoding=\"utf-8\"?>\r\n");
        sb.Append("<Project xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\">\r\n");
        sb.Append("  <DeploymentModel>Project</DeploymentModel>\r\n");
        sb.Append("  <ProductVersion>17.0.1016.0</ProductVersion>\r\n");
        sb.Append("  <SchemaVersion>9.0.1.0</SchemaVersion>\r\n");
        sb.Append("  <State>$base64$" + Convert.ToBase64String(Encoding.UTF8.GetBytes(mdoc.DocumentElement.OuterXml)) + "</State>\r\n");
        sb.Append("  <Database>\r\n    <Name>" + ProjectName + ".database</Name>\r\n    <FullPath>" + ProjectName + ".database</FullPath>\r\n  </Database>\r\n");
        sb.Append("  <DataSources />\r\n  <DataSourceViews />\r\n");
        sb.Append("  <DeploymentModelSpecificContent>\r\n    <Manifest>\r\n      ");
        sb.Append(mdoc.DocumentElement.OuterXml);
        sb.Append("\r\n    </Manifest>\r\n  </DeploymentModelSpecificContent>\r\n");
        sb.Append("  <ControlFlowParts />\r\n  <Miscellaneous />\r\n");
        sb.Append("  <Configurations>\r\n    <Configuration>\r\n      <Name>Development</Name>\r\n      <Options>\r\n");
        sb.Append("        <OutputPath>bin</OutputPath>\r\n        <ConnectionMappings />\r\n        <ConnectionProviderMappings />\r\n");
        sb.Append("        <ConnectionSecurityMappings />\r\n        <DatabaseStorageLocations />\r\n");
        sb.Append("        <TargetServerVersion>SQLServer2025</TargetServerVersion>\r\n");
        sb.Append("        <ParameterConfigurationValues />\r\n");
        sb.Append("      </Options>\r\n    </Configuration>\r\n  </Configurations>\r\n");
        sb.Append("  <PropertyGroup Label=\"Globals\">\r\n    <ProjectGuid>{" + Guid.NewGuid() + "}</ProjectGuid>\r\n  </PropertyGroup>\r\n");
        sb.Append("</Project>\r\n");
        File.WriteAllText(Path.Combine(OutDir, ProjectName + ".dtproj"), sb.ToString(), new UTF8Encoding(true));

        File.WriteAllText(Path.Combine(OutDir, ProjectName + ".database"),
            "<Database xmlns:xsd=\"http://www.w3.org/2001/XMLSchema\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" " +
            "xmlns:ddl2=\"http://schemas.microsoft.com/analysisservices/2003/engine/2\" xmlns:ddl2_2=\"http://schemas.microsoft.com/analysisservices/2003/engine/2/2\" " +
            "xmlns:ddl100_100=\"http://schemas.microsoft.com/analysisservices/2008/engine/100/100\" xmlns:ddl200=\"http://schemas.microsoft.com/analysisservices/2010/engine/200\" " +
            "xmlns:ddl200_200=\"http://schemas.microsoft.com/analysisservices/2010/engine/200/200\" xmlns:ddl300=\"http://schemas.microsoft.com/analysisservices/2011/engine/300\" " +
            "xmlns:ddl300_300=\"http://schemas.microsoft.com/analysisservices/2011/engine/300/300\" xmlns:ddl400=\"http://schemas.microsoft.com/analysisservices/2012/engine/400\" " +
            "xmlns:ddl400_400=\"http://schemas.microsoft.com/analysisservices/2012/engine/400/400\" xmlns:ddl500=\"http://schemas.microsoft.com/analysisservices/2013/engine/500\" " +
            "xmlns:ddl500_500=\"http://schemas.microsoft.com/analysisservices/2013/engine/500/500\" xmlns:dwd=\"http://schemas.microsoft.com/DataWarehouse/Designer/1.0\" " +
            "xmlns=\"http://schemas.microsoft.com/analysisservices/2003/engine\">\r\n  <ID>" + ProjectName + "</ID>\r\n  <Name>" + ProjectName + "</Name>\r\n" +
            "  <CreatedTimestamp>0001-01-01T00:00:00Z</CreatedTimestamp>\r\n  <LastSchemaUpdate>0001-01-01T00:00:00Z</LastSchemaUpdate>\r\n" +
            "  <LastProcessed>0001-01-01T00:00:00Z</LastProcessed>\r\n  <State>Unprocessed</State>\r\n  <LastUpdate>0001-01-01T00:00:00Z</LastUpdate>\r\n" +
            "  <DataSourceImpersonationInfo>\r\n    <ImpersonationMode>Default</ImpersonationMode>\r\n    <ImpersonationInfoSecurity>Unchanged</ImpersonationInfoSecurity>\r\n" +
            "  </DataSourceImpersonationInfo>\r\n</Database>", new UTF8Encoding(true));
    }

    static void AddParam(Project proj, string name, TypeCode type, object value, string description)
    {
        var prm = proj.Parameters.Add(name, type);
        prm.Value = value;
        prm.Description = description;
        prm.Required = false;
        prm.Sensitive = false;
    }
}
