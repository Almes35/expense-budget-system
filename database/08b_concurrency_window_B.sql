/* =====================================================================
   08b_concurrency_window_B.sql  -  concurrency control demo, WINDOW B
   Open this file in a SECOND SSMS query window.
   Instructions for each demo are in 08a_concurrency_window_A.sql.

   Select ONE block and press F5. Do not run the whole file.
   ===================================================================== */
RAISERROR('Select one block and press F5. Do not run the whole file.', 16, 1);
RETURN;


-- ============ BLOCK B1: lost update (the problem) ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
BEGIN TRANSACTION;
    DECLARE @BalanceB1 DECIMAL(12,2);
    SELECT @BalanceB1 = Balance FROM dbo.DemoAccount WHERE AccountID = 1;       -- also reads 1000
    WAITFOR DELAY '00:00:08';
    UPDATE dbo.DemoAccount SET Balance = @BalanceB1 - 200 WHERE AccountID = 1;  -- overwrites A's result
COMMIT TRANSACTION;
PRINT 'B1 finished: withdrew 200.';
SELECT AccountID, OwnerName, Balance FROM dbo.DemoAccount;                      -- 800: A's 100 is lost


-- ============ BLOCK B2: lost update prevented with UPDLOCK ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
BEGIN TRANSACTION;
    DECLARE @BalanceB2 DECIMAL(12,2);
    SELECT @BalanceB2 = Balance FROM dbo.DemoAccount WITH (UPDLOCK) WHERE AccountID = 1;   -- waits for A
    WAITFOR DELAY '00:00:02';
    UPDATE dbo.DemoAccount SET Balance = @BalanceB2 - 200 WHERE AccountID = 1;
COMMIT TRANSACTION;
PRINT 'B2 finished: withdrew 200.';
SELECT AccountID, OwnerName, Balance FROM dbo.DemoAccount;                      -- 700: correct


-- ============ BLOCK B3: dirty read (READ UNCOMMITTED) ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT 'dirty read' AS ReadKind, Balance FROM dbo.DemoAccount WHERE AccountID = 1;   -- 500: never committed
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;


-- ============ BLOCK B4: no dirty read (READ COMMITTED) ============
-- This SELECT waits until window A finishes, then shows the real value.
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT 'committed read' AS ReadKind, Balance FROM dbo.DemoAccount WHERE AccountID = 1;   -- 1000


-- ============ BLOCK B5: change the row while window A is between its two reads ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
UPDATE dbo.DemoAccount SET Balance = Balance - 300 WHERE AccountID = 1;
PRINT 'B5 finished: withdrew 300.';


-- ============ BLOCK B7: try to read the row window A has locked ============
-- Waits until window A runs block A9.
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT AccountID, OwnerName, Balance FROM dbo.DemoAccount WHERE AccountID = 1;


-- ============ BLOCK B10: deadlock, part 2 (opposite order) ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
BEGIN TRANSACTION;
    UPDATE dbo.DemoAccount SET Balance = Balance - 10 WHERE AccountID = 2;
    WAITFOR DELAY '00:00:06';
    UPDATE dbo.DemoAccount SET Balance = Balance + 10 WHERE AccountID = 1;
COMMIT TRANSACTION;
PRINT 'B10 finished without being the deadlock victim.';


-- ============ BLOCK B11: same order as window A (no deadlock) ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
BEGIN TRANSACTION;
    UPDATE dbo.DemoAccount SET Balance = Balance - 10 WHERE AccountID = 1;      -- waits for A here
    WAITFOR DELAY '00:00:02';
    UPDATE dbo.DemoAccount SET Balance = Balance + 10 WHERE AccountID = 2;
COMMIT TRANSACTION;
PRINT 'B11 finished.';


-- ============ BLOCK B12: change the row while window A is "editing" ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
UPDATE dbo.DemoAccount SET Balance = Balance - 200 WHERE AccountID = 1;         -- RowVer changes
PRINT 'B12: saved first.';
