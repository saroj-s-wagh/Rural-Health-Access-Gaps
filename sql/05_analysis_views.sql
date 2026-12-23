/* =====================================================================
   05_analysis_views.sql
   Reporting layer (schema rpt). Power BI imports ONLY these views.
   ===================================================================== */
-- Run while connected to the RuralHealthAccess database (SQL Server or Azure SQL).

/* ---------- One row per county with every access metric ---------- */
CREATE OR ALTER VIEW rpt.vw_county_access_profile
AS
WITH latest_acs AS (
    SELECT d.*, ROW_NUMBER() OVER (PARTITION BY d.county_fips ORDER BY d.acs_year DESC) AS rn
    FROM dw.fact_county_demographics d
), hpsa AS (
    SELECT county_fips,
           MAX(CASE WHEN discipline = 'Primary Care'  THEN hpsa_score END) AS pc_hpsa_max_score,
           MAX(CASE WHEN discipline = 'Mental Health' THEN hpsa_score END) AS mh_hpsa_max_score,
           SUM(CASE WHEN discipline = 'Primary Care'  THEN fte_short END)  AS pc_fte_short,
           SUM(CASE WHEN discipline = 'Mental Health' THEN fte_short END)  AS mh_fte_short
    FROM dw.fact_hpsa_designation
    WHERE is_geographic_or_population = 1
    GROUP BY county_fips
), closures AS (
    SELECT county_fips,
           COUNT(*)                                          AS closures_since_2005,
           SUM(CASE WHEN closure_year >= 2015 THEN 1 ELSE 0 END) AS closures_since_2015
    FROM dw.fact_hospital_closure
    WHERE county_fips IS NOT NULL
    GROUP BY county_fips
), bg AS (
    SELECT county_fips,
           CAST(ROUND(SUM(CASE WHEN nearest_ed_miles > 30 THEN est_population ELSE 0 END), 0) AS INT) AS pop_ed_over_30mi,
           CAST(SUM(est_population * nearest_ed_miles) / NULLIF(SUM(est_population), 0) AS DECIMAL(7,1)) AS avg_resident_ed_miles
    FROM dw.fact_block_group_access
    GROUP BY county_fips
)
SELECT c.county_fips, c.state_abbr, s.state_name, c.county_name,
       c.rucc_2023, c.rurality_group, c.is_rural, c.land_area_sqmi,
       c.centroid_lat, c.centroid_lon,
       d.acs_year, d.total_population,
       CAST(d.total_population / NULLIF(c.land_area_sqmi, 0) AS DECIMAL(10,1)) AS pop_per_sqmi,
       d.median_hh_income, d.pct_poverty, d.pct_uninsured, d.pct_age_65_plus, d.pct_hh_no_vehicle,
       a.hospitals_in_county, a.ed_hospitals_in_county,
       a.nearest_hospital_miles,
       a.nearest_ed_miles,            -- from the county center
       a.ed_hospitals_within_30mi,
       bg.pop_ed_over_30mi,           -- residents, counted by block group
       bg.avg_resident_ed_miles,      -- average over residents, by block group
       CAST(CASE WHEN h.pc_hpsa_max_score IS NOT NULL THEN 1 ELSE 0 END AS BIT) AS is_pc_hpsa,
       CAST(CASE WHEN h.mh_hpsa_max_score IS NOT NULL THEN 1 ELSE 0 END AS BIT) AS is_mh_hpsa,
       ISNULL(h.pc_hpsa_max_score, 0) AS pc_hpsa_score,
       ISNULL(h.mh_hpsa_max_score, 0) AS mh_hpsa_score,
       h.pc_fte_short, h.mh_fte_short,
       ISNULL(cl.closures_since_2005, 0) AS closures_since_2005,
       ISNULL(cl.closures_since_2015, 0) AS closures_since_2015,
       /* "Care desert" = rural + no ED within 30 miles of the county center + primary care HPSA.
          Definition is a project choice. Not every resident of such a county is 30 miles away: use pop_ed_over_30mi for people. */
       CAST(CASE WHEN c.is_rural = 1 AND a.nearest_ed_miles > 30 AND h.pc_hpsa_max_score IS NOT NULL
                 THEN 1 ELSE 0 END AS BIT) AS is_care_desert
