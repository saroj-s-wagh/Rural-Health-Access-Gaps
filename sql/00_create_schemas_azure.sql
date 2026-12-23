/* =====================================================================
   00_create_schemas_azure.sql
   Azure SQL Database version of 00_create_database.sql.
   Create the database in the Azure portal first (free offer), connect to it,
   then run this. Azure SQL does not allow CREATE DATABASE / USE here.
   ===================================================================== */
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
    status        VARCHAR(10)   NOT NULL DEFAULT 'RUNNING',
    error_message NVARCHAR(4000) NULL
);
GO
