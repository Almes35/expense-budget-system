/* =====================================================================
   09_recovery_demo.sql  -  transaction recovery and log-based recovery
   Optional demo. Run in SSMS as an administrator, after 05_seed_data.sql.
   You can run the whole file (F5) and read the results top to bottom,
   or select one part at a time.

   Parts:
     1. Atomicity: a failed transfer changes nothing
     2. A failure in the middle of a transaction is undone (rollback)
     3. Savepoints: undo part of a transaction
     4. Write-ahead logging: reading the transaction log
     5. Checkpoints
   ===================================================================== */
USE ExpenseBudgetDB;
GO
SET NOCOUNT ON;

DECLARE @UserID INT = (SELECT UserID FROM dbo.Users WHERE Email = 'demo@expense.local');
IF @UserID IS NULL
    RAISERROR('Run 05_seed_data.sql first: the demo user is missing.', 16, 1);
GO

/* ---------------------------------------------------------------------
   PART 1  Atomicity through the stored procedure
   usp_TransferFunds is asked to move more money than the account holds.
   The procedure raises an error and rolls back: both balances stay the
   same and no half-finished transfer row exists.
   --------------------------------------------------------------------- */
PRINT '===== PART 1: a failed transfer changes nothing =====';

DECLARE @UserID INT = (SELECT UserID FROM dbo.Users WHERE Email = 'demo@expense.local');
DECLARE @Cash   INT = (SELECT AccountID FROM dbo.Accounts WHERE UserID = @UserID AND AccountName = N'Cash');
DECLARE @Bank   INT = (SELECT AccountID FROM dbo.Accounts WHERE UserID = @UserID AND AccountName = N'Bank Account');
DECLARE @RowsBefore INT = (SELECT COUNT(*) FROM dbo.Transactions WHERE UserID = @UserID);

SELECT 'before' AS Moment, AccountName, Balance FROM dbo.Accounts WHERE AccountID IN (@Cash, @Bank);

BEGIN TRY
    EXEC dbo.usp_TransferFunds @UserID = @UserID, @FromAccountID = @Cash, @ToAccountID = @Bank,
                               @Amount = 99999999, @Note = N'Too large on purpose';
END TRY
BEGIN CATCH
    PRINT CONCAT('Error ', ERROR_NUMBER(), ': ', ERROR_MESSAGE());
END CATCH;

SELECT 'after' AS Moment, AccountName, Balance FROM dbo.Accounts WHERE AccountID IN (@Cash, @Bank);

SELECT @RowsBefore AS TransactionRowsBefore,
       (SELECT COUNT(*) FROM dbo.Transactions WHERE UserID = @UserID) AS TransactionRowsAfter;
GO

/* ---------------------------------------------------------------------
   PART 2  A failure in the middle of a transaction
   The first half of a transfer is written (money leaves the bank
   account), then a run-time error happens before the second half.
   SET XACT_ABORT ON + ROLLBACK undo the first half: this is transaction
   recovery (UNDO) using the before-images kept in the log.
   --------------------------------------------------------------------- */
PRINT '';
PRINT '===== PART 2: failure between the two halves of a transfer =====';

DECLARE @UserID INT = (SELECT UserID FROM dbo.Users WHERE Email = 'demo@expense.local');
DECLARE @Cash   INT = (SELECT AccountID FROM dbo.Accounts WHERE UserID = @UserID AND AccountName = N'Cash');
DECLARE @Bank   INT = (SELECT AccountID FROM dbo.Accounts WHERE UserID = @UserID AND AccountName = N'Bank Account');
DECLARE @Crash  INT;

SELECT 'before' AS Moment, AccountName, Balance FROM dbo.Accounts WHERE AccountID IN (@Cash, @Bank);

SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;

    INSERT INTO dbo.Transactions (UserID, AccountID, CategoryID, Amount, TransactionType, Note)
    VALUES (@UserID, @Bank, NULL, 1000, 'TransferOut', N'Half-finished transfer');

    -- the trigger has already reduced the bank balance inside this transaction
    SELECT 'inside the transaction' AS Moment, AccountName, Balance
    FROM dbo.Accounts WHERE AccountID IN (@Cash, @Bank);

    SET @Crash = 1 / 0;       -- simulated failure before the second half

    INSERT INTO dbo.Transactions (UserID, AccountID, CategoryID, Amount, TransactionType, Note)
    VALUES (@UserID, @Cash, NULL, 1000, 'TransferIn', N'Half-finished transfer');

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    PRINT CONCAT('Error ', ERROR_NUMBER(), ': ', ERROR_MESSAGE(), ' -> rolling back');
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
SET XACT_ABORT OFF;

