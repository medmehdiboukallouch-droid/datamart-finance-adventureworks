// Execute un package du projet LightFinanceETL.ispac hors de Visual Studio.
// (Le DTExec livre avec l'extension SSIS de VS 2022 ne demarre pas hors de VS :
//  ses objets COM ne sont enregistres que par manifeste.)
// Usage : RunSsis.exe <projet.ispac> <package.dtsx> [Parametre=Valeur ...]
//   ex. : RunSsis.exe LightFinanceETL.ispac Master.dtsx ProcessCube=false
using System;
using System.IO;
using Microsoft.SqlServer.Dts.Runtime;

class RunSsis
{
    class Events : DefaultEvents
    {
        public override bool OnError(DtsObject source, int errorCode, string subComponent, string description,
                                     string helpFile, int helpContext, string idofInterfaceWithError)
        {
            Console.ForegroundColor = ConsoleColor.Red;
            Console.WriteLine("  ERREUR [" + subComponent + "] " + description);
            Console.ResetColor();
            return false;
        }
        public override void OnWarning(DtsObject source, int warningCode, string subComponent, string description,
                                       string helpFile, int helpContext, string idofInterfaceWithError)
        {
            if (description.Contains("ne sont pas utilis") || description.Contains("not used")) return; // colonnes inutilisees
            Console.WriteLine("  avert. [" + subComponent + "] " + description);
        }
        public override void OnPostExecute(Executable exec, ref bool fireAgain)
        {
            var th = exec as TaskHost;
            if (th != null) Console.WriteLine("  {0,-45} {1}", th.Name, th.ExecutionResult);
        }
    }

    static int Main(string[] args)
    {
        if (args.Length < 2) { Console.WriteLine("Usage : RunSsis.exe <projet.ispac> <package.dtsx> [Param=Valeur ...]"); return 2; }
        AppDomain.CurrentDomain.AssemblyResolve += (s, e) =>
        {
            // taches d'Integration Services 2025 et leurs dependances (AMO pour la tache Analysis Services)
            foreach (var dir in new[] { @"C:\Program Files\Microsoft SQL Server\170\DTS\Tasks", @"C:\Program Files\Microsoft SQL Server\170\DTS\Binn" })
            {
                var dll = Path.Combine(dir, new System.Reflection.AssemblyName(e.Name).Name + ".dll");
                if (File.Exists(dll)) return System.Reflection.Assembly.LoadFrom(dll);
            }
            return null;
        };

        using (var project = Project.OpenProject(Path.GetFullPath(args[0])))
        {
            for (int i = 2; i < args.Length; i++)
            {
                var kv = args[i].Split(new[] { '=' }, 2);
                var prm = project.Parameters[kv[0]];
                prm.Value = Convert.ChangeType(kv[1], prm.DataType);
                Console.WriteLine("Parametre " + kv[0] + " = " + kv[1]);
            }
            var package = project.PackageItems[args[1]].LoadPackage(null);
            Console.WriteLine("Execution de " + args[1] + " ...");
            var start = DateTime.Now;
            var result = package.Execute(null, null, new Events(), null, null);
            Console.WriteLine("Resultat : " + result + " (" + (DateTime.Now - start).TotalSeconds.ToString("0.0") + " s)");
            return result == DTSExecResult.Success ? 0 : 1;
        }
    }
}
