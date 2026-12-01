/* =====================================================================
   04_triggers.sql  -  three triggers on the Transactions table
   Run after 03_stored_procedures.sql.

   Inside a trigger, the virtual tables "inserted" and "deleted" hold the
   new and old versions of the affected rows. All three triggers are
   set-based, so they also work when many rows change in one statement.
   A trigger runs inside the transaction of the statement that fired it:
   if the trigger fails, the whole statement is rolled back.
   ===================================================================== */
USE ExpenseBudgetDB;
GO

/* ---------------------------------------------------------------------
   trg_UpdateBalance
   Keeps Accounts.Balance correct after every insert, update or delete.
   Income and TransferIn add money; Expense and TransferOut remove it.
   If the new balance would be negative, the CHECK constraint on
   Accounts fails and the original statement is rolled back.
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.trg_UpdateBalance
ON dbo.Transactions
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    WITH Changes AS (
        -- new rows: apply their effect
        SELECT AccountID,
               CASE WHEN TransactionType IN ('Income', 'TransferIn') THEN Amount ELSE -Amount END AS Delta
        FROM inserted
        UNION ALL
        -- old rows: undo their effect
        SELECT AccountID,
               CASE WHEN TransactionType IN ('Income', 'TransferIn') THEN -Amount ELSE Amount END AS Delta
        FROM deleted
    ),
    NetChange AS (
        SELECT AccountID, SUM(Delta) AS Net
        FROM Changes
        GROUP BY AccountID
    )
    UPDATE a
    SET a.Balance = a.Balance + n.Net
    FROM dbo.Accounts a
    JOIN NetChange n ON n.AccountID = a.AccountID
    WHERE n.Net <> 0;
END;
GO

/* ---------------------------------------------------------------------
   trg_CheckBudget
   After an expense is inserted or changed, compares the month's
   spending with the budget and writes an alert at 80% (Warning) and at
   100% (Exceeded). Each alert is written once per budget.
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.trg_CheckBudget
ON dbo.Transactions
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted WHERE TransactionType = 'Expense')
        RETURN;

    INSERT INTO dbo.Alerts (UserID, BudgetID, AlertType, Message)
    SELECT v.UserID, v.BudgetID, v.BudgetStatus,
           CONCAT(IIF(v.BudgetStatus = 'Exceeded', N'Budget exceeded: ', N'Budget warning: '),
                  CAST(v.PercentUsed AS VARCHAR(20)), N'% of your ', v.CategoryName,
                  N' budget for ', FORMAT(v.BudgetMonth, 'MMMM yyyy'), N' is used (',
                  FORMAT(v.Spent, 'N0'), N' of ', FORMAT(v.LimitAmount, 'N0'), N').')
    FROM dbo.vw_BudgetVsActual v
    WHERE v.BudgetStatus IN ('Warning', 'Exceeded')
      -- only budgets touched by the rows that were just written
      AND EXISTS (SELECT 1
                  FROM inserted i
                  WHERE i.TransactionType = 'Expense'
                    AND i.UserID = v.UserID
                    AND i.CategoryID = v.CategoryID
                    AND i.TransactionDate >= v.BudgetMonth
                    AND i.TransactionDate <  DATEADD(MONTH, 1, v.BudgetMonth))
      -- and only if this alert was not raised before
      AND NOT EXISTS (SELECT 1
                      FROM dbo.Alerts al
                      WHERE al.BudgetID = v.BudgetID
                        AND al.AlertType = v.BudgetStatus);
END;
GO

/* ---------------------------------------------------------------------
   trg_AuditTransaction
   Writes one AuditLog row for every transaction that is changed or
   deleted, with the old and new amount.
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.trg_AuditTransaction
ON dbo.Transactions
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1 FROM inserted)
    BEGIN
        -- UPDATE: both "deleted" (old) and "inserted" (new) have the row
        INSERT INTO dbo.AuditLog (TransactionID, UserID, ActionType, OldAmount, NewAmount, Details)
        SELECT d.TransactionID, d.UserID, 'UPDATE', d.Amount, i.Amount,
               NULLIF(RTRIM(CONCAT(
                   CASE WHEN d.Amount <> i.Amount THEN N'Amount changed. ' END,
                   CASE WHEN d.TransactionDate <> i.TransactionDate
                        THEN CONCAT(N'Date ', CONVERT(VARCHAR(10), d.TransactionDate, 23),
                                    N' to ', CONVERT(VARCHAR(10), i.TransactionDate, 23), N'. ') END,
                   CASE WHEN ISNULL(d.CategoryID, 0) <> ISNULL(i.CategoryID, 0) THEN N'Category changed. ' END,
                   CASE WHEN ISNULL(d.Note, N'') <> ISNULL(i.Note, N'') THEN N'Note changed. ' END
               )), N'')
        FROM deleted d
        JOIN inserted i ON i.TransactionID = d.TransactionID;
    END
    ELSE
    BEGIN
        -- DELETE: only "deleted" has the row
        INSERT INTO dbo.AuditLog (TransactionID, UserID, ActionType, OldAmount, NewAmount, Details)
        SELECT d.TransactionID, d.UserID, 'DELETE', d.Amount, NULL,
               CONCAT(d.TransactionType, N' dated ', CONVERT(VARCHAR(10), d.TransactionDate, 23),
                      N' was deleted', IIF(d.Note IS NULL, N'.', CONCAT(N' (', d.Note, N').')))
        FROM deleted d;
    END;
END;
GO

PRINT 'Triggers created.';
GO
