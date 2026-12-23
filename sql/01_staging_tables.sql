/* =====================================================================
   01_staging_tables.sql
   Staging tables mirror the CSVs in data/staging exactly. Every column is
   NVARCHAR so a bad value never breaks the load; typing and cleaning happen
   in 04_transform_load.sql.
   ===================================================================== */
-- Run while connected to the RuralHealthAccess database (SQL Server or Azure SQL).
DROP TABLE IF EXISTS stg.county_gazetteer, stg.zcta_gazetteer, stg.rucc,
    stg.hospital_general, stg.hpsa, stg.acs_county, stg.closures,
    stg.block_group, stg.hospital_locations, stg.er_corrections;
GO
CREATE TABLE stg.county_gazetteer (
    usps NVARCHAR(10), geoid NVARCHAR(10), name NVARCHAR(200),
    aland_sqmi NVARCHAR(50), intptlat NVARCHAR(50), intptlong NVARCHAR(50));

CREATE TABLE stg.zcta_gazetteer (
    geoid NVARCHAR(10), intptlat NVARCHAR(50), intptlong NVARCHAR(50));

CREATE TABLE stg.rucc (
    fips NVARCHAR(10), state NVARCHAR(10), county_name NVARCHAR(200),
    attribute NVARCHAR(100), value NVARCHAR(400));

CREATE TABLE stg.hospital_general (
    ccn NVARCHAR(20), hospital_name NVARCHAR(300), address NVARCHAR(300),
    city NVARCHAR(100), state NVARCHAR(10), zip NVARCHAR(20), county_name NVARCHAR(200),
    hospital_type NVARCHAR(200), ownership NVARCHAR(200),
    emergency_services NVARCHAR(20), overall_rating NVARCHAR(50));

CREATE TABLE stg.hpsa (
    hpsa_id NVARCHAR(50), hpsa_name NVARCHAR(400), discipline NVARCHAR(100),
    designation_type NVARCHAR(200), hpsa_status NVARCHAR(100), hpsa_score NVARCHAR(20),
    designation_date NVARCHAR(50), county_fips NVARCHAR(20), state_abbr NVARCHAR(10),
    rural_status NVARCHAR(100), fte_short NVARCHAR(50), designation_population NVARCHAR(50));

CREATE TABLE stg.acs_county (
    acs_year NVARCHAR(10), name NVARCHAR(200),
    total_population NVARCHAR(30), median_hh_income NVARCHAR(30),
    poverty_universe NVARCHAR(30), below_poverty NVARCHAR(30),
    insurance_universe NVARCHAR(30), uninsured_under_19 NVARCHAR(30),
    uninsured_19_34 NVARCHAR(30), uninsured_35_64 NVARCHAR(30),
    pop_65_plus NVARCHAR(30), uninsured_65_plus NVARCHAR(30),
    households NVARCHAR(30), households_no_vehicle NVARCHAR(30),
    state NVARCHAR(10), county NVARCHAR(10));

CREATE TABLE stg.closures (
    hospital_name NVARCHAR(300), city NVARCHAR(100), state NVARCHAR(10),
    county_name NVARCHAR(200), closure_year NVARCHAR(10), closure_type NVARCHAR(100));

CREATE TABLE stg.block_group (
    statefp NVARCHAR(10), countyfp NVARCHAR(10), tractce NVARCHAR(10), blkgrpce NVARCHAR(10),
    population NVARCHAR(20), latitude NVARCHAR(30), longitude NVARCHAR(30));

CREATE TABLE stg.hospital_locations (
    ccn NVARCHAR(20), hospital_name NVARCHAR(300), state NVARCHAR(10),
    lat NVARCHAR(30), lon NVARCHAR(30), location_source NVARCHAR(20));

CREATE TABLE stg.er_corrections (
    action NVARCHAR(20), ccn NVARCHAR(20), hospital_name NVARCHAR(300), city NVARCHAR(100),
    state NVARCHAR(10), zip NVARCHAR(20), county_name NVARCHAR(200),
    lat NVARCHAR(30), lon NVARCHAR(30), reason NVARCHAR(400), evidence NVARCHAR(1000));
GO
