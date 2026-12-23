/* =====================================================================
   06_findings_queries.sql  (DuckDB)
   The queries behind each finding in docs/findings.md.
   Change the deep dive state on the next line to re-run for another state.
   ===================================================================== */
SET VARIABLE deep_dive_state = 'TX';

-- Q1. How does access differ between metro, metro-adjacent and remote rural counties?
SELECT * FROM rpt.vw_rural_urban_comparison ORDER BY pop_weighted_ed_miles DESC;

-- Q2. How many rural residents live more than 30 miles from an emergency department?
SELECT SUM(rural_pop_ed_over_30mi) AS rural_residents_ed_over_30mi,
       CAST(100.0 * SUM(rural_pop_ed_over_30mi) / NULLIF(SUM(rural_population), 0) AS DECIMAL(5,1)) AS pct_of_rural_pop
FROM rpt.vw_state_summary;

-- Q3. Top 10 states by share of rural residents far from an ED
SELECT state_name, rural_population, rural_pop_ed_over_30mi, pct_rural_pop_ed_over_30mi, closures_since_2005
FROM rpt.vw_state_summary
WHERE rural_population > 0
ORDER BY pct_rural_pop_ed_over_30mi DESC NULLS LAST
LIMIT 10;

-- Q4. Closure trend by 5-year period: is the pace speeding up or slowing down?
SELECT period_label, SUM(closures) AS closures,
       SUM(SUM(closures)) OVER (ORDER BY period_label) AS cumulative
FROM rpt.vw_closure_trend
GROUP BY period_label
ORDER BY period_label;

-- Q5. Care deserts: rural counties with no ED within 30 miles AND a primary care HPSA
SELECT state_abbr, COUNT(*) AS care_desert_counties, SUM(total_population) AS people_affected
FROM rpt.vw_county_access_profile
WHERE is_care_desert
GROUP BY state_abbr
ORDER BY people_affected DESC;

-- Q6. Do care deserts also carry higher social risk? (desert vs other rural counties)
SELECT CASE WHEN is_care_desert THEN 'Care desert' ELSE 'Other rural' END AS group_name,
       COUNT(*) AS counties,
       ROUND(AVG(pct_uninsured), 2)    AS avg_pct_uninsured,
       ROUND(AVG(pct_poverty), 2)      AS avg_pct_poverty,
       ROUND(AVG(pct_age_65_plus), 2)  AS avg_pct_65_plus,
       ROUND(AVG(median_hh_income), 0) AS avg_median_income
FROM rpt.vw_county_access_profile
WHERE is_rural
GROUP BY 1;

-- Q7. Mental health shortage overlap: share of counties that are BOTH PC and MH HPSAs
SELECT rurality_group,
       CAST(100.0 * AVG(CASE WHEN is_pc_hpsa AND is_mh_hpsa THEN 1.0 ELSE 0 END) AS DECIMAL(5,1)) AS pct_counties_dual_shortage
FROM rpt.vw_county_access_profile
GROUP BY rurality_group
ORDER BY rurality_group;

-- Q8. Deep dive: 15 worst counties in the selected state
SELECT county_name, rurality_group, total_population, access_gap_score, access_tier, rank_in_state
FROM rpt.vw_county_access_tier
WHERE state_abbr = getvariable('deep_dive_state')
ORDER BY access_gap_score DESC
LIMIT 15;

-- Q9. Deep dive: closures in the selected state with the nearest remaining ED today
SELECT f.closure_year, f.hospital_name, f.city, c.county_name, f.closure_type, a.nearest_ed_miles
FROM dw.fact_hospital_closure f
LEFT JOIN dw.dim_county c         ON c.county_fips = f.county_fips
LEFT JOIN dw.fact_county_access a ON a.county_fips = f.county_fips
WHERE f.state_abbr = getvariable('deep_dive_state')
ORDER BY f.closure_year DESC;
