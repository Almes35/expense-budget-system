/* =====================================================================
   08a_concurrency_window_A.sql  -  concurrency control demo, WINDOW A
   Open this file in one SSMS query window and
   08b_concurrency_window_B.sql in a second query window.

   HOW TO USE: select ONE block with the mouse (from its "BLOCK" comment
   to the next one) and press F5. Do not run the whole file.
   Each demo says which window to run first. Start the block in window B
   within a few seconds of starting the block in window A.

   The demos use a small practice table, dbo.DemoAccount, so the real
   data of the application is never changed.
   ===================================================================== */
RAISERROR('Select one block and press F5. Do not run the whole file.', 16, 1);
RETURN;


-- ============ BLOCK A0: SETUP (run once, and again to reset the balances) ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
DROP TABLE IF EXISTS dbo.DemoAccount;
CREATE TABLE dbo.DemoAccount (
    AccountID INT           NOT NULL PRIMARY KEY,
    OwnerName VARCHAR(20)   NOT NULL,
    Balance   DECIMAL(12,2) NOT NULL,
    RowVer    ROWVERSION    NOT NULL
);
INSERT INTO dbo.DemoAccount (AccountID, OwnerName, Balance) VALUES (1, 'Ali', 1000), (2, 'Sara', 1000);
SELECT AccountID, OwnerName, Balance FROM dbo.DemoAccount;


/* ---------------------------------------------------------------------
   DEMO 1: LOST UPDATE
   A withdraws 100 and B withdraws 200 from account 1 (balance 1000).
   Correct result: 700. Both read 1000 first, so one withdrawal is lost.
   Run A1, then B1 at once. Wait until both finish, then run A-CHECK.
   --------------------------------------------------------------------- */
-- ============ BLOCK A1: lost update (the problem) ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
BEGIN TRANSACTION;
    DECLARE @BalanceA1 DECIMAL(12,2);
    SELECT @BalanceA1 = Balance FROM dbo.DemoAccount WHERE AccountID = 1;       -- read
    WAITFOR DELAY '00:00:08';                                                   -- "thinking time"
    UPDATE dbo.DemoAccount SET Balance = @BalanceA1 - 100 WHERE AccountID = 1;  -- write
COMMIT TRANSACTION;
PRINT 'A1 finished: withdrew 100.';


-- ============ BLOCK A-CHECK: look at the balances ============
USE ExpenseBudgetDB;
SELECT AccountID, OwnerName, Balance FROM dbo.DemoAccount;


/* ---------------------------------------------------------------------
   DEMO 1 FIX: the same withdrawals with an UPDATE LOCK.
   UPDLOCK makes the second reader wait until the first one commits,
   so it reads the new balance. Result: 700.
   Run A0 (reset), then A2, then B2 at once, then A-CHECK.
   --------------------------------------------------------------------- */
-- ============ BLOCK A2: lost update prevented with UPDLOCK ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
BEGIN TRANSACTION;
    DECLARE @BalanceA2 DECIMAL(12,2);
    SELECT @BalanceA2 = Balance FROM dbo.DemoAccount WITH (UPDLOCK) WHERE AccountID = 1;
    WAITFOR DELAY '00:00:08';
    UPDATE dbo.DemoAccount SET Balance = @BalanceA2 - 100 WHERE AccountID = 1;
COMMIT TRANSACTION;
PRINT 'A2 finished: withdrew 100.';


/* ---------------------------------------------------------------------
   DEMO 2: DIRTY READ
   A changes a balance and then rolls back. With READ UNCOMMITTED,
   B sees the value that never really existed.
   Run A0 (reset), then A3, then B3 at once (dirty read) or B4 (fixed).
   --------------------------------------------------------------------- */
-- ============ BLOCK A3: change a balance, wait, then ROLLBACK ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
BEGIN TRANSACTION;
    UPDATE dbo.DemoAccount SET Balance = Balance - 500 WHERE AccountID = 1;     -- exclusive lock on the row
    WAITFOR DELAY '00:00:10';
ROLLBACK TRANSACTION;                                                           -- the change is undone
PRINT 'A3 finished: the withdrawal of 500 was rolled back.';


/* ---------------------------------------------------------------------
   DEMO 3: UNREPEATABLE READ
   A reads the same row twice in one transaction. B changes it in
   between, so A gets two different answers.
   Run A0 (reset), then A5, then B5 at once.
   For the fix run A0, then A6, then B5: B now waits until A commits.
   --------------------------------------------------------------------- */
-- ============ BLOCK A5: unrepeatable read (READ COMMITTED) ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
BEGIN TRANSACTION;
    SELECT 'first read'  AS ReadNo, Balance FROM dbo.DemoAccount WHERE AccountID = 1;
    WAITFOR DELAY '00:00:08';
    SELECT 'second read' AS ReadNo, Balance FROM dbo.DemoAccount WHERE AccountID = 1;