SELECT 'after rollback' AS Moment, AccountName, Balance FROM dbo.Accounts WHERE AccountID IN (@Cash, @Bank);
GO

/* ---------------------------------------------------------------------
   PART 3  Savepoints
   SAVE TRANSACTION marks a point inside a transaction. ROLLBACK to that
   point undoes only the work done after it; the earlier work can still
   be committed.
   --------------------------------------------------------------------- */
PRINT '';
PRINT '===== PART 3: savepoints =====';

DROP TABLE IF EXISTS dbo.RecoveryDemo;
CREATE TABLE dbo.RecoveryDemo (StepNo INT NOT NULL PRIMARY KEY, Description VARCHAR(50) NOT NULL);

BEGIN TRANSACTION;
    INSERT INTO dbo.RecoveryDemo VALUES (1, 'kept: written before the savepoint');
    SAVE TRANSACTION AfterStep1;
    INSERT INTO dbo.RecoveryDemo VALUES (2, 'undone: written after the savepoint');
    INSERT INTO dbo.RecoveryDemo VALUES (3, 'undone: written after the savepoint');
    ROLLBACK TRANSACTION AfterStep1;        -- undo steps 2 and 3 only
    INSERT INTO dbo.RecoveryDemo VALUES (4, 'kept: written after the partial rollback');
COMMIT TRANSACTION;

SELECT StepNo, Description FROM dbo.RecoveryDemo ORDER BY StepNo;      -- rows 1 and 4
GO

/* ---------------------------------------------------------------------
   PART 4  Write-ahead logging (WAL)
   Before a change reaches the data file, SQL Server writes a log record
   describing it. fn_dblog reads the transaction log (it is an
   undocumented function, used here only for learning).

   Look at the Operation column:
     LOP_BEGIN_XACT   the transaction starts
     LOP_INSERT_ROWS / LOP_MODIFY_ROW   the change, with before and after images
     LOP_COMMIT_XACT  the transaction is committed  -> REDO after a crash
     LOP_ABORT_XACT   the transaction was rolled back -> its changes were UNDONE
   SQL Server uses immediate modification: changes may reach the data
   file before COMMIT, which is why the log must be able to undo them.
   --------------------------------------------------------------------- */
PRINT '';
PRINT '===== PART 4: the transaction log =====';

CHECKPOINT;       -- start from a short log so the new records are easy to find

BEGIN TRANSACTION WAL_Committed;
    UPDATE dbo.RecoveryDemo SET Description = 'changed and committed' WHERE StepNo = 1;
COMMIT TRANSACTION;

BEGIN TRANSACTION WAL_RolledBack;
    UPDATE dbo.RecoveryDemo SET Description = 'changed then rolled back' WHERE StepNo = 4;
ROLLBACK TRANSACTION;

SELECT [Current LSN], Operation, [Transaction ID], [Transaction Name], AllocUnitName
FROM fn_dblog(NULL, NULL)
WHERE [Transaction ID] IN (SELECT [Transaction ID]
                           FROM fn_dblog(NULL, NULL)
                           WHERE [Transaction Name] IN ('WAL_Committed', 'WAL_RolledBack'))
ORDER BY [Current LSN];

SELECT StepNo, Description FROM dbo.RecoveryDemo ORDER BY StepNo;      -- row 4 is unchanged
GO

/* ---------------------------------------------------------------------
   PART 5  Checkpoints
   A checkpoint writes all changed ("dirty") pages from memory to the
   data file and records that fact in the log. After a crash, recovery
   only has to start from the last checkpoint instead of reading the
   whole log: committed work after it is redone, uncommitted work undone.
   --------------------------------------------------------------------- */
PRINT '';
PRINT '===== PART 5: checkpoint =====';

CHECKPOINT;

SELECT TOP (4) [Current LSN], Operation, [Checkpoint Begin], [Checkpoint End]
FROM fn_dblog(NULL, NULL)
WHERE Operation IN ('LOP_BEGIN_CKPT', 'LOP_END_CKPT')
ORDER BY [Current LSN] DESC;

-- The recovery model decides how long log records are kept
SELECT name AS DatabaseName, recovery_model_desc AS RecoveryModel, log_reuse_wait_desc AS LogReuseWait
FROM sys.databases
WHERE name = 'ExpenseBudgetDB';
GO

DROP TABLE IF EXISTS dbo.RecoveryDemo;
PRINT '';
PRINT 'Recovery demo finished.';
GO
