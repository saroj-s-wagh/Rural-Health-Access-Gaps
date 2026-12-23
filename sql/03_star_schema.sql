/* =====================================================================
   03_star_schema.sql
   Star schema. County is the conformed dimension that every fact joins to.

        dim_state ─┐
                   ├── dim_county ──┬── fact_county_demographics (county x ACS year)
        dim_year ──┤                ├── fact_hpsa_designation    (HPSA x county)
                   │                ├── fact_hospital_closure    (closure event)
                   │                └── fact_county_access       (distance snapshot)
                   └── dim_hospital (point locations, used for distance)
   ===================================================================== */
-- Run while connected to the RuralHealthAccess database (SQL Server or Azure SQL).
DROP TABLE IF EXISTS dw.fact_block_group_access, dw.fact_county_access, dw.fact_hospital_closure, dw.fact_hpsa_designation,
    dw.fact_county_demographics, dw.dim_hospital, dw.dim_county, dw.dim_state, dw.dim_year;
GO

CREATE TABLE dw.dim_state (
    state_fips  CHAR(2)      NOT NULL PRIMARY KEY,
    state_abbr  CHAR(2)      NOT NULL UNIQUE,
    state_name  VARCHAR(60)  NOT NULL
);

CREATE TABLE dw.dim_year (
    year_key    SMALLINT     NOT NULL PRIMARY KEY,
    decade      VARCHAR(5)   NOT NULL,          -- e.g. '2010s'
    period_label VARCHAR(20) NOT NULL           -- e.g. '2015-2019'
);

CREATE TABLE dw.dim_county (
    county_fips        CHAR(5)       NOT NULL PRIMARY KEY,
    state_fips         CHAR(2)       NOT NULL REFERENCES dw.dim_state(state_fips),
    state_abbr         CHAR(2)       NOT NULL,
    county_name        VARCHAR(100)  NOT NULL,     -- 'Loving County'
    county_match_name  VARCHAR(100)  NOT NULL,     -- 'LOVING' (used to match other sources)
    land_area_sqmi     DECIMAL(12,3) NULL,
    centroid_lat       DECIMAL(9,6)  NULL,
    centroid_lon       DECIMAL(9,6)  NULL,
    centroid           GEOGRAPHY     NULL,
    rucc_2023          TINYINT       NULL,          -- 1-3 metro, 4-9 nonmetro
    rucc_description   VARCHAR(200)  NULL,
    is_rural           BIT           NOT NULL DEFAULT 0,
    rurality_group     VARCHAR(30)   NOT NULL DEFAULT 'Unknown'
                       -- 'Metro', 'Nonmetro, metro-adjacent', 'Nonmetro, remote'
);
CREATE INDEX ix_dim_county_match ON dw.dim_county (state_abbr, county_match_name);

CREATE TABLE dw.dim_hospital (
    ccn              VARCHAR(10)   NOT NULL PRIMARY KEY,   -- CMS Certification Number
    hospital_name    VARCHAR(200)  NOT NULL,
    city             VARCHAR(100)  NULL,
    state_abbr       CHAR(2)       NOT NULL,
    zip5             CHAR(5)       NULL,
    county_fips      CHAR(5)       NULL REFERENCES dw.dim_county(county_fips),
    county_match_method VARCHAR(20) NULL,                  -- 'NAME' / 'NEAREST_CENTROID'
    hospital_type    VARCHAR(100)  NULL,
    ownership        VARCHAR(100)  NULL,
    has_emergency    BIT           NOT NULL DEFAULT 0,
    is_critical_access BIT         NOT NULL DEFAULT 0,
    counts_for_access  BIT         NOT NULL DEFAULT 0,     -- general acute, CAH or Rural Emergency Hospital
    overall_rating   TINYINT       NULL,
    er_correction    VARCHAR(10)   NULL,                   -- 'mark_er' / 'add_er' when the CMS list was corrected
    location_source  VARCHAR(10)   NULL,                   -- 'address' / 'town' / 'zip'
    lat              DECIMAL(9,6)  NULL,
    lon              DECIMAL(9,6)  NULL,
    location         GEOGRAPHY     NULL
);
CREATE SPATIAL INDEX six_dim_hospital_location ON dw.dim_hospital (location);

