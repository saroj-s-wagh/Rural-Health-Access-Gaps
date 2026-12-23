/* =====================================================================
   07_findings_queries.sql
   The queries behind each finding in docs/findings.md.
   Deep dive state is a variable: change @deep_dive_state to re-run for another state.
   ===================================================================== */
-- Run while connected to the RuralHealthAccess database (SQL Server or Azure SQL).
DECLARE @deep_dive_state CHAR(2) = 'TX';

-- Q1. How does access differ between metro, metro-adjacent and remote rural counties?
SELECT * FROM rpt.vw_rural_urban_comparison ORDER BY pop_weighted_ed_miles DESC;

-- Q2. How many rural residents live more than 30 miles from an emergency department? (counted by block group)
SELECT SUM(rural_pop_ed_over_30mi) AS rural_residents_ed_over_30mi,
       CAST(100.0 * SUM(rural_pop_ed_over_30mi) / NULLIF(SUM(rural_population), 0) AS DECIMAL(5,1)) AS pct_of_rural_pop
FROM rpt.vw_state_summary;

-- Q3. Top 10 states by share of rural residents far from an ED
SELECT TOP (10) state_name, rural_population, rural_pop_ed_over_30mi, pct_rural_pop_ed_over_30mi, closures_since_2005
FROM rpt.vw_state_summary
WHERE rural_population > 0
ORDER BY pct_rural_pop_ed_over_30mi DESC;

-- Q4. Closure trend by 5-year period: is the pace speeding up or slowing down?
SELECT period_label, SUM(closures) AS closures,
       SUM(SUM(closures)) OVER (ORDER BY period_label) AS cumulative
FROM rpt.vw_closure_trend
GROUP BY period_label
ORDER BY period_label;

-- Q5. Care deserts: rural counties with no ED within 30 miles of the center AND a primary care HPSA
-- county_population counts everyone in those counties; people_over_30mi only those who live that far out
SELECT state_abbr, COUNT(*) AS care_desert_counties, SUM(total_population) AS county_population,
       SUM(pop_ed_over_30mi) AS people_over_30mi
FROM rpt.vw_county_access_profile
WHERE is_care_desert = 1
GROUP BY state_abbr
ORDER BY county_population DESC;

-- Q6. Do care deserts also carry higher social risk? (desert vs other rural counties)
SELECT CASE WHEN is_care_desert = 1 THEN 'Care desert' ELSE 'Other rural' END AS group_name,
       COUNT(*) AS counties,
       AVG(pct_uninsured) AS avg_pct_uninsured, AVG(pct_poverty) AS avg_pct_poverty,
       AVG(pct_age_65_plus) AS avg_pct_65_plus, AVG(median_hh_income) AS avg_median_income
FROM rpt.vw_county_access_profile
WHERE is_rural = 1
GROUP BY CASE WHEN is_care_desert = 1 THEN 'Care desert' ELSE 'Other rural' END;

-- Q7. Mental health shortage overlap: share of rural counties that are BOTH PC and MH HPSAs
SELECT rurality_group,
       CAST(100.0 * AVG(CASE WHEN is_pc_hpsa = 1 AND is_mh_hpsa = 1 THEN 1.0 ELSE 0 END) AS DECIMAL(5,1)) AS pct_counties_dual_shortage
FROM rpt.vw_county_access_profile
GROUP BY rurality_group;

-- Q8. Deep dive: 15 worst counties in the selected state
SELECT TOP (15) county_name, rurality_group, total_population, access_gap_score, access_tier, rank_in_state
FROM rpt.vw_county_access_tier
WHERE state_abbr = @deep_dive_state
ORDER BY access_gap_score DESC;

-- Q9. Deep dive: closures in the selected state with the nearest remaining ED today
SELECT f.closure_year, f.hospital_name, f.city, c.county_name, f.closure_type, a.nearest_ed_miles
FROM dw.fact_hospital_closure f
LEFT JOIN dw.dim_county c        ON c.county_fips = f.county_fips
LEFT JOIN dw.fact_county_access a ON a.county_fips = f.county_fips
WHERE f.state_abbr = @deep_dive_state
ORDER BY f.closure_year DESC;

-- Q10. How sensitive is the Q2 count to the 30-mile cutoff?
SELECT m.miles_cutoff,
       CAST(ROUND(SUM(CASE WHEN b.nearest_ed_miles > m.miles_cutoff THEN b.est_population END), 0) AS INT) AS rural_residents_beyond
FROM dw.fact_block_group_access b
JOIN dw.dim_county c ON c.county_fips = b.county_fips AND c.is_rural = 1
CROSS JOIN (VALUES (25), (28), (30), (32), (35)) AS m(miles_cutoff)
GROUP BY m.miles_cutoff
ORDER BY m.miles_cutoff;

-- Q11. Do the Q6 gaps hold when counties are weighted by population?
SELECT CASE WHEN is_care_desert = 1 THEN 'Care desert' ELSE 'Other rural' END AS group_name,
       CAST(SUM(total_population * pct_uninsured)   / SUM(total_population) AS DECIMAL(5,2)) AS pct_uninsured,
       CAST(SUM(total_population * pct_age_65_plus) / SUM(total_population) AS DECIMAL(5,2)) AS pct_65_plus
FROM rpt.vw_county_access_profile
WHERE is_rural = 1
GROUP BY CASE WHEN is_care_desert = 1 THEN 'Care desert' ELSE 'Other rural' END;
GO
