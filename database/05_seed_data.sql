/* =====================================================================
   05_seed_data.sql  -  demo user with six months of sample data
   Run after 04_triggers.sql. Safe to run again: it rebuilds the demo user.

   Demo login for the website:
       Email:    demo@expense.local
       Password: Demo@1234

   The rows are inserted directly so the triggers do the work:
   balances, budget alerts and audit rows below are all produced by
   trg_UpdateBalance, trg_CheckBudget / usp_SetBudget and trg_AuditTransaction.
   Dates are relative to today, so the dashboard always shows recent data.
   ===================================================================== */
USE ExpenseBudgetDB;
GO
SET NOCOUNT ON;

DECLARE @Email VARCHAR(150) = 'demo@expense.local';
-- bcrypt hash of the password Demo@1234 (created with bcryptjs, 10 rounds)
DECLARE @PasswordHash VARCHAR(100) = '$2a$10$wzbGNnQTcmUY/TAffZ.WOOrPm6.Z8p3ETa2OzRZZYkylo3k44B21C';

/* ---- 1. remove the old demo user, if any ---- */
DECLARE @OldUserID INT = (SELECT UserID FROM dbo.Users WHERE Email = @Email);

IF @OldUserID IS NOT NULL
BEGIN
    DELETE FROM dbo.Budgets      WHERE UserID = @OldUserID;   -- alerts go with them (ON DELETE CASCADE)
    DELETE FROM dbo.Transactions WHERE UserID = @OldUserID;   -- triggers reset balances and write audit rows
    DELETE FROM dbo.AuditLog     WHERE UserID = @OldUserID;
    DELETE FROM dbo.Accounts     WHERE UserID = @OldUserID;
    DELETE FROM dbo.Categories   WHERE UserID = @OldUserID;
    DELETE FROM dbo.Users        WHERE UserID = @OldUserID;
END;

/* ---- 2. create the user (also creates the Cash account and default categories) ---- */
EXEC dbo.usp_RegisterUser @FullName = N'Demo User', @Email = @Email, @PasswordHash = @PasswordHash;

DECLARE @UserID INT = (SELECT UserID FROM dbo.Users WHERE Email = @Email);

INSERT INTO dbo.Accounts (UserID, AccountName, AccountType, Balance)
VALUES (@UserID, N'Bank Account',  'Bank',   0),
       (@UserID, N'Mobile Wallet', 'Wallet', 0);

DECLARE @Cash   INT = (SELECT AccountID FROM dbo.Accounts WHERE UserID = @UserID AND AccountName = N'Cash');
DECLARE @Bank   INT = (SELECT AccountID FROM dbo.Accounts WHERE UserID = @UserID AND AccountName = N'Bank Account');
DECLARE @Wallet INT = (SELECT AccountID FROM dbo.Accounts WHERE UserID = @UserID AND AccountName = N'Mobile Wallet');

DECLARE @Salary    INT = (SELECT CategoryID FROM dbo.Categories WHERE UserID = @UserID AND CategoryName = N'Salary');
DECLARE @Freelance INT = (SELECT CategoryID FROM dbo.Categories WHERE UserID = @UserID AND CategoryName = N'Freelance');
DECLARE @Food      INT = (SELECT CategoryID FROM dbo.Categories WHERE UserID = @UserID AND CategoryName = N'Food');
DECLARE @Transport INT = (SELECT CategoryID FROM dbo.Categories WHERE UserID = @UserID AND CategoryName = N'Transport');
DECLARE @Bills     INT = (SELECT CategoryID FROM dbo.Categories WHERE UserID = @UserID AND CategoryName = N'Bills');
DECLARE @Shopping  INT = (SELECT CategoryID FROM dbo.Categories WHERE UserID = @UserID AND CategoryName = N'Shopping');
DECLARE @Health    INT = (SELECT CategoryID FROM dbo.Categories WHERE UserID = @UserID AND CategoryName = N'Health');
DECLARE @Education INT = (SELECT CategoryID FROM dbo.Categories WHERE UserID = @UserID AND CategoryName = N'Education');
DECLARE @Fun       INT = (SELECT CategoryID FROM dbo.Categories WHERE UserID = @UserID AND CategoryName = N'Entertainment');

