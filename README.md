# Rural Health Access Gaps USA

Live dashboard: https://saroj-s-wagh.github.io/Rural-Health-Access-Gaps-USA/

**Where are rural Americans losing access to care, and who is most affected?**

An end-to-end analytics project using only free federal data: a SQL data warehouse (star schema, logged ETL, distance analysis, data quality           checks) and a Power BI report covering every U.S. county, with a state deep dive on Texas. The warehouse runs in **DuckDB inside Google Colab** (no install, works from any browser) and also ships as **T-SQL for SQL Server**.

![Overview](docs/images/01_overview.png)

## Key findings

From the first full run on real data. Details, tables and caveats: [docs/findings.md](docs/findings.md).

- **About 400,000 rural Americans live more than 30 miles from an emergency department** (straight line, 0.9% of rural residents). In Alaska that is 29% of rural residents; in Nevada about 10% and in Arizona about 7%.
- **Remote rural residents live almost twice as far from an ED as metro residents** (8.0 vs 4.3 miles on average).
- **105 rural counties in 23 states are care deserts** (no ED within 30 miles of the county center, plus a primary care shortage). About 1.02 million people live in those counties, and about 254,000 of them are themselves more than 30 miles from an ED. On average these counties have 2.4 points more uninsured residents than other rural counties.
- **92% of remote rural counties carry both primary care and mental health shortage designations**, compared with 71% of metro counties.
- **Texas:** the South Texas border (Zapata, Brooks, Duval, Jim Hogg) has the state's largest access gaps.
- Hospital closures are not loaded yet, so they are not reflected in these results.

