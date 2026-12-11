# Datamart Finance — AdventureWorks

Mini-projet de Data Warehouse (INPT) : chaîne décisionnelle complète, des sources AdventureWorks jusqu'au tableau de bord.

**Sources** (AdventureWorksDW, AdventureWorks OLTP, fichier plat) → **SSIS** → datamart **LightFinanceDW** (SQL Server 2025) → cube **SSAS multidimensionnel** LightFinanceOLAP → tableau de bord **Power BI** (connexion directe au cube).

- Présentation : [`docs/Presentation_Datamart_Finance.pptx`](docs/Presentation_Datamart_Finance.pptx)
- Vidéo de démonstration : *(lien à ajouter)*

![Tableau de bord Power BI](docs/captures/pbi_page1_vue_ensemble.jpg)

## 1. Contenu du dépôt

| Dossier | Contenu |
|---|---|
| `sql/` | `01` création de la base · `02` génération de DimDate · `03` procédures des dimensions · `04` procédures des faits · `05`/`05b` démo SCD et restauration · `06` contrôles qualité · `07` historique SCD · `08` chiffres de référence en SQL · `09` test de rejet |
| `SSIS/LightFinanceETL/` | Projet Visual Studio (`.dtproj`) : 9 packages `.dtsx`, `Project.params`, `.ispac` |
| `SSAS/LightFinanceOLAP/` | Projet multidimensionnel (`.dwproj`) : source, DSV, 6 dimensions, cube `Finance` ; `Controle_EF2012.mdx` |
| `PowerBI/` | Projet Power BI `FinanceDashboard.pbip` (3 pages, connexion directe au cube) |
| `data/` | `SampleCurrencyList.txt`, le fichier plat des devises |
| `docs/` | Présentation et captures du tableau de bord |
| `tools/` | `Reset-Tout.ps1` (reconstruction complète), `Build-Tools.ps1`, exécuteur SSIS, générateurs C# et PowerShell des projets, `Controle-Cube.ps1` |

## 2. Prérequis

- SQL Server 2025 Developer avec **Database Engine**, **Integration Services** et **Analysis Services en mode multidimensionnel**, instance par défaut `localhost`, authentification Windows.
- Bases `AdventureWorks` et `AdventureWorksDW` restaurées.
- Visual Studio 2022 avec les extensions **SQL Server Integration Services Projects** et **Microsoft Analysis Services Projects**.
- Power BI Desktop.

## 3. Installer et tout reconstruire