DECLARE @Today      DATE = CAST(GETDATE() AS DATE);
DECLARE @ThisMonth  DATE = DATEFROMPARTS(YEAR(@Today), MONTH(@Today), 1);
DECLARE @FirstMonth DATE = DATEADD(MONTH, -5, @ThisMonth);        -- six months including this one

/* Helper tables: the six months, and every day from @FirstMonth to today */
DECLARE @Months TABLE (MonthStart DATE PRIMARY KEY, MonthNo INT);
INSERT INTO @Months (MonthStart, MonthNo)
SELECT DATEADD(MONTH, n, @FirstMonth), n
FROM (VALUES (0), (1), (2), (3), (4), (5)) AS x(n);

DECLARE @Days TABLE (TheDate DATE PRIMARY KEY, DayNo INT);
INSERT INTO @Days (TheDate, DayNo)
SELECT DATEADD(DAY, n, @FirstMonth), n
FROM (SELECT TOP (DATEDIFF(DAY, @FirstMonth, @Today) + 1)
             ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS n
      FROM sys.all_objects) AS numbers;

/* ---- 3. income: salary on the 1st, freelance work on the 15th of some months ---- */
INSERT INTO dbo.Transactions (UserID, AccountID, CategoryID, Amount, TransactionType, TransactionDate, Note)
SELECT @UserID, @Bank, @Salary, 85000, 'Income', MonthStart, N'Monthly salary'
FROM @Months
UNION ALL
SELECT @UserID, @Bank, @Freelance, 15000, 'Income', DATEADD(DAY, 14, MonthStart), N'Freelance project'
FROM @Months
WHERE MonthNo % 2 = 0 AND DATEADD(DAY, 14, MonthStart) <= @Today;

/* ---- 4. transfers: move money from the bank to cash and to the wallet each month ---- */
INSERT INTO dbo.Transactions (UserID, AccountID, CategoryID, Amount, TransactionType, TransactionDate, Note)
SELECT @UserID, @Bank,   NULL, 45000, 'TransferOut', MonthStart, N'Cash withdrawal' FROM @Months
UNION ALL
SELECT @UserID, @Cash,   NULL, 45000, 'TransferIn',  MonthStart, N'Cash withdrawal' FROM @Months
UNION ALL
SELECT @UserID, @Bank,   NULL,  8000, 'TransferOut', MonthStart, N'Wallet top-up'   FROM @Months
UNION ALL
SELECT @UserID, @Wallet, NULL,  8000, 'TransferIn',  MonthStart, N'Wallet top-up'   FROM @Months;

/* ---- 5. expenses: one INSERT, the triggers fire once for all rows ---- */
INSERT INTO dbo.Transactions (UserID, AccountID, CategoryID, Amount, TransactionType, TransactionDate, Note)
-- food every day, paid in cash
SELECT @UserID, @Cash, @Food, 450 + ((DayNo * 37) % 11) * 90, 'Expense', TheDate, N'Meals and groceries'
FROM @Days
UNION ALL
-- transport five days a week, paid in cash
SELECT @UserID, @Cash, @Transport, 150 + ((DayNo * 13) % 6) * 70, 'Expense', TheDate, N'Fuel and rides'
FROM @Days
WHERE DayNo % 7 NOT IN (5, 6)
UNION ALL
-- bills on the 5th, from the bank
SELECT @UserID, @Bank, @Bills, 6500 + (MONTH(TheDate) % 3) * 900, 'Expense', TheDate, N'Electricity and internet'
FROM @Days
WHERE DAY(TheDate) = 5
UNION ALL
-- education on the 10th, from the bank
SELECT @UserID, @Bank, @Education, 5000, 'Expense', TheDate, N'Course fee'
FROM @Days
WHERE DAY(TheDate) = 10
UNION ALL
-- shopping every ninth day, from the bank
SELECT @UserID, @Bank, @Shopping, 1800 + ((DayNo * 7) % 5) * 750, 'Expense', TheDate, N'Clothes and household items'
FROM @Days
WHERE DayNo % 9 = 4
UNION ALL
-- entertainment every tenth day, from the wallet
SELECT @UserID, @Wallet, @Fun, 600 + (DayNo % 4) * 300, 'Expense', TheDate, N'Movies and outings'
FROM @Days
WHERE DayNo % 10 = 3
UNION ALL
-- health about once a month, from the bank
SELECT @UserID, @Bank, @Health, 2500, 'Expense', TheDate, N'Pharmacy'
FROM @Days
WHERE DayNo % 31 = 7;

