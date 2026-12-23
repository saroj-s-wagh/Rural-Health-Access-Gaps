/* =====================================================================
   03_transform_load.sql  (DuckDB)
   Cleans staging data and loads the star schema.
   Each block that starts with "-- @step <name>" is one ETL step. The notebook
   runs the steps in order, each in its own transaction, and logs start time,
   end time, row count and status in etl.load_log (the DuckDB stand-in for the
   T-SQL stored procedures and etl.usp_run_step).
   ===================================================================== */

-- @setup
/* Helper: normalise county names so different sources match.
   ' CITY' is kept on purpose: Virginia has both 'Richmond County' and
   'Richmond city', which are different counties. */
CREATE OR REPLACE MACRO etl.county_match_name(n) AS
    trim(regexp_replace(
        replace(
            replace(replace(
                replace(replace(replace(upper(trim(n)), '.', ''), '''', ''), '-', ' '),
                'SAINTE ', 'STE '), 'SAINT ', 'ST '),
            '  ', ' '),
        ' (CITY AND BOROUGH|PLANNING REGION|MUNICIPALITY|CENSUS AREA|BOROUGH|COUNTY|PARISH)$', ''));

/* Great-circle distance in miles (haversine, mean Earth radius 3958.8 mi). */
CREATE OR REPLACE MACRO etl.miles_between(lat1, lon1, lat2, lon2) AS
    2 * 3958.8 * asin(sqrt(
        pow(sin(radians(lat2 - lat1) / 2), 2)
      + cos(radians(lat1)) * cos(radians(lat2)) * pow(sin(radians(lon2 - lon1) / 2), 2)));

/* Left-pad a code with zeros, like T-SQL RIGHT('00000' + x, 5). */
CREATE OR REPLACE MACRO etl.zpad(x, n) AS right(repeat('0', n) || trim(x), n);

-- @step load_dim_state
INSERT INTO dw.dim_state (state_fips, state_abbr, state_name)
WITH g AS (   -- state FIPS and USPS code from the gazetteer
    SELECT DISTINCT left(etl.zpad(geoid, 5), 2) AS state_fips,
                    upper(trim(usps))           AS state_abbr
    FROM stg.county_gazetteer
), a AS (     -- state name from ACS 'Harris County, Texas'
    SELECT DISTINCT etl.zpad(state, 2) AS state_fips,
           trim(substr(name, strpos(name, ',') + 1)) AS state_name
    FROM stg.acs_county
    WHERE strpos(name, ',') > 0
)
SELECT g.state_fips, g.state_abbr, COALESCE(a.state_name, g.state_abbr)
FROM g LEFT JOIN a ON a.state_fips = g.state_fips;

-- @step load_dim_year
INSERT INTO dw.dim_year (year_key, decade, period_label)
SELECT yr,
       CAST(yr - yr % 10 AS VARCHAR) || 's',
       CAST(yr - yr % 5 AS VARCHAR) || '-' || CAST(yr - yr % 5 + 4 AS VARCHAR)
FROM (SELECT CAST(range AS SMALLINT) AS yr FROM range(2000, 2031));

-- @step load_dim_county
/* Gazetteer + RUCC. RUCC arrives in long format and is pivoted here. */
INSERT INTO dw.dim_county (county_fips, state_fips, state_abbr, county_name, county_match_name,
                           land_area_sqmi, centroid_lat, centroid_lon,
                           rucc_2023, rucc_description, is_rural, rurality_group)
WITH rucc AS (
    SELECT etl.zpad(fips, 5) AS county_fips,
           MAX(CASE WHEN attribute = 'RUCC_2023'   THEN TRY_CAST(trim(value) AS TINYINT) END) AS rucc_2023,
           MAX(CASE WHEN attribute = 'Description' THEN left(value, 200) END)                AS rucc_description
    FROM stg.rucc
    GROUP BY etl.zpad(fips, 5)
), g AS (
    SELECT etl.zpad(geoid, 5)                              AS county_fips,
           upper(trim(usps))                               AS state_abbr,
           trim(name)                                      AS county_name,
           TRY_CAST(trim(aland_sqmi) AS DECIMAL(12,3))     AS land_area_sqmi,
           TRY_CAST(trim(intptlat)   AS DECIMAL(9,6))      AS lat,
           TRY_CAST(trim(intptlong)  AS DECIMAL(9,6))      AS lon
    FROM stg.county_gazetteer
)
SELECT g.county_fips, left(g.county_fips, 2), g.state_abbr, g.county_name,
       etl.county_match_name(g.county_name),
       g.land_area_sqmi, g.lat, g.lon,
       r.rucc_2023, r.rucc_description,
       COALESCE(r.rucc_2023 >= 4, false),
       CASE WHEN r.rucc_2023 BETWEEN 1 AND 3 THEN 'Metro'
            WHEN r.rucc_2023 IN (4, 6, 8)    THEN 'Nonmetro, metro-adjacent'
            WHEN r.rucc_2023 IN (5, 7, 9)    THEN 'Nonmetro, remote'
            ELSE 'Unknown' END
FROM g
JOIN dw.dim_state s ON s.state_fips = left(g.county_fips, 2)
LEFT JOIN rucc r    ON r.county_fips = g.county_fips;

/* County names that are unique within their state (safe to match on). */
CREATE OR REPLACE VIEW etl.vw_county_name_lookup AS
SELECT state_abbr, county_match_name, MIN(county_fips) AS county_fips
FROM dw.dim_county
GROUP BY state_abbr, county_match_name
HAVING COUNT(*) = 1;

-- @step load_dim_hospital
/* Dedupe, correct the ER list, locate, match county by name, and fall back to the
   nearest county centroid in the same state when the name does not match
   (e.g. Connecticut planning regions).
   er_corrections: 'mark_er' = the CMS list says "no emergency services" but there is
   an ER; 'add_er' = an open ER that is not in the CMS list at all.
   Location: hospital_locations (mostly street address), else the ZIP centroid. */
INSERT INTO dw.dim_hospital (ccn, hospital_name, city, state_abbr, zip5, county_fips, county_match_method,
                             hospital_type, ownership, has_emergency, is_critical_access, counts_for_access,
                             overall_rating, er_correction, location_source, lat, lon)
WITH h AS (
    SELECT trim(ccn)                                   AS ccn,
           left(trim(hospital_name), 200)              AS hospital_name,
           left(trim(city), 100)                       AS city,
           upper(trim(state))                          AS state_abbr,
           etl.zpad(left(trim(zip), 5), 5)             AS zip5,
           etl.county_match_name(county_name)          AS county_match_name,
           trim(hospital_type)                         AS hospital_type,
           trim(ownership)                             AS ownership,
           upper(trim(emergency_services)) IN ('YES', 'Y', 'TRUE') AS has_emergency,
           TRY_CAST(trim(overall_rating) AS TINYINT)   AS overall_rating,   -- 'Not Available' -> NULL
           ROW_NUMBER() OVER (PARTITION BY trim(ccn) ORDER BY hospital_name) AS rn
    FROM stg.hospital_general
    WHERE NULLIF(trim(ccn), '') IS NOT NULL
    UNION ALL
    SELECT trim(ccn), left(trim(hospital_name), 200), left(trim(city), 100), upper(trim(state)),
           etl.zpad(left(trim(zip), 5), 5), etl.county_match_name(county_name),
           'Added ER (not in CMS list)', NULL, true, NULL, 1
    FROM stg.er_corrections
    WHERE action = 'add_er'
), fix AS (
    SELECT trim(ccn) AS ccn, action,
           TRY_CAST(lat AS DECIMAL(9,6)) AS lat, TRY_CAST(lon AS DECIMAL(9,6)) AS lon
    FROM stg.er_corrections
), loc AS (
    SELECT trim(ccn) AS ccn, location_source,
           TRY_CAST(lat AS DECIMAL(9,6)) AS lat, TRY_CAST(lon AS DECIMAL(9,6)) AS lon
    FROM stg.hospital_locations
), z AS (
    SELECT trim(geoid) AS zip5,
           TRY_CAST(trim(intptlat)  AS DECIMAL(9,6)) AS lat,
           TRY_CAST(trim(intptlong) AS DECIMAL(9,6)) AS lon
    FROM stg.zcta_gazetteer
), base AS (
    SELECT h.*, fix.action AS er_correction,
           COALESCE(fix.lat, loc.lat, z.lat) AS lat, COALESCE(fix.lon, loc.lon, z.lon) AS lon,
           CASE WHEN fix.lat IS NOT NULL THEN 'address'
                WHEN loc.lat IS NOT NULL THEN loc.location_source
                WHEN z.lat IS NOT NULL   THEN 'zip' END AS location_source,
           m.county_fips AS name_fips
    FROM h
    LEFT JOIN fix ON fix.ccn = h.ccn
    LEFT JOIN loc ON loc.ccn = h.ccn
    LEFT JOIN z ON z.zip5 = h.zip5
    LEFT JOIN etl.vw_county_name_lookup m
           ON m.state_abbr = h.state_abbr AND m.county_match_name = h.county_match_name
    WHERE h.rn = 1
), nearest AS (   -- only for hospitals whose county name did not match
    SELECT b.ccn,
           arg_min(c.county_fips, etl.miles_between(b.lat, b.lon, c.centroid_lat, c.centroid_lon)) AS near_fips
    FROM base b
    JOIN dw.dim_county c ON c.state_abbr = b.state_abbr AND c.centroid_lat IS NOT NULL
    WHERE b.name_fips IS NULL AND b.lat IS NOT NULL
    GROUP BY b.ccn
)
SELECT b.ccn, b.hospital_name, b.city, b.state_abbr, b.zip5,
       COALESCE(b.name_fips, n.near_fips),
       CASE WHEN b.name_fips IS NOT NULL THEN 'NAME'
            WHEN n.near_fips IS NOT NULL THEN 'NEAREST_CENTROID' END,
       b.hospital_type, b.ownership, b.has_emergency OR b.er_correction IS NOT NULL,
       b.hospital_type LIKE '%Critical Access%',
       b.hospital_type LIKE 'Acute Care Hospitals%'
           OR b.hospital_type LIKE '%Critical Access%'
           OR b.hospital_type LIKE '%Rural Emergency%'
           OR COALESCE(b.er_correction = 'add_er', false),
       b.overall_rating, b.er_correction, b.location_source, b.lat, b.lon
FROM base b
LEFT JOIN nearest n ON n.ccn = b.ccn;

-- @step load_fact_demographics
/* ACS 5-year. Census uses negative sentinels like -666666666 for missing values. */
INSERT INTO dw.fact_county_demographics (county_fips, acs_year, total_population, median_hh_income,
                                         pct_poverty, pct_uninsured, pct_age_65_plus, pct_hh_no_vehicle)
WITH v AS (
    SELECT etl.zpad(state, 2) || etl.zpad(county, 3)       AS county_fips,
           TRY_CAST(acs_year AS SMALLINT)                   AS acs_year,
           TRY_CAST(total_population AS INTEGER)            AS pop,
           TRY_CAST(median_hh_income AS INTEGER)            AS inc,
           TRY_CAST(poverty_universe AS INTEGER)            AS pov_univ,
           TRY_CAST(below_poverty AS INTEGER)               AS below_pov,
           TRY_CAST(insurance_universe AS INTEGER)          AS ins_univ,
           TRY_CAST(uninsured_under_19 AS INTEGER)          AS u1,
           TRY_CAST(uninsured_19_34 AS INTEGER)             AS u2,
           TRY_CAST(uninsured_35_64 AS INTEGER)             AS u3,
           TRY_CAST(uninsured_65_plus AS INTEGER)           AS u4,
           TRY_CAST(pop_65_plus AS INTEGER)                 AS p65,
           TRY_CAST(households AS INTEGER)                  AS hh,
           TRY_CAST(households_no_vehicle AS INTEGER)       AS hh_nv
    FROM stg.acs_county
)
SELECT v.county_fips, v.acs_year, v.pop,
       CASE WHEN v.inc >= 0 THEN v.inc END,
       CAST(ROUND(100.0 * v.below_pov / NULLIF(v.pov_univ, 0), 2) AS DECIMAL(5,2)),
       CAST(ROUND(100.0 * (v.u1 + v.u2 + v.u3 + v.u4) / NULLIF(v.ins_univ, 0), 2) AS DECIMAL(5,2)),
       CAST(ROUND(100.0 * v.p65 / NULLIF(v.ins_univ, 0), 2) AS DECIMAL(5,2)),
       CAST(ROUND(100.0 * v.hh_nv / NULLIF(v.hh, 0), 2) AS DECIMAL(5,2))
FROM v
WHERE v.county_fips IN (SELECT county_fips FROM dw.dim_county);

-- @step load_fact_hpsa
/* Primary care + mental health HPSAs. 'Designated' and 'Proposed For Withdrawal'
   are both still active designations. */
INSERT INTO dw.fact_hpsa_designation (hpsa_id, county_fips, discipline, designation_type, is_geographic_or_population,
                                      hpsa_status, hpsa_score, designation_date, designation_year,
                                      fte_short, designation_population, rural_status)
WITH src AS (
    SELECT left(trim(hpsa_id), 20)                                AS hpsa_id,
           etl.zpad(county_fips, 5)                               AS county_fips,
           CASE WHEN discipline LIKE '%Primary%' THEN 'Primary Care'
                WHEN discipline LIKE '%Mental%'  THEN 'Mental Health'
                WHEN discipline LIKE '%Dental%'  THEN 'Dental'
                ELSE left(trim(discipline), 20) END               AS discipline,
           left(trim(designation_type), 120)                      AS designation_type,
           left(trim(hpsa_status), 40)                            AS hpsa_status,
           TRY_CAST(TRY_CAST(trim(hpsa_score) AS DECIMAL(5,1)) AS TINYINT) AS hpsa_score,
           CAST(COALESCE(try_strptime(trim(designation_date), '%m/%d/%Y'),            -- MM/DD/YYYY
                         try_strptime(left(trim(designation_date), 10), '%Y-%m-%d'))  -- YYYY-MM-DD
                AS DATE)                                          AS designation_date,
           TRY_CAST(trim(fte_short) AS DECIMAL(9,2))              AS fte_short,
           TRY_CAST(TRY_CAST(trim(designation_population) AS DECIMAL(18,2)) AS INTEGER) AS designation_population,
           left(trim(rural_status), 40)                           AS rural_status
    FROM stg.hpsa
), d AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY hpsa_id, county_fips, discipline
                                 ORDER BY designation_date DESC NULLS LAST) AS rn
    FROM src
)
SELECT d.hpsa_id, d.county_fips, d.discipline, d.designation_type,
       COALESCE(d.designation_type LIKE '%Geographic%' OR d.designation_type LIKE '%Population%', false),
       d.hpsa_status, d.hpsa_score, d.designation_date, year(d.designation_date),
       d.fte_short, d.designation_population, d.rural_status
FROM d
JOIN dw.dim_county c ON c.county_fips = d.county_fips
WHERE d.rn = 1
  AND d.hpsa_status IN ('Designated', 'Proposed For Withdrawal');

-- @step load_fact_closures
/* UNC Sheps Center list (typed into data/reference by hand). */
INSERT INTO dw.fact_hospital_closure (hospital_name, city, state_abbr, county_fips, closure_year, closure_type)
SELECT left(trim(c.hospital_name), 200),
       left(trim(c.city), 100),
       upper(trim(c.state)),
       m.county_fips,
       TRY_CAST(trim(c.closure_year) AS SMALLINT),
       CASE WHEN lower(c.closure_type) LIKE '%convert%' THEN 'Converted' ELSE 'Complete' END
FROM stg.closures c
LEFT JOIN etl.vw_county_name_lookup m
       ON m.state_abbr = upper(trim(c.state))
      AND m.county_match_name = etl.county_match_name(c.county_name)
WHERE TRY_CAST(trim(c.closure_year) AS SMALLINT) IN (SELECT year_key FROM dw.dim_year);

-- @step build_county_access
/* Straight-line distance from each county centroid to every hospital that counts
   for access (~3,200 counties x ~5,000 hospitals: a few seconds in DuckDB).
   Nearest hospital may be across a state line, on purpose. */
INSERT INTO dw.fact_county_access (county_fips, snapshot_date, hospitals_in_county, ed_hospitals_in_county,
                                   nearest_hospital_ccn, nearest_hospital_miles,
                                   nearest_ed_ccn, nearest_ed_miles, ed_hospitals_within_30mi)
WITH d AS (
    SELECT c.county_fips, h.ccn, h.has_emergency,
           etl.miles_between(c.centroid_lat, c.centroid_lon, h.lat, h.lon) AS miles
    FROM dw.dim_county c
    CROSS JOIN dw.dim_hospital h
    WHERE c.centroid_lat IS NOT NULL AND h.lat IS NOT NULL AND h.counts_for_access
), nearest AS (
    SELECT county_fips,
           arg_min(ccn, miles)                                     AS nearest_hospital_ccn,
           min(miles)                                              AS nearest_hospital_miles,
           arg_min(ccn, miles) FILTER (WHERE has_emergency)        AS nearest_ed_ccn,
           min(miles)          FILTER (WHERE has_emergency)        AS nearest_ed_miles,
           count(*)            FILTER (WHERE has_emergency AND miles <= 30) AS ed_within_30
    FROM d
    GROUP BY county_fips
), cnt AS (
    SELECT county_fips, COUNT(*) AS hospitals, COUNT(*) FILTER (WHERE has_emergency) AS ed_hospitals
    FROM dw.dim_hospital
    WHERE counts_for_access AND county_fips IS NOT NULL
    GROUP BY county_fips
)
SELECT c.county_fips, current_date,
       COALESCE(cnt.hospitals, 0), COALESCE(cnt.ed_hospitals, 0),
       n.nearest_hospital_ccn, CAST(n.nearest_hospital_miles AS DECIMAL(7,1)),
       n.nearest_ed_ccn,       CAST(n.nearest_ed_miles AS DECIMAL(7,1)),
       COALESCE(n.ed_within_30, 0)
FROM dw.dim_county c
LEFT JOIN cnt     ON cnt.county_fips = c.county_fips
LEFT JOIN nearest n ON n.county_fips = c.county_fips
WHERE c.centroid_lat IS NOT NULL;

-- @step build_block_group_access
/* Straight-line distance from every block group's center of population to its nearest ED.
   Points become unit vectors, so the nearest one is the largest dot product: about a
   billion pairs in seconds. 1.0 - dot loses precision at short range, so the distance
   to the winner is then recomputed with etl.miles_between.
   Connecticut block groups use the old counties, so they go to the nearest planning region.
   2020 populations are scaled so each county adds up to its ACS total. */
INSERT INTO dw.fact_block_group_access (bg_id, county_fips, population_2020, est_population,
                                        nearest_ed_ccn, nearest_ed_miles)
WITH b AS (
    SELECT etl.zpad(statefp, 2) || etl.zpad(countyfp, 3) || etl.zpad(tractce, 6) || trim(blkgrpce) AS bg_id,
           etl.zpad(statefp, 2)                                  AS state_fips,
           etl.zpad(statefp, 2) || etl.zpad(countyfp, 3)         AS raw_fips,
           CAST(population AS INTEGER)                           AS pop,
           CAST(latitude AS DOUBLE)                              AS lat,
           CAST(longitude AS DOUBLE)                             AS lon
    FROM stg.block_group
), unmatched AS (
    SELECT b.bg_id, arg_min(c.county_fips, etl.miles_between(b.lat, b.lon, c.centroid_lat, c.centroid_lon)) AS county_fips
    FROM b JOIN dw.dim_county c ON c.state_fips = b.state_fips
    WHERE NOT EXISTS (SELECT 1 FROM dw.dim_county x WHERE x.county_fips = b.raw_fips)
    GROUP BY b.bg_id
), bg AS (
    SELECT b.bg_id, COALESCE(u.county_fips, b.raw_fips) AS county_fips, b.pop, b.lat, b.lon,
           cos(radians(b.lat)) * cos(radians(b.lon)) AS x, cos(radians(b.lat)) * sin(radians(b.lon)) AS y, sin(radians(b.lat)) AS z
    FROM b LEFT JOIN unmatched u ON u.bg_id = b.bg_id
), ed AS (
    SELECT ccn, lat, lon,
           cos(radians(lat)) * cos(radians(lon)) AS x, cos(radians(lat)) * sin(radians(lon)) AS y, sin(radians(lat)) AS z
    FROM dw.dim_hospital
    WHERE counts_for_access AND has_emergency AND lat IS NOT NULL
), nearest AS (
    SELECT bg.bg_id, arg_max(ed.ccn, bg.x * ed.x + bg.y * ed.y + bg.z * ed.z) AS ccn
    FROM bg CROSS JOIN ed
    GROUP BY bg.bg_id
), acs AS (
    SELECT county_fips, arg_max(total_population, acs_year) AS total_population
    FROM dw.fact_county_demographics
    GROUP BY county_fips
)
SELECT bg.bg_id, bg.county_fips, bg.pop,
       CAST(bg.pop AS DOUBLE) * acs.total_population / NULLIF(SUM(bg.pop) OVER (PARTITION BY bg.county_fips), 0),
       n.ccn, etl.miles_between(bg.lat, bg.lon, ed.lat, ed.lon)
FROM bg
JOIN nearest n ON n.bg_id = bg.bg_id
JOIN ed        ON ed.ccn = n.ccn
LEFT JOIN acs  ON acs.county_fips = bg.county_fips;