FROM dw.dim_county c
JOIN dw.dim_state s            ON s.state_fips = c.state_fips
LEFT JOIN latest_acs d         ON d.county_fips = c.county_fips AND d.rn = 1
LEFT JOIN dw.fact_county_access a ON a.county_fips = c.county_fips
LEFT JOIN hpsa h               ON h.county_fips = c.county_fips
LEFT JOIN closures cl          ON cl.county_fips = c.county_fips
LEFT JOIN bg                    ON bg.county_fips = c.county_fips;
GO

/* ---------- Access Gap Score (0-100, higher = worse access) ----------
   Average of national percentile ranks across 8 indicators, equal weight.
   Weights are a documented, adjustable assumption (see docs/methodology.md). */
CREATE OR ALTER VIEW rpt.vw_county_access_score
AS
WITH r AS (
    SELECT p.*,
           PERCENT_RANK() OVER (ORDER BY p.nearest_ed_miles)          AS pr_ed_distance,
           PERCENT_RANK() OVER (ORDER BY p.nearest_hospital_miles)    AS pr_hosp_distance,
           PERCENT_RANK() OVER (ORDER BY p.pc_hpsa_score)             AS pr_pc_shortage,
           PERCENT_RANK() OVER (ORDER BY p.mh_hpsa_score)             AS pr_mh_shortage,
           PERCENT_RANK() OVER (ORDER BY p.closures_since_2005)       AS pr_closures,
           PERCENT_RANK() OVER (ORDER BY p.pct_uninsured)             AS pr_uninsured,
           PERCENT_RANK() OVER (ORDER BY p.pct_poverty)               AS pr_poverty,
           PERCENT_RANK() OVER (ORDER BY p.pct_hh_no_vehicle)         AS pr_no_vehicle
    FROM rpt.vw_county_access_profile p
    WHERE p.nearest_ed_miles IS NOT NULL AND p.total_population IS NOT NULL
)
SELECT r.county_fips, r.state_abbr, r.state_name, r.county_name, r.rurality_group, r.is_rural,
       r.total_population,
       CAST(100.0 * (r.pr_ed_distance + r.pr_hosp_distance + r.pr_pc_shortage + r.pr_mh_shortage
                   + r.pr_closures + r.pr_uninsured + r.pr_poverty + r.pr_no_vehicle) / 8 AS DECIMAL(5,1)) AS access_gap_score,
       CAST(100 * r.pr_ed_distance   AS DECIMAL(5,1)) AS ed_distance_pctile,
       CAST(100 * r.pr_pc_shortage   AS DECIMAL(5,1)) AS pc_shortage_pctile,
       CAST(100 * r.pr_mh_shortage   AS DECIMAL(5,1)) AS mh_shortage_pctile,
       CAST(100 * r.pr_closures      AS DECIMAL(5,1)) AS closures_pctile,
       CAST(100 * r.pr_uninsured     AS DECIMAL(5,1)) AS uninsured_pctile,
       CAST(100 * r.pr_poverty       AS DECIMAL(5,1)) AS poverty_pctile,
       CAST(100 * r.pr_no_vehicle    AS DECIMAL(5,1)) AS no_vehicle_pctile
FROM r;
GO

/* Adds tier + state rank on top of the score (window over the score itself). */
CREATE OR ALTER VIEW rpt.vw_county_access_tier
AS
SELECT s.*,
       CASE NTILE(5) OVER (ORDER BY s.access_gap_score DESC)
            WHEN 1 THEN '1 - Severe gap' WHEN 2 THEN '2 - High gap' WHEN 3 THEN '3 - Moderate gap'
            WHEN 4 THEN '4 - Low gap' ELSE '5 - Minimal gap' END              AS access_tier,
       RANK() OVER (PARTITION BY s.state_abbr ORDER BY s.access_gap_score DESC) AS rank_in_state
FROM rpt.vw_county_access_score s;
GO

