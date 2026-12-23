# Power BI report spec: Rural Healthcare Access Gaps

The `.pbix` is built by hand in Power BI Desktop from this spec. Save it as `powerbi/RuralHealthAccess.pbix` and export screenshots to `docs/images/`.

## 1. Data model

Connect one of two ways:

- **CSV (Colab + DuckDB build):** Get data > Text/CSV, and load the 7 files from `MyDrive/rural-health-data/powerbi_export/` (file name in brackets below). Set `county_fips` and `ccn` to Text so leading zeros stay.
- **SQL Server > Import**, database `RuralHealthAccess`. Import only the `rpt` views plus `dw.dim_year`.

| Table in model | Source | Role |
|---|---|---|
| County | `rpt.vw_county_access_profile` (`county_access_profile.csv`) | Main county table (one row per county) |
| County Score | `rpt.vw_county_access_tier` (`county_access_tier.csv`) | Score, tier, rank (1:1 with County) |
| State | `rpt.vw_state_summary` (`state_summary.csv`) | State-level totals |
| Closures | `rpt.vw_closure_trend` (`closure_trend.csv`) | Closure counts by year, state, rurality |
| Hospitals | `rpt.vw_hospitals` (`hospitals.csv`) | Hospital points for the map |
| Year | `dw.dim_year` (`dim_year.csv`) | Year slicer and trend axis |
| Rural Urban | `rpt.vw_rural_urban_comparison` (`rural_urban_comparison.csv`) | Small comparison table |

Relationships (single direction, one to many):

- `State[state_abbr]` → `County[state_abbr]`, `Closures[state_abbr]`, `Hospitals[state_abbr]`
- `County[county_fips]` → `County Score[county_fips]` (1:1, both directions)
- `County[county_fips]` → `Hospitals[county_fips]`
- `Year[year_key]` → `Closures[closure_year]`

Data categories: `County[county_fips]` = County, `County[centroid_lat/lon]` = Latitude/Longitude, `Hospitals[lat/lon]` = Latitude/Longitude, `State[state_name]` = State or Province.

## 2. DAX measures (table `_Measures`)

```DAX
-- Population and counts
Total Population = SUM ( County[total_population] )
Rural Population = CALCULATE ( [Total Population], County[is_rural] = TRUE () )
Counties = COUNTROWS ( County )
Rural Counties = CALCULATE ( [Counties], County[is_rural] = TRUE () )

-- Emergency department distance
Rural Pop ED > 30 mi =
    CALCULATE ( SUM ( County[pop_ed_over_30mi] ), County[is_rural] = TRUE () )  -- counted by block group, not whole counties

% Rural Pop ED > 30 mi = DIVIDE ( [Rural Pop ED > 30 mi], [Rural Population] )

Pop-Weighted ED Miles =
    DIVIDE (
        SUMX ( County, County[total_population] * County[avg_resident_ed_miles] ),
        [Total Population]
    )

-- Shortage areas
% Pop in PC HPSA =
    DIVIDE ( CALCULATE ( [Total Population], County[is_pc_hpsa] = TRUE () ), [Total Population] )

% Pop in MH HPSA =
    DIVIDE ( CALCULATE ( [Total Population], County[is_mh_hpsa] = TRUE () ), [Total Population] )

-- Closures
Closures = SUM ( Closures[closures] )
Closures Since 2015 = CALCULATE ( [Closures], Year[year_key] >= 2015 )
Cumulative Closures =
    CALCULATE ( [Closures], FILTER ( ALL ( Year[year_key] ), Year[year_key] <= MAX ( Year[year_key] ) ) )
Closures YoY Change =
    VAR yr = MAX ( Year[year_key] )
    VAR cur = [Closures]
    VAR prev = CALCULATE ( [Closures], Year[year_key] = yr - 1 )
    RETURN cur - prev

-- Access Gap Score
Avg Access Gap Score =
    DIVIDE (
        SUMX ( 'County Score', 'County Score'[access_gap_score] * 'County Score'[total_population] ),
        SUM ( 'County Score'[total_population] )
    )  -- population weighted

Care Desert Counties = CALCULATE ( [Counties], County[is_care_desert] = TRUE () )
Population of Care Desert Counties = CALCULATE ( [Total Population], County[is_care_desert] = TRUE () )

State Rank (Gap Score) =
    IF ( HASONEVALUE ( State[state_abbr] ),
         RANKX ( ALL ( State ), [Avg Access Gap Score], , DESC ) )

-- Rural vs metro gap (used on the overview card)
Rural vs Metro ED Gap (mi) =
    CALCULATE ( [Pop-Weighted ED Miles], County[is_rural] = TRUE () )
  - CALCULATE ( [Pop-Weighted ED Miles], County[is_rural] = FALSE () )

-- Dynamic titles
Selected State = SELECTEDVALUE ( State[state_name], "United States" )
Page Title = "Rural healthcare access: " & [Selected State]
```

Format percentage measures as `0.0%` and miles as `0.0`.

**Field parameter** `Map Metric` (Modeling > New parameter > Fields) with: Access Gap Score, Nearest ED miles, PC HPSA score, MH HPSA score, % uninsured, % 65+. The county map colors by the selected metric.

## 3. Pages

| # | Page | Visuals | Question it answers |
|---|---|---|---|
| 1 | **National overview** | KPI cards: Rural Population, % Rural Pop ED > 30 mi, Care Desert Counties, Closures Since 2005, Rural vs Metro ED Gap. Filled county map colored by `Map Metric`. Bar chart: `Rural Urban` table, pop-weighted ED miles by rurality group. | Where are the gaps and how big are they? |
| 2 | **Hospital closures** | Column chart: Closures by year (stacked by closure_type) with Cumulative Closures line. Bar: top 15 states by Closures. Matrix: state x 5-year period. | Is the pace of closures changing, and where? |
| 3 | **Provider shortages** | Cards: % Pop in PC HPSA, % Pop in MH HPSA. Clustered bar: PC vs MH HPSA share by rurality group. Scatter: county pc_hpsa_score vs nearest_ed_miles, size = population, color = rurality. | Do provider shortages stack on top of distance? |
| 4 | **Who is affected** | Table: care desert vs other rural (uninsured, poverty, 65+, no vehicle). Decomposition tree on Population of Care Desert Counties by state > rurality > tier. | Which populations carry the burden? |
| 5 | **State deep dive: Texas** | Page filter `state_abbr = "TX"`. Title uses [Page Title]. County map + hospital points (ED = red, CAH = orange). Top 15 counties table from `County Score`. Closures list with nearest ED today. | A concrete story at county level. |
| 6 | **County detail (drillthrough)** | Drillthrough on `county_fips`. Cards for every metric, percentile bars for the 8 score components vs national median. | Why is this county scored this way? |
| 7 | **Methodology** | Text boxes: sources, score definition, care desert definition, limitations, refresh date. | Can I trust this? |

Slicers (synced on pages 1 to 4): State, Rurality group, Access tier.

## 4. Design

- Theme: neutral background, one sequential color ramp for the gap score (light = good, dark = worse access); red only for EDs and alerts.
- Every page title states the finding, not just the topic (for example "1 in X rural residents lives 30+ miles from an ED").
- Tooltips: county tooltip page showing population, ED miles, HPSA scores, closures.
- Accessibility: alt text on every visual, colorblind-safe palette, no meaning by color alone.
