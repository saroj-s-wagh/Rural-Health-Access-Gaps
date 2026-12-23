/* =====================================================================
   01_schemas_and_staging.sql  (DuckDB)
   Schemas, ETL log, and staging tables read straight from the CSVs.
   Every staging column is VARCHAR (all_varchar) so a bad value never breaks
   the load; typing and cleaning happen in 03_transform_load.sql.
   Column names are matched case-insensitively, so "NAME" in the ACS file is name.
   The notebook replaces {STAGING} with the folder that holds the CSVs.
   ===================================================================== */
CREATE SCHEMA IF NOT EXISTS stg;
CREATE SCHEMA IF NOT EXISTS dw;
CREATE SCHEMA IF NOT EXISTS rpt;
CREATE SCHEMA IF NOT EXISTS etl;

CREATE SEQUENCE IF NOT EXISTS etl.seq_load_log;
CREATE TABLE IF NOT EXISTS etl.load_log (
    log_id        INTEGER PRIMARY KEY DEFAULT nextval('etl.seq_load_log'),
    step_name     VARCHAR   NOT NULL,
    started_at    TIMESTAMP NOT NULL DEFAULT current_timestamp,
    finished_at   TIMESTAMP,
    rows_affected BIGINT,
    status        VARCHAR   NOT NULL DEFAULT 'RUNNING',
    error_message VARCHAR
);

CREATE OR REPLACE TABLE stg.county_gazetteer AS
SELECT * FROM read_csv('{STAGING}/county_gazetteer.csv', header = true, all_varchar = true);

CREATE OR REPLACE TABLE stg.zcta_gazetteer AS
SELECT * FROM read_csv('{STAGING}/zcta_gazetteer.csv', header = true, all_varchar = true);

CREATE OR REPLACE TABLE stg.rucc AS
SELECT * FROM read_csv('{STAGING}/rucc.csv', header = true, all_varchar = true);

CREATE OR REPLACE TABLE stg.hospital_general AS
SELECT * FROM read_csv('{STAGING}/hospital_general.csv', header = true, all_varchar = true);

CREATE OR REPLACE TABLE stg.hpsa AS
SELECT * FROM read_csv('{STAGING}/hpsa.csv', header = true, all_varchar = true);

CREATE OR REPLACE TABLE stg.acs_county AS
SELECT * FROM read_csv('{STAGING}/acs_county.csv', header = true, all_varchar = true);

-- The closure list is typed in by hand and may be empty, so the columns are declared.
CREATE OR REPLACE TABLE stg.closures AS
SELECT * FROM read_csv('{STAGING}/closures.csv', header = true, auto_detect = false,
    columns = {'hospital_name': 'VARCHAR', 'city': 'VARCHAR', 'state': 'VARCHAR',
               'county_name': 'VARCHAR', 'closure_year': 'VARCHAR', 'closure_type': 'VARCHAR'});

SELECT 'county_gazetteer' AS stg_table, COUNT(*) AS row_count FROM stg.county_gazetteer
UNION ALL SELECT 'zcta_gazetteer',   COUNT(*) FROM stg.zcta_gazetteer
UNION ALL SELECT 'rucc',             COUNT(*) FROM stg.rucc
UNION ALL SELECT 'hospital_general', COUNT(*) FROM stg.hospital_general
UNION ALL SELECT 'hpsa',             COUNT(*) FROM stg.hpsa
UNION ALL SELECT 'acs_county',       COUNT(*) FROM stg.acs_county
UNION ALL SELECT 'closures',         COUNT(*) FROM stg.closures;
