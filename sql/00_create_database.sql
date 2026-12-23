/* =====================================================================
   00_create_database.sql
   Creates the RuralHealthAccess database, schemas and ETL log.
     stg = raw text staging, dw = star schema, rpt = reporting views,
     etl = load procedures and logging
   Target: SQL Server 2019+ (works on 2017+; uses BULK INSERT FORMAT='CSV')
   ===================================================================== */
IF DB_ID(N'RuralHealthAccess') IS NULL
    CREATE DATABASE RuralHealthAccess;
GO
USE RuralHealthAccess;
GO
IF SCHEMA_ID(N'stg') IS NULL EXEC (N'CREATE SCHEMA stg');
IF SCHEMA_ID(N'dw')  IS NULL EXEC (N'CREATE SCHEMA dw');
IF SCHEMA_ID(N'rpt') IS NULL EXEC (N'CREATE SCHEMA rpt');
IF SCHEMA_ID(N'etl') IS NULL EXEC (N'CREATE SCHEMA etl');
GO

IF OBJECT_ID(N'etl.load_log') IS NULL
CREATE TABLE etl.load_log (
    log_id        INT IDENTITY(1,1) PRIMARY KEY,
    step_name     VARCHAR(100)  NOT NULL,
    started_at    DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    finished_at   DATETIME2(0)  NULL,
    rows_affected INT           NULL,
    status        VARCHAR(10)   NOT NULL DEFAULT 'RUNNING',   -- RUNNING / OK / FAILED
    error_message NVARCHAR(4000) NULL
);
GO
