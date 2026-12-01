/* =====================================================================
   06_security.sql  -  database security and administration
   Run after 05_seed_data.sql, while connected as an administrator.

   Idea (principle of least privilege):
     - The website connects with its own login, expense_app.
     - That login may READ data and EXECUTE stored procedures.
     - It has NO permission to INSERT, UPDATE or DELETE tables directly,
       so every change must pass through a stored procedure and its rules.
     - A second role, report_reader, can only read the two report views.

   The password below is only for your local development database.
   If you change it here, change DB_PASSWORD in backend/.env as well.
   ===================================================================== */
USE master;
GO

IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'expense_app')
    CREATE LOGIN expense_app
        WITH PASSWORD = 'Expense@App123',
             CHECK_POLICY = OFF,
             DEFAULT_DATABASE = ExpenseBudgetDB;
GO

-- The website needs "SQL Server and Windows Authentication mode" (mixed mode)
IF SERVERPROPERTY('IsIntegratedSecurityOnly') = 1
    PRINT 'WARNING: this server allows Windows Authentication only. Enable mixed mode (see README, step 2) or the website cannot log in.';
GO

USE ExpenseBudgetDB;
GO

IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'expense_app')
    CREATE USER expense_app FOR LOGIN expense_app;

IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'app_role' AND type = 'R')
    CREATE ROLE app_role;

IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'report_reader' AND type = 'R')
    CREATE ROLE report_reader;
GO

-- app_role: read everything, run every procedure and function, write nothing directly
GRANT SELECT  ON SCHEMA::dbo TO app_role;
GRANT EXECUTE ON SCHEMA::dbo TO app_role;

-- report_reader: only the two summary views, and never the Users table
GRANT SELECT ON dbo.vw_MonthlySummary TO report_reader;
GRANT SELECT ON dbo.vw_BudgetVsActual TO report_reader;
DENY  SELECT ON dbo.Users             TO report_reader;

ALTER ROLE app_role ADD MEMBER expense_app;
GO

/* ---------------------------------------------------------------------
   Proof: act as expense_app and try both ways of changing data.
   --------------------------------------------------------------------- */
EXECUTE AS USER = 'expense_app';

BEGIN TRY
    UPDATE dbo.Accounts SET Balance = 999999 WHERE 1 = 0;   -- changes no row; only the permission is tested
    PRINT 'Direct UPDATE worked (this should not happen).';
END TRY
BEGIN CATCH
    PRINT 'Direct UPDATE blocked as expected: ' + ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    EXEC dbo.usp_MarkAlertsRead @UserID = -1;      -- harmless call: no such user
    PRINT 'Stored procedure call allowed as expected.';
END TRY
BEGIN CATCH
    PRINT 'Stored procedure call failed: ' + ERROR_MESSAGE();
END CATCH;

REVERT;
GO

-- Who has which permission in this database
SELECT pr.name AS Principal, pr.type_desc AS PrincipalType,
       pe.state_desc AS State, pe.permission_name AS Permission,
       ISNULL(OBJECT_NAME(pe.major_id), 'schema dbo') AS OnObject
FROM sys.database_permissions pe
JOIN sys.database_principals pr ON pr.principal_id = pe.grantee_principal_id
WHERE pr.name IN ('app_role', 'report_reader')
ORDER BY pr.name, pe.permission_name;
GO

PRINT 'Security set up: login expense_app, roles app_role and report_reader.';
GO