CREATE TABLE dw.fact_county_demographics (
    county_fips        CHAR(5)       NOT NULL REFERENCES dw.dim_county(county_fips),
    acs_year           SMALLINT      NOT NULL,
    total_population   INT           NULL,
    median_hh_income   INT           NULL,
    pct_poverty        DECIMAL(5,2)  NULL,
    pct_uninsured      DECIMAL(5,2)  NULL,
    pct_age_65_plus    DECIMAL(5,2)  NULL,
    pct_hh_no_vehicle  DECIMAL(5,2)  NULL,
    CONSTRAINT pk_fact_county_demographics PRIMARY KEY (county_fips, acs_year)
);

CREATE TABLE dw.fact_hpsa_designation (
    hpsa_id                 VARCHAR(20)   NOT NULL,
    county_fips             CHAR(5)       NOT NULL REFERENCES dw.dim_county(county_fips),
    discipline              VARCHAR(20)   NOT NULL,     -- 'Primary Care' / 'Mental Health'
    designation_type        VARCHAR(120)  NULL,
    is_geographic_or_population BIT       NOT NULL,     -- excludes facility-only HPSAs
    hpsa_status             VARCHAR(40)   NULL,
    hpsa_score              TINYINT       NULL,         -- PC 0-25, MH 0-25; higher = worse
    designation_date        DATE          NULL,
    designation_year        SMALLINT      NULL,
    fte_short               DECIMAL(9,2)  NULL,
    designation_population  INT           NULL,
    rural_status            VARCHAR(40)   NULL,
    CONSTRAINT pk_fact_hpsa PRIMARY KEY (hpsa_id, county_fips, discipline)
);

CREATE TABLE dw.fact_hospital_closure (
    closure_id     INT IDENTITY(1,1) PRIMARY KEY,
    hospital_name  VARCHAR(200)  NOT NULL,
    city           VARCHAR(100)  NULL,
    state_abbr     CHAR(2)       NOT NULL,
    county_fips    CHAR(5)       NULL REFERENCES dw.dim_county(county_fips),
    closure_year   SMALLINT      NOT NULL REFERENCES dw.dim_year(year_key),
    closure_type   VARCHAR(30)   NOT NULL               -- 'Complete' / 'Converted'
);

CREATE TABLE dw.fact_county_access (
    county_fips            CHAR(5)       NOT NULL PRIMARY KEY REFERENCES dw.dim_county(county_fips),
    snapshot_date          DATE          NOT NULL,
    hospitals_in_county    SMALLINT      NOT NULL,
    ed_hospitals_in_county SMALLINT      NOT NULL,
    nearest_hospital_ccn   VARCHAR(10)   NULL,
    nearest_hospital_miles DECIMAL(7,1)  NULL,
    nearest_ed_ccn         VARCHAR(10)   NULL,
    nearest_ed_miles       DECIMAL(7,1)  NULL,
    ed_hospitals_within_30mi SMALLINT    NOT NULL
);

/* One row per Census block group: "people more than 30 miles from an ED" is counted from this. */
CREATE TABLE dw.fact_block_group_access (
    bg_id            CHAR(12)      NOT NULL PRIMARY KEY,
    county_fips      CHAR(5)       NOT NULL REFERENCES dw.dim_county(county_fips),
    population_2020  INT           NOT NULL,
    est_population   FLOAT         NULL,        -- 2020 population scaled to the county's ACS total
    location         GEOGRAPHY     NOT NULL,    -- center of population
    nearest_ed_ccn   VARCHAR(10)   NULL,
    nearest_ed_miles FLOAT         NULL
);
GO
