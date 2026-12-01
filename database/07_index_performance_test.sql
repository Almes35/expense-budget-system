/* =====================================================================
   07_index_performance_test.sql  -  indexing and query optimisation
   Optional demo. Run in SSMS as an administrator.

   It builds a copy table with 500,000 generated rows, runs the same
   report query without and with a non-clustered index, and shows the
   number of pages read and the time taken in both cases.
   The real Transactions table is not touched.

   To see the execution plans, press Ctrl+M (Include Actual Execution
   Plan) before running: the first query shows a Clustered Index Scan,
   the second an Index Seek.
   ===================================================================== */
USE ExpenseBudgetDB;
GO
SET NOCOUNT ON;

DROP TABLE IF EXISTS dbo.TransactionsPerf;

CREATE TABLE dbo.TransactionsPerf (
    TransactionID    INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_TransactionsPerf PRIMARY KEY,
    UserID           INT           NOT NULL,
    CategoryID       INT           NOT NULL,
    Amount           DECIMAL(12,2) NOT NULL,
    TransactionType  VARCHAR(12)   NOT NULL,
    TransactionDate  DATE          NOT NULL,
    Note             NVARCHAR(200) NULL
);

/* ---- 1. generate 500,000 rows: 1,000 users, three years of dates ---- */
PRINT 'Generating 500,000 rows...';

INSERT INTO dbo.TransactionsPerf WITH (TABLOCK) (UserID, CategoryID, Amount, TransactionType, TransactionDate, Note)
SELECT TOP (500000)
       ABS(CHECKSUM(NEWID())) % 1000 + 1,
       ABS(CHECKSUM(NEWID())) % 10 + 1,
       CAST(ABS(CHECKSUM(NEWID())) % 500000 / 100.0 + 1 AS DECIMAL(12,2)),
       IIF(ABS(CHECKSUM(NEWID())) % 10 < 2, 'Income', 'Expense'),
       DATEADD(DAY, -(ABS(CHECKSUM(NEWID())) % 1095), CAST(GETDATE() AS DATE)),
       N'Generated row for the index test'
FROM sys.all_objects a
CROSS JOIN sys.all_objects b;

DECLARE @Rows INT = (SELECT COUNT(*) FROM dbo.TransactionsPerf);
PRINT CONCAT('Rows in TransactionsPerf: ', @Rows);

/* ---- 2. the test query: one user's income and expense for the last 90 days ----
   It is run once to count the pages it reads, then 20 more times to time it. */
DECLARE @UserID   INT  = 500;
DECLARE @FromDate DATE = DATEADD(DAY, -90, CAST(GETDATE() AS DATE));
DECLARE @Income   DECIMAL(18,2), @Expense DECIMAL(18,2);
DECLARE @Start    DATETIME2(7), @i INT;
DECLARE @ReadsBefore BIGINT;
DECLARE @PagesWithout BIGINT, @PagesWith BIGINT;
DECLARE @MsWithout DECIMAL(12,1), @MsWith DECIMAL(12,1);

PRINT 'Running the query WITHOUT the index (clustered index scan: every row is read)...';

SET @ReadsBefore = (SELECT logical_reads FROM sys.dm_exec_requests WHERE session_id = @@SPID);

SELECT @Income  = SUM(CASE WHEN TransactionType = 'Income'  THEN Amount ELSE 0 END),
       @Expense = SUM(CASE WHEN TransactionType = 'Expense' THEN Amount ELSE 0 END)
FROM dbo.TransactionsPerf
WHERE UserID = @UserID AND TransactionDate >= @FromDate;

SET @PagesWithout = (SELECT logical_reads FROM sys.dm_exec_requests WHERE session_id = @@SPID) - @ReadsBefore;

SET @i = 0;
SET @Start = SYSDATETIME();
WHILE @i < 20
BEGIN
    SELECT @Income  = SUM(CASE WHEN TransactionType = 'Income'  THEN Amount ELSE 0 END),
           @Expense = SUM(CASE WHEN TransactionType = 'Expense' THEN Amount ELSE 0 END)
    FROM dbo.TransactionsPerf
    WHERE UserID = @UserID AND TransactionDate >= @FromDate;
    SET @i += 1;
END;
SET @MsWithout = DATEDIFF(MICROSECOND, @Start, SYSDATETIME()) / 1000.0;

/* ---- 3. create the same index the real Transactions table has ---- */
PRINT 'Creating the index...';

CREATE NONCLUSTERED INDEX IX_TransactionsPerf_User_Date
    ON dbo.TransactionsPerf (UserID, TransactionDate)
    INCLUDE (Amount, TransactionType);

PRINT 'Running the query WITH the index (index seek: only this user''s rows are read)...';

SET @ReadsBefore = (SELECT logical_reads FROM sys.dm_exec_requests WHERE session_id = @@SPID);

SELECT @Income  = SUM(CASE WHEN TransactionType = 'Income'  THEN Amount ELSE 0 END),
       @Expense = SUM(CASE WHEN TransactionType = 'Expense' THEN Amount ELSE 0 END)
FROM dbo.TransactionsPerf
WHERE UserID = @UserID AND TransactionDate >= @FromDate;

SET @PagesWith = (SELECT logical_reads FROM sys.dm_exec_requests WHERE session_id = @@SPID) - @ReadsBefore;

SET @i = 0;
SET @Start = SYSDATETIME();
WHILE @i < 20
BEGIN
    SELECT @Income  = SUM(CASE WHEN TransactionType = 'Income'  THEN Amount ELSE 0 END),
           @Expense = SUM(CASE WHEN TransactionType = 'Expense' THEN Amount ELSE 0 END)
    FROM dbo.TransactionsPerf
    WHERE UserID = @UserID AND TransactionDate >= @FromDate;
    SET @i += 1;
END;
SET @MsWith = DATEDIFF(MICROSECOND, @Start, SYSDATETIME()) / 1000.0;

/* ---- 4. result: pages read (1 page = 8 KB) and time for 20 runs ----
   The page counts include a few pages read by the measurement itself. */
SELECT 'Without index' AS Test, @PagesWithout AS PagesReadPerRun, @MsWithout AS MillisecondsFor20Runs
UNION ALL
SELECT 'With index', @PagesWith, @MsWith;

SELECT CAST(@PagesWithout * 1.0 / NULLIF(@PagesWith, 0) AS DECIMAL(12,1)) AS TimesFewerPagesRead,
       @Income AS IncomeFound, @Expense AS ExpenseFound;

-- Size of the table and of the index, in pages (1 page = 8 KB)
SELECT i.name AS IndexName, i.type_desc AS IndexType, SUM(ps.used_page_count) AS Pages
FROM sys.dm_db_partition_stats ps
JOIN sys.indexes i ON i.object_id = ps.object_id AND i.index_id = ps.index_id
WHERE ps.object_id = OBJECT_ID('dbo.TransactionsPerf')
GROUP BY i.name, i.type_desc;
GO

-- When you have finished the demo you can remove the test table:
-- DROP TABLE dbo.TransactionsPerf;
