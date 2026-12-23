/* =====================================================================
   02_star_schema.sql  (DuckDB)
   Star schema. County is the conformed dimension that every fact joins to.

        dim_state ─┐
                   ├── dim_county ──┬── fact_county_demographics (county x ACS year)
        dim_year ──┤                ├── fact_hpsa_designation    (HPSA x county)
                   │                ├── fact_hospital_closure    (closure event)
                   │                ├── fact_county_access       (distance from the county center)
                   │                └── fact_block_group_access  (distance from each neighborhood)
                   └── dim_hospital (point locations, used for distance)

   DuckDB has no GEOGRAPHY type, so points are kept as lat/lon and distance is
   computed with the haversine formula (etl.miles_between in 03).
   Tables are dropped and rebuilt on every run, children first.
   ===================================================================== */
DROP TABLE IF EXISTS dw.fact_block_group_access;
DROP TABLE IF EXISTS dw.fact_county_access;
DROP TABLE IF EXISTS dw.fact_hospital_closure;
DROP TABLE IF EXISTS dw.fact_hpsa_designation;
DROP TABLE IF EXISTS dw.fact_county_demographics;
DROP TABLE IF EXISTS dw.dim_hospital;
DROP TABLE IF EXISTS dw.dim_county;
DROP TABLE IF EXISTS dw.dim_state;
DROP TABLE IF EXISTS dw.dim_year;
DROP SEQUENCE IF EXISTS dw.seq_closure;

CREATE TABLE dw.dim_state (
    state_fips  VARCHAR(2)   NOT NULL PRIMARY KEY,
    state_abbr  VARCHAR(2)   NOT NULL UNIQUE,
    state_name  VARCHAR(60)  NOT NULL
);

CREATE TABLE dw.dim_year (
    year_key     SMALLINT    NOT NULL PRIMARY KEY,
    decade       VARCHAR(5)  NOT NULL,          -- e.g. '2010s'
    period_label VARCHAR(20) NOT NULL           -- e.g. '2015-2019'
);

CREATE TABLE dw.dim_county (
    county_fips        VARCHAR(5)    NOT NULL PRIMARY KEY,
    state_fips         VARCHAR(2)    NOT NULL REFERENCES dw.dim_state(state_fips),
    state_abbr         VARCHAR(2)    NOT NULL,
    county_name        VARCHAR(100)  NOT NULL,     -- 'Loving County'
    county_match_name  VARCHAR(100)  NOT NULL,     -- 'LOVING' (used to match other sources)
    land_area_sqmi     DECIMAL(12,3),
    centroid_lat       DECIMAL(9,6),
    centroid_lon       DECIMAL(9,6),
    rucc_2023          TINYINT,                    -- 1-3 metro, 4-9 nonmetro
    rucc_description   VARCHAR(200),
    is_rural           BOOLEAN       NOT NULL DEFAULT false,
    rurality_group     VARCHAR(30)   NOT NULL DEFAULT 'Unknown'
                       -- 'Metro', 'Nonmetro, metro-adjacent', 'Nonmetro, remote'
);

CREATE TABLE dw.dim_hospital (
    ccn                 VARCHAR(10)   NOT NULL PRIMARY KEY,   -- CMS Certification Number ('ADD...' = added by er_corrections)
    hospital_name       VARCHAR(200)  NOT NULL,
    city                VARCHAR(100),
    state_abbr          VARCHAR(2)    NOT NULL,
    zip5                VARCHAR(5),
    county_fips         VARCHAR(5)    REFERENCES dw.dim_county(county_fips),
    county_match_method VARCHAR(20),                          -- 'NAME' / 'NEAREST_CENTROID'
    hospital_type       VARCHAR(100),
    ownership           VARCHAR(100),
    has_emergency       BOOLEAN       NOT NULL DEFAULT false,
    is_critical_access  BOOLEAN       NOT NULL DEFAULT false,
    counts_for_access   BOOLEAN       NOT NULL DEFAULT false, -- general acute, CAH or Rural Emergency Hospital
    overall_rating      TINYINT,
    er_correction       VARCHAR(10),                          -- 'mark_er' / 'add_er' when the CMS list was corrected
    location_source     VARCHAR(10),                          -- 'address' / 'town' / 'zip'
    lat                 DECIMAL(9,6),
    lon                 DECIMAL(9,6)
);