/* ---- 6. budgets for the current month ----
   The limits are set from what is already spent so the demo always shows
   one Warning, one Exceeded and two healthy budgets. usp_SetBudget raises
   the alerts because the money is already spent. */
DECLARE @FoodSpent      DECIMAL(12,2) = ISNULL((SELECT SUM(Amount) FROM dbo.Transactions
                                                WHERE UserID = @UserID AND CategoryID = @Food AND TransactionDate >= @ThisMonth), 0);
DECLARE @TransportSpent DECIMAL(12,2) = ISNULL((SELECT SUM(Amount) FROM dbo.Transactions
                                                WHERE UserID = @UserID AND CategoryID = @Transport AND TransactionDate >= @ThisMonth), 0);

DECLARE @FoodLimit      DECIMAL(12,2) = ROUND(@FoodSpent / 0.88, 0);                                   -- about 88% used: Warning
DECLARE @TransportLimit DECIMAL(12,2) = IIF(@TransportSpent > 0, ROUND(@TransportSpent * 0.9, 0), 8000); -- about 111% used: Exceeded

EXEC dbo.usp_SetBudget @UserID, @Food,      @ThisMonth, @FoodLimit;
EXEC dbo.usp_SetBudget @UserID, @Transport, @ThisMonth, @TransportLimit;
EXEC dbo.usp_SetBudget @UserID, @Bills,     @ThisMonth, 12000;
EXEC dbo.usp_SetBudget @UserID, @Shopping,  @ThisMonth, 15000;

/* ---- 7. one edit and one delete so the audit log is not empty ---- */
DECLARE @EditID   INT = (SELECT TOP (1) TransactionID FROM dbo.Transactions
                         WHERE UserID = @UserID AND CategoryID = @Health ORDER BY TransactionDate DESC);
DECLARE @DeleteID INT = (SELECT TOP (1) TransactionID FROM dbo.Transactions
                         WHERE UserID = @UserID AND CategoryID = @Fun ORDER BY TransactionDate DESC);
DECLARE @EditDate DATE = (SELECT TransactionDate FROM dbo.Transactions WHERE TransactionID = @EditID);

IF @EditID IS NOT NULL
    EXEC dbo.usp_UpdateTransaction @UserID = @UserID, @TransactionID = @EditID, @CategoryID = @Health,
         @Amount = 3200, @TransactionDate = @EditDate, @Note = N'Pharmacy and lab test';

IF @DeleteID IS NOT NULL
    EXEC dbo.usp_DeleteTransaction @UserID = @UserID, @TransactionID = @DeleteID;

/* ---- 8. summary ---- */
SELECT AccountName, AccountType, Balance FROM dbo.Accounts WHERE UserID = @UserID;

SELECT (SELECT COUNT(*) FROM dbo.Transactions WHERE UserID = @UserID) AS Transactions,
       (SELECT COUNT(*) FROM dbo.Budgets      WHERE UserID = @UserID) AS Budgets,
       (SELECT COUNT(*) FROM dbo.Alerts       WHERE UserID = @UserID) AS Alerts,
       (SELECT COUNT(*) FROM dbo.AuditLog     WHERE UserID = @UserID) AS AuditRows;

PRINT 'Demo data loaded. Log in with demo@expense.local / Demo@1234';
GO
