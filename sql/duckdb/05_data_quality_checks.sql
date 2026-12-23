/* =====================================================================
   05_data_quality_checks.sql  (DuckDB)
   Run after the ETL. Each check returns one row:
   check_name | failed_rows | threshold | status (PASS / WARN / FAIL)
   ===================================================================== */
-- Data quality summary
WITH checks AS (
    SELECT 'Counties loaded (expect ~3,140+ incl. PR)' AS check_name,
           CASE WHEN COUNT(*) < 3100 THEN 1 ELSE 0 END AS failed_rows, 0 AS threshold
    FROM dw.dim_county
    UNION ALL
    SELECT 'Counties without RUCC code', COUNT(*), 80          -- PR / new CT regions may lack codes
    FROM dw.dim_county WHERE rucc_2023 IS NULL
    UNION ALL
    SELECT 'Counties without centroid', COUNT(*), 0
    FROM dw.dim_county WHERE centroid_lat IS NULL OR centroid_lon IS NULL
    UNION ALL
    SELECT 'Counties without ACS demographics', COUNT(*), 5
    FROM dw.dim_county c WHERE NOT EXISTS (SELECT 1 FROM dw.fact_county_demographics d WHERE d.county_fips = c.county_fips)
    UNION ALL
    SELECT 'Hospitals without coordinates', COUNT(*), 50
    FROM dw.dim_hospital WHERE lat IS NULL
    UNION ALL
    SELECT 'ERs without coordinates', COUNT(*), 5
    FROM dw.dim_hospital WHERE has_emergency AND counts_for_access AND lat IS NULL
    UNION ALL
    SELECT 'ER corrections not applied', COUNT(*), 0
    FROM stg.er_corrections e WHERE NOT EXISTS (SELECT 1 FROM dw.dim_hospital h WHERE h.ccn = e.ccn AND h.has_emergency)
    UNION ALL
    SELECT 'Rural counties without block groups', COUNT(*), 0
    FROM dw.dim_county c WHERE c.is_rural AND NOT EXISTS (SELECT 1 FROM dw.fact_block_group_access b WHERE b.county_fips = c.county_fips)
    UNION ALL
    SELECT 'Hospitals without county', COUNT(*), 10
    FROM dw.dim_hospital WHERE county_fips IS NULL
    UNION ALL
    SELECT 'Hospitals matched by nearest centroid (review)', COUNT(*), 150
    FROM dw.dim_hospital WHERE county_match_method = 'NEAREST_CENTROID'
    UNION ALL
    SELECT 'Hospital ZIP outside its own state (bad ZIP?)', COUNT(*), 10
    FROM dw.dim_hospital h JOIN dw.dim_county c ON c.county_fips = h.county_fips
    WHERE h.state_abbr <> c.state_abbr
    UNION ALL
    SELECT 'Closures without county match', COUNT(*), 0
    FROM dw.fact_hospital_closure WHERE county_fips IS NULL
    UNION ALL
    SELECT 'Closures loaded (0 = closure list still empty)', CASE WHEN COUNT(*) = 0 THEN 1 ELSE 0 END, 0
    FROM dw.fact_hospital_closure
    UNION ALL
    SELECT 'HPSA scores outside 0-26', COUNT(*), 0
    FROM dw.fact_hpsa_designation WHERE hpsa_score NOT BETWEEN 0 AND 26
    UNION ALL
    SELECT 'HPSA rows without designation date', COUNT(*), 0
    FROM dw.fact_hpsa_designation WHERE designation_date IS NULL
    UNION ALL
    SELECT 'Nearest ED over 150 miles (outlier review)', COUNT(*), 30   -- AK, HI, territories expected
    FROM dw.fact_county_access WHERE nearest_ed_miles > 150
    UNION ALL
    SELECT 'Percent fields outside 0-100', COUNT(*), 0
    FROM dw.fact_county_demographics
    WHERE pct_poverty NOT BETWEEN 0 AND 100 OR pct_uninsured NOT BETWEEN 0 AND 100
       OR pct_age_65_plus NOT BETWEEN 0 AND 100 OR pct_hh_no_vehicle NOT BETWEEN 0 AND 100
)
SELECT check_name, failed_rows, threshold,
       CASE WHEN failed_rows = 0 THEN 'PASS'
            WHEN failed_rows <= threshold THEN 'WARN'
            ELSE 'FAIL' END AS status
FROM checks
ORDER BY CASE WHEN failed_rows > threshold THEN 0 WHEN failed_rows > 0 THEN 1 ELSE 2 END, check_name;

-- Detail: closures and hospitals that did not match a county by name (fix the source or extend etl.county_match_name)
SELECT 'closure' AS record_type, hospital_name, city, state_abbr FROM dw.fact_hospital_closure WHERE county_fips IS NULL
UNION ALL
SELECT 'hospital', hospital_name, city, state_abbr FROM dw.dim_hospital WHERE county_match_method = 'NEAREST_CENTROID'
ORDER BY state_abbr, record_type;