> **Corrected on December 23, 2026.** The first version said 1.3 million people and 127 counties. It counted everyone in a county whose center was more than 30 miles from an ED, and it used a hospital list that was missing some working ERs. People are now counted by neighborhood, with a corrected ER list. [What changed](docs/findings.md#what-changed-in-the-december-23-correction) · [How it is counted](docs/methodology.md#counting-people-more-than-30-miles-from-an-ed)

## Why it matters

About one in five Americans lives in a rural area. Hospital closures, provider shortages and long travel distances delay emergency and behavioral health care and widen health gaps. This project turns scattered federal datasets into one county-level view that health departments, hospital associations and policymakers can use to target funding such as Rural Emergency Hospital conversions, telehealth and workforce programs.

## Data

Each agency updates on its own schedule, so the data is a mix of years:

| Source | Publisher | Year of the data |
|---|---|---|
| Hospital General Information (ER list) | CMS | October 2026 release, downloaded December 2026 |
| Corrections to the ER list and hospital coordinates | This project ([data/reference](data/reference/)) | December 2026 |
| Health Professional Shortage Areas (primary care, mental health) | HRSA | Downloaded December 2026 |
| Population, income, uninsured, age 65+ (American Community Survey 5-year) | U.S. Census Bureau | 2019-2023 combined |
| Where people live (block group centers of population) | U.S. Census Bureau | 2020 Census |
| Rural-Urban Continuum Codes | USDA ERS | 2023 |
| County and ZIP Gazetteer files | U.S. Census Bureau | 2024 |
| Rural Hospital Closures 2005 to present | UNC Sheps Center | Not loaded yet |

So the 400,000 compares ERs on the late 2026 list with where people lived in 2020, scaled to 2019-2023 county populations.

Details, links and variable codes: [docs/data_sources.md](docs/data_sources.md). Methods and limitations: [docs/methodology.md](docs/methodology.md).

## Architecture

```mermaid
flowchart LR
    A[Public sources<br/>HRSA, CMS, Census, USDA, Sheps] -->|Python extract| B[data/staging CSV]
    B -->|read_csv / BULK INSERT| C[(stg schema<br/>raw text)]
    C -->|logged ETL steps<br/>clean, match, geocode| D[(dw schema<br/>star schema)]
    D -->|views| E[(rpt schema)]
    E -->|CSV export or direct query| F[Power BI report]
    D --> G[Data quality checks]
```

**Star schema:** `dim_county` is the conformed dimension, joined by `fact_county_demographics`, `fact_hpsa_designation`, `fact_hospital_closure`, `fact_county_access` and `fact_block_group_access`, plus `dim_state`, `dim_year` and `dim_hospital`.

## SQL techniques shown

- Layered warehouse (staging, star schema, reporting views) with logged, transactional ETL steps (`etl.load_log`: start, end, rows, status, error)
- Data cleaning with `TRY_CAST` / `TRY_CONVERT`, sentinel handling, deduplication with `ROW_NUMBER`
- Pivoting a long-format source (RUCC) with conditional aggregation
- Fuzzy-safe county name matching with a reusable SQL function (macro in DuckDB, scalar function in T-SQL), a uniqueness-checked lookup view, and a nearest-centroid fallback
- Distance analysis: haversine great-circle distance and nearest-neighbour with `arg_min` (DuckDB), including about a billion block group to ER pairs in seconds by comparing unit vectors; `geography::STDistance`, spatial index and `CROSS APPLY TOP (1)` (SQL Server)
- Window functions: `PERCENT_RANK`, `NTILE`, `RANK`, running totals
- Composite index (Access Gap Score) built from percentile ranks
- Automated data quality checks with PASS / WARN / FAIL thresholds

The same logic is written twice: `sql/duckdb/` (runs in Colab) and `sql/` (T-SQL for SQL Server). The DuckDB build is the one used for the published numbers. The SQL Server version of the December 23 correction has not been run on a server yet.

## Interactive dashboard

A web dashboard built from the saved query results in [docs/results/](docs/results/) shows the headline numbers, a county map (miles to the nearest ER, or care-desert counties, with zoom to any state), ER distance by county type, a ranking of every state (with a lower-48 view), care-desert counties by state, the Texas top 15 and the data limitations. The map and state ranking use `county_access_profile.csv` and `state_summary.csv` from the pipeline export; county outlines come from the us-atlas package (Census 2017 boundaries), so Connecticut's planning regions, two newer Alaska census areas and Puerto Rico are counted in totals but not drawn. It runs in any browser, including Safari on an iPad: open the [live dashboard](https://saroj-s-wagh.github.io/Rural-Health-Access-Gaps-USA/), tap a bar or a county to see its details, and use the buttons above a chart to switch views. The page is plain HTML and JavaScript (D3) in [docs/](docs/), and it reads its numbers directly from the CSVs in `docs/results/`.



## Power BI report

Seven pages: National overview, Hospital closures, Provider shortages, Who is affected, Texas deep dive, County drillthrough, Methodology. Measures and layout: [powerbi/report_spec.md](powerbi/report_spec.md).

## How to run

### Option A: Google Colab + DuckDB (no install, works on an iPad)

1. In Colab run `scripts/download_data.py` and save the `data/staging/*.csv` files to Google Drive at `MyDrive/rural-health-data/staging/`. Fill in the Sheps Center closure list first (see [docs/data_sources.md](docs/data_sources.md)).
2. Open [`notebooks/colab_duckdb_pipeline_v10.ipynb`](notebooks/colab_duckdb_pipeline_v10.ipynb) in Colab (File > Upload notebook) and tap **Runtime > Run all**.
3. It loads the CSVs, builds the star schema, runs the logged ETL, the data quality checks and the findings queries, and writes to `MyDrive/rural-health-data/powerbi_export/`: 7 CSVs for Power BI, `qa/` results, and the `rural_health.duckdb` database.

Same thing on a laptop: `pip install -r scripts/requirements.txt`, then `python scripts/duckdb_pipeline.py` (writes to `output/`).
The notebook is generated from the repo by `python scripts/build_colab_notebook.py`, so it always matches `sql/duckdb/`.

### Option B: local SQL Server

Requirements: SQL Server 2019+ (Developer or Express edition), SSMS, Python 3.10+. Run `python scripts/download_data.py`, then in SSMS run `sql/00_create_database.sql`, switch to the `RuralHealthAccess` database, and run in order:

1. `sql/01_staging_tables.sql`
2. `sql/02_load_staging.sql` (SQLCMD mode, set `DataPath`)
3. `sql/03_star_schema.sql`
4. `sql/04_transform_load.sql`, then `EXEC etl.usp_run_all;`
5. `sql/05_analysis_views.sql`
6. `sql/06_data_quality_checks.sql`
7. `sql/07_findings_queries.sql`

An Azure SQL variant (`sql/00_create_schemas_azure.sql`, `notebooks/azure_sql_pipeline.ipynb`) is kept for reference.

### Power BI

Build the report in Power BI Desktop (Windows) from [powerbi/report_spec.md](powerbi/report_spec.md), using the exported CSVs (Option A) or the database (Option B), and save it as `powerbi/RuralHealthAccess.pbix`.

## Repository structure

```
rural-health-access-gaps/
├── data/
│   ├── raw/            downloads (git-ignored)
│   ├── staging/        clean CSVs loaded into the stg schema (git-ignored)
│   └── reference/      closure list, ER corrections, hospital coordinates
├── scripts/            download / extract, DuckDB pipeline runner, notebook builder
├── notebooks/          Colab notebook (DuckDB, main) and Azure SQL notebook (reference)
├── sql/
│   ├── duckdb/         01-06 DuckDB scripts (used by the notebook)
│   └── *.sql           00-07 T-SQL scripts for SQL Server / Azure SQL
├── powerbi/            .pbix and report spec
└── docs/               live dashboard (index.html, dashboard/), sources, methodology, findings, results
```

## Limitations

Distances are straight lines, so they understate drive time, most in very large areas such as Alaska. The 400,000 is an estimate: moving the cutoff by 2 miles either way gives about 330,000 to 540,000. ERs that share another hospital's license were fully checked only in North Carolina, so a few may still be missing elsewhere. Hospital closures are not loaded yet. HPSA flags mark a whole county even when a designation covers only part of it. The Access Gap Score is a transparent, equal-weight composite built for this project, not an official federal index. See [docs/methodology.md](docs/methodology.md).

## Author

**Saroj Wagh**, Business Intelligence Analyst (SQL Server, Power BI, healthcare claims and behavioral health reporting). [LinkedIn](#)

Data is public domain or used with attribution to the publishers above.