CREATE TABLE dw.fact_county_demographics (
    county_fips        VARCHAR(5)    NOT NULL REFERENCES dw.dim_county(county_fips),
    acs_year           SMALLINT      NOT NULL,
    total_population   INTEGER,
    median_hh_income   INTEGER,
    pct_poverty        DECIMAL(5,2),
    pct_uninsured      DECIMAL(5,2),
    pct_age_65_plus    DECIMAL(5,2),
    pct_hh_no_vehicle  DECIMAL(5,2),
    PRIMARY KEY (county_fips, acs_year)
);

CREATE TABLE dw.fact_hpsa_designation (
    hpsa_id                     VARCHAR(20)  NOT NULL,
    county_fips                 VARCHAR(5)   NOT NULL REFERENCES dw.dim_county(county_fips),
    discipline                  VARCHAR(20)  NOT NULL,     -- 'Primary Care' / 'Mental Health'
    designation_type            VARCHAR(120),
    is_geographic_or_population BOOLEAN      NOT NULL,     -- excludes facility-only HPSAs
    hpsa_status                 VARCHAR(40),
    hpsa_score                  TINYINT,                   -- PC 0-25, MH 0-25; higher = worse
    designation_date            DATE,
    designation_year            SMALLINT,
    fte_short                   DECIMAL(9,2),
    designation_population      INTEGER,
    rural_status                VARCHAR(40),
    PRIMARY KEY (hpsa_id, county_fips, discipline)
);

CREATE SEQUENCE dw.seq_closure;
CREATE TABLE dw.fact_hospital_closure (
    closure_id     INTEGER       PRIMARY KEY DEFAULT nextval('dw.seq_closure'),
    hospital_name  VARCHAR(200)  NOT NULL,
    city           VARCHAR(100),
    state_abbr     VARCHAR(2)    NOT NULL,
    county_fips    VARCHAR(5)    REFERENCES dw.dim_county(county_fips),
    closure_year   SMALLINT      NOT NULL REFERENCES dw.dim_year(year_key),
    closure_type   VARCHAR(30)   NOT NULL               -- 'Complete' / 'Converted'
);

CREATE TABLE dw.fact_county_access (
    county_fips              VARCHAR(5)   NOT NULL PRIMARY KEY REFERENCES dw.dim_county(county_fips),
    snapshot_date            DATE         NOT NULL,
    hospitals_in_county      SMALLINT     NOT NULL,
    ed_hospitals_in_county   SMALLINT     NOT NULL,
    nearest_hospital_ccn     VARCHAR(10),
    nearest_hospital_miles   DECIMAL(7,1),
    nearest_ed_ccn           VARCHAR(10),
    nearest_ed_miles         DECIMAL(7,1),
    ed_hospitals_within_30mi SMALLINT     NOT NULL
);

/* One row per Census block group (a neighborhood of roughly 1,400 people). This is
   what "people more than 30 miles from an ED" is counted from. */
CREATE TABLE dw.fact_block_group_access (
    bg_id            VARCHAR(12)   NOT NULL PRIMARY KEY,
    county_fips      VARCHAR(5)    NOT NULL REFERENCES dw.dim_county(county_fips),
    population_2020  INTEGER       NOT NULL,
    est_population   DOUBLE,                   -- 2020 population scaled to the county's ACS total
    nearest_ed_ccn   VARCHAR(10),
    nearest_ed_miles DOUBLE
);