Depuis la racine du dépôt, dans PowerShell :

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\Build-Tools.ps1   # une fois : compile les outils
powershell -ExecutionPolicy Bypass -File .\tools\Reset-Tout.ps1    # ≈ 1 minute
```

`Reset-Tout.ps1` recrée LightFinanceDW, exécute `Master.dtsx`, déploie et traite le cube, puis lance les contrôles.

Le chemin du fichier plat est le paramètre de projet SSIS `CurrencyFilePath`. Il est à adapter (dans `Project.params` sous Visual Studio) si le dépôt n'est pas cloné dans `C:\Users\mehdi\Downloads\DWH`.

Relancer seulement l'ETL et le cube, en mode delta :

```powershell
& "C:\Program Files\Microsoft SQL Server\170\DTS\Binn\DTExec.exe" /Project .\SSIS\LightFinanceETL\bin\Development\LightFinanceETL.ispac /Package Master.dtsx
```

## 4. Choix de conception

**Tables.** Le DDL du sujet est repris à l'identique, avec ces ajouts :
- dans `DimOrganization` : la clé métier, le parent exprimé en clé métier, `RowStartDate`, `RowEndDate` et `IsCurrent` (SCD 2) ;
- dans `FactFinance` : une clé primaire et un index sur `DateKey`.

Deux schémas techniques complètent le modèle : `stg` (zone de transit) et `etl` (procédures, journal `LoadLog`, rejets `FactFinance_Reject`).

**Modes de chargement.**

| Table | Source | Mode | Justification |
|---|---|---|---|
| DimDate | code SQL, début 2010-01-01 | incrémental | n'insère que les dates absentes |
| DimCurrency | fichier plat | delta SCD 1 | libellés corrigés ; clés stables |
| DimScenario | AdventureWorksDW | delta SCD 1 | |
| DimDepartmentGroup | **AdventureWorks (OLTP)** `HumanResources.Department` | delta SCD 1 | racine « Corporate » créée par l'ETL |
| DimAccount | AdventureWorksDW | delta SCD 1 | parent résolu par clé métier |
| DimOrganization | AdventureWorksDW | **SCD 1 + SCD 2** | type 1 : nom ; type 2 : détention, devise, rattachement |
| FactFinance | AdventureWorksDW | fenêtre glissante | supprime puis recharge depuis le 1er jour du dernier mois chargé |

Pourquoi pas de chargement complet : un `TRUNCATE` renumérote les clés `IDENTITY` référencées par les faits et efface l'historique SCD 2.

**SSIS.** Les flux de données remplissent le staging : source plate UTF-8 avec Data Conversion, Lookup `CurrencyKey`, Row Count, destinations en chargement rapide. La logique SCD et la résolution des clés sont dans des procédures T-SQL ensemblistes : la transformation SCD de SSIS travaille ligne par ligne et ne sait pas re-rattacher une hiérarchie parent-enfant. `Master.dtsx` lance 5 dimensions en parallèle, puis l'organisation, les faits et le traitement du cube.

**Cube.** Le cube porte les règles comptables :
- hiérarchies parent-enfant et opérateurs unaires du plan de comptes ;
- agrégation `ByAccount` : les soldes d'actif et de passif prennent le dernier mois connu, les produits et charges sont sommés ;
- scénario non agrégeable (Réel par défaut) ;
- devise en dimension référencée via l'organisation.

Mesures MDX : Réel, Budget, écarts, taux de réalisation (sur les seuls mois budgétés), N-1, cumul annuel, chiffre d'affaires net, marges, total actif, trésorerie, plus le KPI « Réalisation du budget ».

## 5. Résultats vérifiés

- 39 409 faits chargés, **0 écart** source/cible (lignes et montants par scénario), **0 rejet**.
- DimDate générée : 0 écart avec AdventureWorksDW sur 2011-2014.
- Relance sans changement : 0 insertion dans les dimensions, seule la fenêtre du dernier mois est rechargée.
- Démo SCD : France et Canadian Division historisées (deux versions, faits répartis selon leur date), Germany renommée sans historique.
- Exercice fiscal 2011-2012 : les mêmes indicateurs dans le cube (`tools/Controle-Cube.ps1`) et en SQL pur (`sql/08_reference_EF2012.sql`). Chiffre d'affaires net 32 746 340, marge brute 22 378 319, résultat net 6 937 863, taux de réalisation du budget 52,1 %.
- Test de rejet (`sql/09_test_rejet.sql`) : une écriture sans date valide est tracée dans `etl.FactFinance_Reject`, les faits restent intacts, et le test est annulé par `ROLLBACK`.

Anomalies de la **source**, détectées par les contrôles et non corrigées en silence :
- AdventureWorksDW range janvier-juin 2010 **et** janvier-juin 2011 dans l'exercice 2010 ;
- décembre 2013 est incomplet (6 lignes de passif, aucun actif), d'où un bilan 2013 non équilibré.

## 6. Limites et améliorations

1. **Montants en devises locales additionnés** → charger `FactCurrencyRate` et activer la conversion de devises du cube vers USD.
2. **Le delta des faits ne voit pas une correction antérieure au dernier mois** → capture des changements (CDC ou rowversion), ou fenêtre paramétrée par la clôture.
3. **Exploitation manuelle** → déploiement dans SSISDB, planification avec SQL Server Agent, alertes sur `etl.LoadLog` et les rejets.

## 7. Note sur la génération des projets

Les projets SSIS, SSAS et Power BI ont été générés par code (`tools/SsisGenerator`, `tools/CubeGenerator`, `tools/PbiGenerator`) à partir des modèles objets de Microsoft (ManagedDTS 17, AMO 19). Ils ont ensuite été ouverts et vérifiés dans Visual Studio 2022 et Power BI Desktop, qui les éditent comme n'importe quel projet. Le rapport Power BI a été réenregistré par Power BI Desktop au format PBIR.