COMMIT TRANSACTION;


-- ============ BLOCK A6: fixed with REPEATABLE READ ============
-- Shared locks are now kept until COMMIT (strict two-phase locking for reads).
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
BEGIN TRANSACTION;
    SELECT 'first read'  AS ReadNo, Balance FROM dbo.DemoAccount WHERE AccountID = 1;
    WAITFOR DELAY '00:00:08';
    SELECT 'second read' AS ReadNo, Balance FROM dbo.DemoAccount WHERE AccountID = 1;
COMMIT TRANSACTION;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;


/* ---------------------------------------------------------------------
   DEMO 4: SHARED AND EXCLUSIVE LOCKS, AND WHO WAITS FOR WHOM
   Run A7. The transaction stays open on purpose.
   Then run B7: it waits, because a shared (S) lock is not compatible
   with A's exclusive (X) lock.
   Then run A8 to see the waiting session, and A9 to release the lock.
   --------------------------------------------------------------------- */
-- ============ BLOCK A7: take an exclusive lock and keep it ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
BEGIN TRANSACTION;
UPDATE dbo.DemoAccount SET Balance = Balance + 1 WHERE AccountID = 1;
-- Locks held by this session: X on the row (KEY), IX on the page and the table
SELECT resource_type, request_mode, request_status
FROM sys.dm_tran_locks
WHERE request_session_id = @@SPID AND resource_database_id = DB_ID()
ORDER BY resource_type;


-- ============ BLOCK A8: one edge of the wait-for graph ============
-- Each row means: session_id is waiting for blocking_session_id.
SELECT session_id, blocking_session_id, wait_type, wait_time AS wait_ms, wait_resource
FROM sys.dm_exec_requests
WHERE blocking_session_id <> 0;


-- ============ BLOCK A9: release the lock (window B continues) ============
IF @@TRANCOUNT > 0 ROLLBACK;
PRINT 'A9: lock released.';


/* ---------------------------------------------------------------------
   DEMO 5: DEADLOCK
   A locks account 1 then wants account 2.
   B locks account 2 then wants account 1.
   Each waits for the other: a cycle in the wait-for graph.
   SQL Server detects the cycle, chooses one session as the victim and
   rolls it back with error 1205.
   Run A0 (reset), then A10, then B10 at once.
   --------------------------------------------------------------------- */
-- ============ BLOCK A10: deadlock, part 1 ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
BEGIN TRANSACTION;
    UPDATE dbo.DemoAccount SET Balance = Balance - 10 WHERE AccountID = 1;
    WAITFOR DELAY '00:00:06';
    UPDATE dbo.DemoAccount SET Balance = Balance + 10 WHERE AccountID = 2;
COMMIT TRANSACTION;
PRINT 'A10 finished without being the deadlock victim.';


/* ---------------------------------------------------------------------
   DEMO 5 FIX: DEADLOCK PREVENTION BY LOCK ORDERING
   Both sessions now lock account 1 first and account 2 second, so no
   cycle can form. This is the rule usp_TransferFunds follows.
   Run A0 (reset), then A11, then B11 at once. Both finish.
   --------------------------------------------------------------------- */
-- ============ BLOCK A11: same order in both windows ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
BEGIN TRANSACTION;
    UPDATE dbo.DemoAccount SET Balance = Balance - 10 WHERE AccountID = 1;
    WAITFOR DELAY '00:00:06';
    UPDATE dbo.DemoAccount SET Balance = Balance + 10 WHERE AccountID = 2;
COMMIT TRANSACTION;
PRINT 'A11 finished.';


/* ---------------------------------------------------------------------
   DEMO 6: TIMESTAMP-BASED (OPTIMISTIC) CONCURRENCY CONTROL
   No locks are held while the user is "editing". Each row carries a
   ROWVERSION value that changes on every update. A session may only
   write if the row still has the version it read.
   This is how usp_UpdateTransaction protects edits in the application.
   Run A0 (reset), then A12, then B12 at once.
   --------------------------------------------------------------------- */
-- ============ BLOCK A12: read, wait, write only if the version is unchanged ============
USE ExpenseBudgetDB;
IF @@TRANCOUNT > 0 ROLLBACK;
DECLARE @VersionA12 BINARY(8), @BalanceA12 DECIMAL(12,2);
SELECT @VersionA12 = RowVer, @BalanceA12 = Balance FROM dbo.DemoAccount WHERE AccountID = 1;
WAITFOR DELAY '00:00:08';                                    -- the user is editing; no lock is held
UPDATE dbo.DemoAccount
SET Balance = @BalanceA12 - 100
WHERE AccountID = 1 AND RowVer = @VersionA12;                -- timestamp check
IF @@ROWCOUNT = 0
    PRINT 'A12: REJECTED. The row was changed by another session after it was read.';
ELSE
    PRINT 'A12: saved.';