/* ---------- State summary ---------- */
CREATE OR ALTER VIEW rpt.vw_state_summary
AS
SELECT p.state_abbr, p.state_name,
       COUNT(*)                                                   AS counties,
       SUM(CAST(p.is_rural AS INT))                               AS rural_counties,
       SUM(p.total_population)                                    AS population,
       SUM(CASE WHEN p.is_rural = 1 THEN p.total_population END)  AS rural_population,
       SUM(CASE WHEN p.is_rural = 1 THEN p.pop_ed_over_30mi END)  AS rural_pop_ed_over_30mi,
       CAST(100.0 * SUM(CASE WHEN p.is_rural = 1 THEN p.pop_ed_over_30mi END)
            / NULLIF(SUM(CASE WHEN p.is_rural = 1 THEN p.total_population END), 0) AS DECIMAL(5,1)) AS pct_rural_pop_ed_over_30mi,
       CAST(SUM(p.total_population * p.avg_resident_ed_miles) / NULLIF(SUM(p.total_population), 0) AS DECIMAL(6,1)) AS pop_weighted_ed_miles,
       SUM(CAST(p.is_pc_hpsa AS INT))                             AS pc_hpsa_counties,
       SUM(CAST(p.is_mh_hpsa AS INT))                             AS mh_hpsa_counties,
       SUM(p.closures_since_2005)                                 AS closures_since_2005,
       SUM(CAST(p.is_care_desert AS INT))                         AS care_desert_counties
FROM rpt.vw_county_access_profile p
GROUP BY p.state_abbr, p.state_name;
GO

/* ---------- Closure trend with running total ---------- */
CREATE OR ALTER VIEW rpt.vw_closure_trend
AS
WITH y AS (
    SELECT f.closure_year, f.state_abbr, f.closure_type,
           COALESCE(c.rurality_group, 'Unmatched county') AS rurality_group,
           COUNT(*) AS closures
    FROM dw.fact_hospital_closure f
    LEFT JOIN dw.dim_county c ON c.county_fips = f.county_fips
    GROUP BY f.closure_year, f.state_abbr, f.closure_type, COALESCE(c.rurality_group, 'Unmatched county')
)
SELECT y.*, d.period_label,
       SUM(y.closures) OVER (PARTITION BY y.state_abbr ORDER BY y.closure_year
                             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS state_running_total
FROM y
JOIN dw.dim_year d ON d.year_key = y.closure_year;
GO

/* ---------- Rural vs urban comparison (population-weighted) ---------- */
CREATE OR ALTER VIEW rpt.vw_rural_urban_comparison
AS
SELECT p.rurality_group,
       COUNT(*)                         AS counties,
       SUM(p.total_population)          AS population,
       CAST(SUM(p.total_population * p.avg_resident_ed_miles) / NULLIF(SUM(p.total_population), 0) AS DECIMAL(6,1)) AS pop_weighted_ed_miles,
       CAST(100.0 * SUM(CASE WHEN p.is_pc_hpsa = 1 THEN p.total_population END) / NULLIF(SUM(p.total_population), 0) AS DECIMAL(5,1)) AS pct_pop_in_pc_hpsa,
       CAST(100.0 * SUM(CASE WHEN p.is_mh_hpsa = 1 THEN p.total_population END) / NULLIF(SUM(p.total_population), 0) AS DECIMAL(5,1)) AS pct_pop_in_mh_hpsa,
       CAST(SUM(p.total_population * p.pct_uninsured) / NULLIF(SUM(p.total_population), 0) AS DECIMAL(5,1)) AS pct_uninsured,
       CAST(SUM(p.total_population * p.pct_age_65_plus) / NULLIF(SUM(p.total_population), 0) AS DECIMAL(5,1)) AS pct_age_65_plus,
       SUM(p.closures_since_2005)       AS closures_since_2005
FROM rpt.vw_county_access_profile p
GROUP BY p.rurality_group;
GO

/* ---------- Hospital points for the map ---------- */
CREATE OR ALTER VIEW rpt.vw_hospitals
AS
SELECT h.ccn, h.hospital_name, h.city, h.state_abbr, h.county_fips, c.county_name, c.rurality_group,
       h.hospital_type, h.ownership, h.has_emergency, h.is_critical_access, h.overall_rating,
       h.er_correction, h.location_source, h.lat, h.lon
FROM dw.dim_hospital h
LEFT JOIN dw.dim_county c ON c.county_fips = h.county_fips
WHERE h.counts_for_access = 1;
GO
