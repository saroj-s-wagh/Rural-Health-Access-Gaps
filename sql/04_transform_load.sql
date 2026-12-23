/* =====================================================================
   04_transform_load.sql
   Stored procedures that clean staging data and load the star schema.
   Run once to create the procedures, then:   EXEC etl.usp_run_all;
   Every step is logged in etl.load_log and runs in its own transaction.
   ===================================================================== */
-- Run while connected to the RuralHealthAccess database (SQL Server or Azure SQL).

/* ---------- Helper: normalise county names so different sources match ---------- */
CREATE OR ALTER FUNCTION etl.fn_county_match_name (@name NVARCHAR(200))
RETURNS VARCHAR(100)
WITH SCHEMABINDING
AS
BEGIN
    DECLARE @n VARCHAR(200) = UPPER(LTRIM(RTRIM(@name)));
    SET @n = REPLACE(REPLACE(REPLACE(@n, '.', ''), '''', ''), '-', ' ');
    SET @n = REPLACE(REPLACE(@n, 'SAINTE ', 'STE '), 'SAINT ', 'ST ');
    SET @n = REPLACE(@n, '  ', ' ');
    -- Strip suffixes. ' CITY' is kept on purpose: Virginia has both
    -- 'Richmond County' and 'Richmond city', which are different counties.
    SET @n = CASE
        WHEN @n LIKE '% CITY AND BOROUGH' THEN LEFT(@n, LEN(@n) - 17)
        WHEN @n LIKE '% PLANNING REGION'  THEN LEFT(@n, LEN(@n) - 16)
        WHEN @n LIKE '% MUNICIPALITY'     THEN LEFT(@n, LEN(@n) - 13)
        WHEN @n LIKE '% CENSUS AREA'      THEN LEFT(@n, LEN(@n) - 12)
        WHEN @n LIKE '% BOROUGH'          THEN LEFT(@n, LEN(@n) - 8)
        WHEN @n LIKE '% COUNTY'           THEN LEFT(@n, LEN(@n) - 7)
        WHEN @n LIKE '% PARISH'           THEN LEFT(@n, LEN(@n) - 7)
        ELSE @n END;
    RETURN LTRIM(RTRIM(@n));
END;
GO

/* County names that are unique within their state (safe to match on). */
CREATE OR ALTER VIEW etl.vw_county_name_lookup
AS
SELECT state_abbr, county_match_name, MIN(county_fips) AS county_fips
FROM dw.dim_county
GROUP BY state_abbr, county_match_name
HAVING COUNT(*) = 1;
GO

/* ---------- Step runner with logging ---------- */
CREATE OR ALTER PROCEDURE etl.usp_run_step @proc SYSNAME
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @log_id INT, @rows INT;
    INSERT etl.load_log (step_name) VALUES (@proc);
    SET @log_id = SCOPE_IDENTITY();
    BEGIN TRY
        EXEC @rows = @proc;            -- each step RETURNs its row count
        UPDATE etl.load_log
           SET finished_at = SYSDATETIME(), rows_affected = @rows, status = 'OK'
         WHERE log_id = @log_id;
    END TRY
    BEGIN CATCH
        UPDATE etl.load_log
           SET finished_at = SYSDATETIME(), status = 'FAILED', error_message = ERROR_MESSAGE()
         WHERE log_id = @log_id;
        THROW;
    END CATCH
END;
GO

/* ---------- 0. Clear the warehouse (children first, because of FKs) ---------- */
CREATE OR ALTER PROCEDURE etl.usp_clear_dw
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    BEGIN TRAN;
        DELETE dw.fact_block_group_access;
        DELETE dw.fact_county_access;
        DELETE dw.fact_hospital_closure;
        DELETE dw.fact_hpsa_designation;
        DELETE dw.fact_county_demographics;
        DELETE dw.dim_hospital;
        DELETE dw.dim_county;
        DELETE dw.dim_state;
        DELETE dw.dim_year;
    COMMIT;
    RETURN 0;
END;
GO

/* ---------- 1. dim_state ---------- */
CREATE OR ALTER PROCEDURE etl.usp_load_dim_state
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @rows INT;
    BEGIN TRAN;
        WITH g AS (   -- state FIPS and USPS code from the gazetteer
            SELECT DISTINCT LEFT(RIGHT('00000' + LTRIM(RTRIM(geoid)), 5), 2) AS state_fips,
                            UPPER(LTRIM(RTRIM(usps))) AS state_abbr
            FROM stg.county_gazetteer
        ), a AS (     -- state name from ACS 'Harris County, Texas'
            SELECT DISTINCT RIGHT('00' + LTRIM(RTRIM(state)), 2) AS state_fips,
                   LTRIM(SUBSTRING(name, CHARINDEX(',', name) + 1, 200)) AS state_name
            FROM stg.acs_county
            WHERE CHARINDEX(',', name) > 0
        )
        INSERT dw.dim_state (state_fips, state_abbr, state_name)
        SELECT g.state_fips, g.state_abbr, COALESCE(a.state_name, g.state_abbr)
        FROM g LEFT JOIN a ON a.state_fips = g.state_fips;
        SET @rows = @@ROWCOUNT;
    COMMIT;
    RETURN @rows;
END;
GO

/* ---------- 2. dim_year (2000-2030) ---------- */
CREATE OR ALTER PROCEDURE etl.usp_load_dim_year
AS
BEGIN
    SET NOCOUNT ON;
    WITH y AS (SELECT CAST(2000 AS SMALLINT) AS yr UNION ALL SELECT CAST(yr + 1 AS SMALLINT) FROM y WHERE yr < 2030)
    INSERT dw.dim_year (year_key, decade, period_label)
    SELECT yr,
           CONCAT(yr - yr % 10, 's'),
           CONCAT(yr - yr % 5, '-', yr - yr % 5 + 4)
    FROM y;
    RETURN @@ROWCOUNT;
END;
GO

/* ---------- 3. dim_county: gazetteer + RUCC (RUCC arrives in long format, pivoted here) ---------- */
CREATE OR ALTER PROCEDURE etl.usp_load_dim_county
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @rows INT;
    BEGIN TRAN;
        WITH rucc AS (
            SELECT RIGHT('00000' + LTRIM(RTRIM(fips)), 5) AS county_fips,
                   MAX(CASE WHEN attribute = 'RUCC_2023'   THEN TRY_CONVERT(TINYINT, value) END) AS rucc_2023,
                   MAX(CASE WHEN attribute = 'Description' THEN LEFT(value, 200) END)           AS rucc_description
            FROM stg.rucc
            GROUP BY RIGHT('00000' + LTRIM(RTRIM(fips)), 5)
        ), g AS (
            SELECT RIGHT('00000' + LTRIM(RTRIM(geoid)), 5)        AS county_fips,
                   UPPER(LTRIM(RTRIM(usps)))                       AS state_abbr,
                   LTRIM(RTRIM(name))                              AS county_name,
                   TRY_CONVERT(DECIMAL(12,3), aland_sqmi)          AS land_area_sqmi,
                   TRY_CONVERT(DECIMAL(9,6), LTRIM(RTRIM(intptlat)))  AS lat,
                   TRY_CONVERT(DECIMAL(9,6), LTRIM(RTRIM(intptlong))) AS lon
            FROM stg.county_gazetteer
        )
        INSERT dw.dim_county (county_fips, state_fips, state_abbr, county_name, county_match_name,
                              land_area_sqmi, centroid_lat, centroid_lon, centroid,
                              rucc_2023, rucc_description, is_rural, rurality_group)
        SELECT g.county_fips, LEFT(g.county_fips, 2), g.state_abbr, g.county_name,
               etl.fn_county_match_name(g.county_name),
               g.land_area_sqmi, g.lat, g.lon,
               CASE WHEN g.lat IS NOT NULL AND g.lon IS NOT NULL
                    THEN geography::Point(g.lat, g.lon, 4326) END,
               r.rucc_2023, r.rucc_description,
               CASE WHEN r.rucc_2023 >= 4 THEN 1 ELSE 0 END,
               CASE WHEN r.rucc_2023 BETWEEN 1 AND 3 THEN 'Metro'
                    WHEN r.rucc_2023 IN (4, 6, 8)    THEN 'Nonmetro, metro-adjacent'
                    WHEN r.rucc_2023 IN (5, 7, 9)    THEN 'Nonmetro, remote'
                    ELSE 'Unknown' END
        FROM g
        JOIN dw.dim_state s ON s.state_fips = LEFT(g.county_fips, 2)
        LEFT JOIN rucc r    ON r.county_fips = g.county_fips;
        SET @rows = @@ROWCOUNT;
    COMMIT;
    RETURN @rows;
END;
GO

/* ---------- 4. dim_hospital: dedupe, correct the ER list, locate, match county ----------
   er_corrections: 'mark_er' = CMS says "no emergency services" but there is an ER;
   'add_er' = an open ER that is not in the CMS list. Location: hospital_locations, else ZIP centroid. */
CREATE OR ALTER PROCEDURE etl.usp_load_dim_hospital
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @rows INT;
    BEGIN TRAN;
        WITH h AS (
            SELECT LTRIM(RTRIM(ccn))                                    AS ccn,
                   LEFT(LTRIM(RTRIM(hospital_name)), 200)              AS hospital_name,
                   LEFT(LTRIM(RTRIM(city)), 100)                       AS city,
                   UPPER(LTRIM(RTRIM(state)))                          AS state_abbr,
                   RIGHT('00000' + LEFT(LTRIM(RTRIM(zip)), 5), 5)      AS zip5,
                   etl.fn_county_match_name(county_name)               AS county_match_name,
                   LTRIM(RTRIM(hospital_type))                         AS hospital_type,
                   LTRIM(RTRIM(ownership))                             AS ownership,
                   CASE WHEN UPPER(LTRIM(RTRIM(emergency_services))) IN ('YES', 'Y', 'TRUE') THEN 1 ELSE 0 END AS has_emergency,
                   TRY_CONVERT(TINYINT, overall_rating)                AS overall_rating,   -- 'Not Available' -> NULL
                   ROW_NUMBER() OVER (PARTITION BY LTRIM(RTRIM(ccn)) ORDER BY hospital_name) AS rn
            FROM stg.hospital_general
            WHERE NULLIF(LTRIM(RTRIM(ccn)), '') IS NOT NULL
            UNION ALL
            SELECT LTRIM(RTRIM(ccn)), LEFT(LTRIM(RTRIM(hospital_name)), 200), LEFT(LTRIM(RTRIM(city)), 100),
                   UPPER(LTRIM(RTRIM(state))), RIGHT('00000' + LEFT(LTRIM(RTRIM(zip)), 5), 5),
                   etl.fn_county_match_name(county_name), 'Added ER (not in CMS list)', NULL, 1, NULL, 1
            FROM stg.er_corrections
            WHERE action = 'add_er'
        ), fix AS (
            SELECT LTRIM(RTRIM(ccn)) AS ccn, action,
                   TRY_CONVERT(DECIMAL(9,6), NULLIF(lat, '')) AS lat, TRY_CONVERT(DECIMAL(9,6), NULLIF(lon, '')) AS lon
            FROM stg.er_corrections
        ), loc AS (
            SELECT LTRIM(RTRIM(ccn)) AS ccn, location_source,
                   TRY_CONVERT(DECIMAL(9,6), lat) AS lat, TRY_CONVERT(DECIMAL(9,6), lon) AS lon
            FROM stg.hospital_locations
        ), z AS (
            SELECT LTRIM(RTRIM(geoid)) AS zip5,
                   TRY_CONVERT(DECIMAL(9,6), LTRIM(RTRIM(intptlat)))  AS lat,
                   TRY_CONVERT(DECIMAL(9,6), LTRIM(RTRIM(intptlong))) AS lon
            FROM stg.zcta_gazetteer
        )
        INSERT dw.dim_hospital (ccn, hospital_name, city, state_abbr, zip5, county_fips, county_match_method,
                                hospital_type, ownership, has_emergency, is_critical_access, counts_for_access,
                                overall_rating, er_correction, location_source, lat, lon, location)
        SELECT h.ccn, h.hospital_name, h.city, h.state_abbr, h.zip5,
               m.county_fips, CASE WHEN m.county_fips IS NOT NULL THEN 'NAME' END,
               h.hospital_type, h.ownership,
               CASE WHEN h.has_emergency = 1 OR fix.action IS NOT NULL THEN 1 ELSE 0 END,
               CASE WHEN h.hospital_type LIKE '%Critical Access%' THEN 1 ELSE 0 END,
               CASE WHEN h.hospital_type LIKE 'Acute Care Hospitals%'
                      OR h.hospital_type LIKE '%Critical Access%'
                      OR h.hospital_type LIKE '%Rural Emergency%'
                      OR fix.action = 'add_er' THEN 1 ELSE 0 END,
               h.overall_rating, fix.action,
               CASE WHEN fix.lat IS NOT NULL THEN 'address'
                    WHEN loc.lat IS NOT NULL THEN loc.location_source
                    WHEN z.lat IS NOT NULL   THEN 'zip' END,
               p.lat, p.lon,
               CASE WHEN p.lat IS NOT NULL THEN geography::Point(p.lat, p.lon, 4326) END
        FROM h
        LEFT JOIN fix ON fix.ccn = h.ccn
        LEFT JOIN loc ON loc.ccn = h.ccn
        LEFT JOIN z ON z.zip5 = h.zip5
        CROSS APPLY (SELECT COALESCE(fix.lat, loc.lat, z.lat) AS lat, COALESCE(fix.lon, loc.lon, z.lon) AS lon) p
        LEFT JOIN etl.vw_county_name_lookup m
               ON m.state_abbr = h.state_abbr AND m.county_match_name = h.county_match_name
        WHERE h.rn = 1;
        SET @rows = @@ROWCOUNT;

        -- Fallback: name did not match (e.g. Connecticut planning regions) -> nearest county centroid in same state
        UPDATE h
           SET county_fips = n.county_fips, county_match_method = 'NEAREST_CENTROID'
          FROM dw.dim_hospital h
          CROSS APPLY (SELECT TOP (1) c.county_fips
                         FROM dw.dim_county c
                        WHERE c.state_abbr = h.state_abbr AND c.centroid IS NOT NULL
                        ORDER BY c.centroid.STDistance(h.location)) n
         WHERE h.county_fips IS NULL AND h.location IS NOT NULL;
    COMMIT;
    RETURN @rows;
END;
GO

/* ---------- 5. fact_county_demographics (ACS 5-year) ---------- */
CREATE OR ALTER PROCEDURE etl.usp_load_fact_demographics
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @rows INT;
    BEGIN TRAN;
        INSERT dw.fact_county_demographics (county_fips, acs_year, total_population, median_hh_income,
                                            pct_poverty, pct_uninsured, pct_age_65_plus, pct_hh_no_vehicle)
        SELECT k.county_fips,
               TRY_CONVERT(SMALLINT, a.acs_year),
               v.pop,
               CASE WHEN v.inc >= 0 THEN v.inc END,         -- Census uses negative sentinels like -666666666
               CAST(ROUND(100.0 * v.below_pov / NULLIF(v.pov_univ, 0), 2) AS DECIMAL(5,2)),
               CAST(ROUND(100.0 * (v.u1 + v.u2 + v.u3 + v.u4) / NULLIF(v.ins_univ, 0), 2) AS DECIMAL(5,2)),
               CAST(ROUND(100.0 * v.p65 / NULLIF(v.ins_univ, 0), 2) AS DECIMAL(5,2)),
               CAST(ROUND(100.0 * v.hh_nv / NULLIF(v.hh, 0), 2) AS DECIMAL(5,2))
        FROM stg.acs_county a
        CROSS APPLY (SELECT RIGHT('00' + LTRIM(RTRIM(a.state)), 2) + RIGHT('000' + LTRIM(RTRIM(a.county)), 3) AS county_fips) k
        CROSS APPLY (SELECT TRY_CONVERT(INT, a.total_population)     AS pop,
                            TRY_CONVERT(INT, a.median_hh_income)     AS inc,
                            TRY_CONVERT(INT, a.poverty_universe)     AS pov_univ,
                            TRY_CONVERT(INT, a.below_poverty)        AS below_pov,
                            TRY_CONVERT(INT, a.insurance_universe)   AS ins_univ,
                            TRY_CONVERT(INT, a.uninsured_under_19)   AS u1,
                            TRY_CONVERT(INT, a.uninsured_19_34)      AS u2,
                            TRY_CONVERT(INT, a.uninsured_35_64)      AS u3,
                            TRY_CONVERT(INT, a.uninsured_65_plus)    AS u4,
                            TRY_CONVERT(INT, a.pop_65_plus)          AS p65,
                            TRY_CONVERT(INT, a.households)           AS hh,
                            TRY_CONVERT(INT, a.households_no_vehicle) AS hh_nv) v
        WHERE EXISTS (SELECT 1 FROM dw.dim_county c WHERE c.county_fips = k.county_fips);
        SET @rows = @@ROWCOUNT;
    COMMIT;
    RETURN @rows;
END;
GO

/* ---------- 6. fact_hpsa_designation (primary care + mental health) ---------- */
CREATE OR ALTER PROCEDURE etl.usp_load_fact_hpsa
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @rows INT;
    BEGIN TRAN;
        WITH src AS (
            SELECT LEFT(LTRIM(RTRIM(hpsa_id)), 20)                       AS hpsa_id,
                   RIGHT('00000' + LTRIM(RTRIM(county_fips)), 5)         AS county_fips,
                   CASE WHEN discipline LIKE '%Primary%' THEN 'Primary Care'
                        WHEN discipline LIKE '%Mental%'  THEN 'Mental Health'
                        WHEN discipline LIKE '%Dental%'  THEN 'Dental'
                        ELSE LEFT(LTRIM(RTRIM(discipline)), 20) END      AS discipline,
                   LEFT(LTRIM(RTRIM(designation_type)), 120)             AS designation_type,
                   LEFT(LTRIM(RTRIM(hpsa_status)), 40)                   AS hpsa_status,
                   TRY_CONVERT(TINYINT, TRY_CONVERT(DECIMAL(5,1), hpsa_score)) AS hpsa_score,
                   COALESCE(TRY_CONVERT(DATE, designation_date, 101),      -- MM/DD/YYYY
                            TRY_CONVERT(DATE, LEFT(designation_date, 10), 23), -- YYYY-MM-DD
                            TRY_CONVERT(DATE, designation_date))           AS designation_date,
                   TRY_CONVERT(DECIMAL(9,2), fte_short)                  AS fte_short,
                   TRY_CONVERT(INT, TRY_CONVERT(DECIMAL(18,2), designation_population)) AS designation_population,
                   LEFT(LTRIM(RTRIM(rural_status)), 40)                  AS rural_status
            FROM stg.hpsa
        ), d AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY hpsa_id, county_fips, discipline
                                         ORDER BY designation_date DESC) AS rn
            FROM src
        )
        INSERT dw.fact_hpsa_designation (hpsa_id, county_fips, discipline, designation_type, is_geographic_or_population,
                                         hpsa_status, hpsa_score, designation_date, designation_year,
                                         fte_short, designation_population, rural_status)
        SELECT d.hpsa_id, d.county_fips, d.discipline, d.designation_type,
               CASE WHEN d.designation_type LIKE '%Geographic%' OR d.designation_type LIKE '%Population%' THEN 1 ELSE 0 END,
               d.hpsa_status, d.hpsa_score, d.designation_date, YEAR(d.designation_date),
               d.fte_short, d.designation_population, d.rural_status
        FROM d
        JOIN dw.dim_county c ON c.county_fips = d.county_fips
        WHERE d.rn = 1
          AND d.hpsa_status IN ('Designated', 'Proposed For Withdrawal');   -- both are still active designations
        SET @rows = @@ROWCOUNT;
    COMMIT;
    RETURN @rows;
END;
GO

/* ---------- 7. fact_hospital_closure (UNC Sheps Center list) ---------- */
CREATE OR ALTER PROCEDURE etl.usp_load_fact_closures
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @rows INT;
    BEGIN TRAN;
        INSERT dw.fact_hospital_closure (hospital_name, city, state_abbr, county_fips, closure_year, closure_type)
        SELECT LEFT(LTRIM(RTRIM(c.hospital_name)), 200),
               LEFT(LTRIM(RTRIM(c.city)), 100),
               UPPER(LTRIM(RTRIM(c.state))),
               m.county_fips,
               TRY_CONVERT(SMALLINT, c.closure_year),
               CASE WHEN c.closure_type LIKE '%convert%' THEN 'Converted' ELSE 'Complete' END
        FROM stg.closures c
        LEFT JOIN etl.vw_county_name_lookup m
               ON m.state_abbr = UPPER(LTRIM(RTRIM(c.state)))
              AND m.county_match_name = etl.fn_county_match_name(c.county_name)
        WHERE TRY_CONVERT(SMALLINT, c.closure_year) IN (SELECT year_key FROM dw.dim_year);
        SET @rows = @@ROWCOUNT;
    COMMIT;
    RETURN @rows;
END;
GO

/* ---------- 8. fact_county_access: straight-line distance from county centroid ---------- */
CREATE OR ALTER PROCEDURE etl.usp_build_county_access
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @rows INT, @meters_per_mile FLOAT = 1609.344;
    BEGIN TRAN;
        INSERT dw.fact_county_access (county_fips, snapshot_date, hospitals_in_county, ed_hospitals_in_county,
                                      nearest_hospital_ccn, nearest_hospital_miles,
                                      nearest_ed_ccn, nearest_ed_miles, ed_hospitals_within_30mi)
        SELECT c.county_fips, CAST(SYSDATETIME() AS DATE),
               ISNULL(cnt.hospitals, 0), ISNULL(cnt.ed_hospitals, 0),
               nh.ccn, nh.miles, ne.ccn, ne.miles, ISNULL(w.ed_within_30, 0)
        FROM dw.dim_county c
        OUTER APPLY (SELECT COUNT(*) AS hospitals, SUM(CAST(h.has_emergency AS INT)) AS ed_hospitals
                       FROM dw.dim_hospital h
                      WHERE h.county_fips = c.county_fips AND h.counts_for_access = 1) cnt
        OUTER APPLY (SELECT TOP (1) h.ccn, CAST(h.location.STDistance(c.centroid) / @meters_per_mile AS DECIMAL(7,1)) AS miles
                       FROM dw.dim_hospital h
                      WHERE h.counts_for_access = 1
                        AND h.location.STDistance(c.centroid) IS NOT NULL   -- lets the optimizer use the spatial index
                      ORDER BY h.location.STDistance(c.centroid)) nh
        OUTER APPLY (SELECT TOP (1) h.ccn, CAST(h.location.STDistance(c.centroid) / @meters_per_mile AS DECIMAL(7,1)) AS miles
                       FROM dw.dim_hospital h
                      WHERE h.counts_for_access = 1 AND h.has_emergency = 1
                        AND h.location.STDistance(c.centroid) IS NOT NULL
                      ORDER BY h.location.STDistance(c.centroid)) ne
        OUTER APPLY (SELECT COUNT(*) AS ed_within_30
                       FROM dw.dim_hospital h
                      WHERE h.counts_for_access = 1 AND h.has_emergency = 1
                        AND h.location.STDistance(c.centroid) <= 30 * @meters_per_mile) w
        WHERE c.centroid IS NOT NULL;
        SET @rows = @@ROWCOUNT;
    COMMIT;
    RETURN @rows;
END;
GO

/* ---------- 9. fact_block_group_access: distance from each neighborhood ----------
   Connecticut block groups use the old counties, so they go to the nearest planning region.
   2020 populations are scaled so each county adds up to its ACS total. */
CREATE OR ALTER PROCEDURE etl.usp_build_block_group_access
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @rows INT, @meters_per_mile FLOAT = 1609.344;
    BEGIN TRAN;
        WITH b AS (
            SELECT RIGHT('00' + statefp, 2) + RIGHT('000' + countyfp, 3) + RIGHT('000000' + tractce, 6) + LTRIM(RTRIM(blkgrpce)) AS bg_id,
                   RIGHT('00' + statefp, 2)                                AS state_fips,
                   RIGHT('00' + statefp, 2) + RIGHT('000' + countyfp, 3)   AS raw_fips,
                   CONVERT(INT, population)                                AS pop,
                   geography::Point(CONVERT(FLOAT, latitude), CONVERT(FLOAT, longitude), 4326) AS location
            FROM stg.block_group
        )
        INSERT dw.fact_block_group_access (bg_id, county_fips, population_2020, location)
        SELECT b.bg_id, COALESCE(c.county_fips, n.county_fips), b.pop, b.location
        FROM b
        LEFT JOIN dw.dim_county c ON c.county_fips = b.raw_fips
        OUTER APPLY (SELECT TOP (1) x.county_fips
                       FROM dw.dim_county x
                      WHERE c.county_fips IS NULL AND x.state_fips = b.state_fips
                      ORDER BY x.centroid.STDistance(b.location)) n;
        SET @rows = @@ROWCOUNT;

        UPDATE f
           SET nearest_ed_ccn = ne.ccn, nearest_ed_miles = ne.miles
          FROM dw.fact_block_group_access f
          CROSS APPLY (SELECT TOP (1) h.ccn, h.location.STDistance(f.location) / @meters_per_mile AS miles
                         FROM dw.dim_hospital h
                        WHERE h.counts_for_access = 1 AND h.has_emergency = 1
                          AND h.location.STDistance(f.location) IS NOT NULL   -- lets the optimizer use the spatial index
                        ORDER BY h.location.STDistance(f.location)) ne;

        WITH acs AS (
            SELECT county_fips, total_population,
                   ROW_NUMBER() OVER (PARTITION BY county_fips ORDER BY acs_year DESC) AS rn
            FROM dw.fact_county_demographics
        ), t AS (
            SELECT county_fips, SUM(CAST(population_2020 AS FLOAT)) AS pop
            FROM dw.fact_block_group_access
            GROUP BY county_fips
        )
        UPDATE f
           SET est_population = f.population_2020 * CAST(acs.total_population AS FLOAT) / NULLIF(t.pop, 0)
          FROM dw.fact_block_group_access f
          JOIN t   ON t.county_fips = f.county_fips
          JOIN acs ON acs.county_fips = f.county_fips AND acs.rn = 1;
    COMMIT;
    RETURN @rows;
END;
GO

/* ---------- Orchestrator ---------- */
CREATE OR ALTER PROCEDURE etl.usp_run_all
AS
BEGIN
    SET NOCOUNT ON;
    EXEC etl.usp_run_step 'etl.usp_clear_dw';
    EXEC etl.usp_run_step 'etl.usp_load_dim_state';
    EXEC etl.usp_run_step 'etl.usp_load_dim_year';
    EXEC etl.usp_run_step 'etl.usp_load_dim_county';
    EXEC etl.usp_run_step 'etl.usp_load_dim_hospital';
    EXEC etl.usp_run_step 'etl.usp_load_fact_demographics';
    EXEC etl.usp_run_step 'etl.usp_load_fact_hpsa';
    EXEC etl.usp_run_step 'etl.usp_load_fact_closures';
    EXEC etl.usp_run_step 'etl.usp_build_county_access';
    EXEC etl.usp_run_step 'etl.usp_build_block_group_access';

    SELECT TOP (10) step_name, status, rows_affected,
           DATEDIFF(SECOND, started_at, finished_at) AS seconds
    FROM etl.load_log ORDER BY log_id DESC;
END;
GO
