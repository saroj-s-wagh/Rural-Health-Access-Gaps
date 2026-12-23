/* =====================================================================
   02_load_staging.sql
   Bulk loads data/staging/*.csv into stg tables.
   Run in SQLCMD mode (SSMS: Query > SQLCMD Mode) and set DataPath to the
   full path of the repo's data/staging folder ON THE SQL SERVER MACHINE.
   ===================================================================== */
:setvar DataPath "C:\repos\rural-health-access-gaps\data\staging"
USE RuralHealthAccess;
GO
TRUNCATE TABLE stg.county_gazetteer;
BULK INSERT stg.county_gazetteer FROM '$(DataPath)\county_gazetteer.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, CODEPAGE = '65001', ROWTERMINATOR = '0x0a', TABLOCK);

TRUNCATE TABLE stg.zcta_gazetteer;
BULK INSERT stg.zcta_gazetteer FROM '$(DataPath)\zcta_gazetteer.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, CODEPAGE = '65001', ROWTERMINATOR = '0x0a', TABLOCK);

TRUNCATE TABLE stg.rucc;
BULK INSERT stg.rucc FROM '$(DataPath)\rucc.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, CODEPAGE = '65001', ROWTERMINATOR = '0x0a', TABLOCK);

TRUNCATE TABLE stg.hospital_general;
BULK INSERT stg.hospital_general FROM '$(DataPath)\hospital_general.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, CODEPAGE = '65001', ROWTERMINATOR = '0x0a', TABLOCK);

TRUNCATE TABLE stg.hpsa;
BULK INSERT stg.hpsa FROM '$(DataPath)\hpsa.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, CODEPAGE = '65001', ROWTERMINATOR = '0x0a', TABLOCK);

TRUNCATE TABLE stg.acs_county;
BULK INSERT stg.acs_county FROM '$(DataPath)\acs_county.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, CODEPAGE = '65001', ROWTERMINATOR = '0x0a', TABLOCK);

TRUNCATE TABLE stg.closures;
BULK INSERT stg.closures FROM '$(DataPath)\closures.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, CODEPAGE = '65001', ROWTERMINATOR = '0x0a', TABLOCK);

TRUNCATE TABLE stg.block_group;
BULK INSERT stg.block_group FROM '$(DataPath)\block_group.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, CODEPAGE = '65001', ROWTERMINATOR = '0x0a', TABLOCK);

TRUNCATE TABLE stg.hospital_locations;
BULK INSERT stg.hospital_locations FROM '$(DataPath)\hospital_locations.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, CODEPAGE = '65001', ROWTERMINATOR = '0x0a', TABLOCK);

TRUNCATE TABLE stg.er_corrections;
BULK INSERT stg.er_corrections FROM '$(DataPath)\er_corrections.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, CODEPAGE = '65001', ROWTERMINATOR = '0x0a', TABLOCK);
GO

SELECT 'county_gazetteer' AS stg_table, COUNT(*) AS row_count FROM stg.county_gazetteer
UNION ALL SELECT 'zcta_gazetteer',   COUNT(*) FROM stg.zcta_gazetteer
UNION ALL SELECT 'rucc',             COUNT(*) FROM stg.rucc
UNION ALL SELECT 'hospital_general', COUNT(*) FROM stg.hospital_general
UNION ALL SELECT 'hpsa',             COUNT(*) FROM stg.hpsa
UNION ALL SELECT 'acs_county',       COUNT(*) FROM stg.acs_county
UNION ALL SELECT 'closures',         COUNT(*) FROM stg.closures
UNION ALL SELECT 'block_group',        COUNT(*) FROM stg.block_group
UNION ALL SELECT 'hospital_locations', COUNT(*) FROM stg.hospital_locations
UNION ALL SELECT 'er_corrections',     COUNT(*) FROM stg.er_corrections;
GO
