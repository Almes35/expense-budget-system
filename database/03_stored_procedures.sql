/* =====================================================================
   03_stored_procedures.sql  -  all write and report logic
   Run after 02_functions_views.sql.

   Conventions used in every procedure:
     - SET XACT_ABORT ON  : any run-time error rolls the transaction back
     - BEGIN TRY / CATCH  : the CATCH block rolls back and re-raises
     - THROW 5xxxx        : business-rule errors; the API shows the message
   ===================================================================== */
USE ExpenseBudgetDB;
GO

/* ---------------------------------------------------------------------
   usp_RegisterUser
   Creates the user, a default Cash account and default categories
   in ONE transaction: either everything is created or nothing is.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_RegisterUser
    @FullName     NVARCHAR(100),
    @Email        VARCHAR(150),
    @PasswordHash VARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        IF EXISTS (SELECT 1 FROM dbo.Users WHERE Email = @Email)
            THROW 50001, 'An account with this email already exists.', 1;

        BEGIN TRANSACTION;

        INSERT INTO dbo.Users (FullName, Email, PasswordHash)
        VALUES (@FullName, @Email, @PasswordHash);

        DECLARE @UserID INT = SCOPE_IDENTITY();

        INSERT INTO dbo.Accounts (UserID, AccountName, AccountType, Balance)
        VALUES (@UserID, N'Cash', 'Cash', 0);

        INSERT INTO dbo.Categories (UserID, CategoryName, CategoryType)
        VALUES (@UserID, N'Salary',        'Income'),
               (@UserID, N'Freelance',     'Income'),
               (@UserID, N'Other Income',  'Income'),
               (@UserID, N'Food',          'Expense'),
               (@UserID, N'Transport',     'Expense'),
               (@UserID, N'Bills',         'Expense'),
               (@UserID, N'Shopping',      'Expense'),
               (@UserID, N'Health',        'Expense'),
               (@UserID, N'Education',     'Expense'),
               (@UserID, N'Entertainment', 'Expense');

        COMMIT TRANSACTION;

        SELECT @UserID AS UserID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   usp_ChangePassword
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_ChangePassword
    @UserID          INT,
    @NewPasswordHash VARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE dbo.Users
    SET PasswordHash = @NewPasswordHash
    WHERE UserID = @UserID;

    IF @@ROWCOUNT = 0
        THROW 50002, 'User not found.', 1;
END;
GO

/* ---------------------------------------------------------------------
   usp_AddAccount
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_AddAccount
    @UserID         INT,
    @AccountName    NVARCHAR(60),
    @AccountType    VARCHAR(20),
    @OpeningBalance DECIMAL(14,2) = 0
AS
BEGIN
    SET NOCOUNT ON;

    IF @AccountType NOT IN ('Cash', 'Bank', 'Wallet')
        THROW 50010, 'Account type must be Cash, Bank or Wallet.', 1;

    IF @OpeningBalance < 0
        THROW 50011, 'Opening balance cannot be negative.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Accounts WHERE UserID = @UserID AND AccountName = @AccountName)
        THROW 50012, 'You already have an account with this name.', 1;

    INSERT INTO dbo.Accounts (UserID, AccountName, AccountType, Balance)
    VALUES (@UserID, @AccountName, @AccountType, @OpeningBalance);

    SELECT AccountID, AccountName, AccountType, Balance
    FROM dbo.Accounts
    WHERE AccountID = SCOPE_IDENTITY();
END;
GO

/* ---------------------------------------------------------------------
   usp_AddCategory / usp_DeleteCategory
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_AddCategory
    @UserID       INT,
    @CategoryName NVARCHAR(60),
    @CategoryType VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;

    IF @CategoryType NOT IN ('Income', 'Expense')
        THROW 50020, 'Category type must be Income or Expense.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Categories
               WHERE UserID = @UserID AND CategoryName = @CategoryName AND CategoryType = @CategoryType)
        THROW 50021, 'This category already exists.', 1;

    INSERT INTO dbo.Categories (UserID, CategoryName, CategoryType)
    VALUES (@UserID, @CategoryName, @CategoryType);

    SELECT CategoryID, CategoryName, CategoryType
    FROM dbo.Categories
    WHERE CategoryID = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_DeleteCategory
    @UserID     INT,
    @CategoryID INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Categories WHERE CategoryID = @CategoryID AND UserID = @UserID)
        THROW 50022, 'Category not found.', 1;

    -- Referential integrity: a category that is in use cannot be removed
    IF EXISTS (SELECT 1 FROM dbo.Transactions WHERE CategoryID = @CategoryID)
       OR EXISTS (SELECT 1 FROM dbo.Budgets WHERE CategoryID = @CategoryID)
        THROW 50023, 'This category is used by transactions or budgets and cannot be deleted.', 1;

    DELETE FROM dbo.Categories
    WHERE CategoryID = @CategoryID AND UserID = @UserID;
END;
GO

/* ---------------------------------------------------------------------
   usp_AddTransaction
   Adds one income or expense row.
   The account row is read WITH (UPDLOCK) so that two sessions adding
   expenses to the same account at the same time cannot both pass the
   balance check (this prevents the lost update problem).
   The triggers then update the balance, check the budget and so on.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_AddTransaction
    @UserID          INT,
    @AccountID       INT,
    @CategoryID      INT,
    @Amount          DECIMAL(12,2),
    @TransactionType VARCHAR(12),
    @TransactionDate DATE,
    @Note            NVARCHAR(200) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        IF @TransactionType NOT IN ('Income', 'Expense')
            THROW 50030, 'Transaction type must be Income or Expense.', 1;

        IF @Amount IS NULL OR @Amount <= 0
            THROW 50031, 'Amount must be greater than zero.', 1;

        IF @TransactionDate IS NULL
            SET @TransactionDate = CAST(GETDATE() AS DATE);

        IF NOT EXISTS (SELECT 1 FROM dbo.Categories
                       WHERE CategoryID = @CategoryID AND UserID = @UserID AND CategoryType = @TransactionType)
            THROW 50032, 'Choose a category that matches the transaction type.', 1;

        BEGIN TRANSACTION;

        DECLARE @Balance DECIMAL(14,2);

        -- UPDLOCK: take an update lock now and keep it until COMMIT
        SELECT @Balance = Balance
        FROM dbo.Accounts WITH (UPDLOCK, ROWLOCK)
        WHERE AccountID = @AccountID AND UserID = @UserID;

        IF @Balance IS NULL
            THROW 50033, 'Account not found.', 1;

        IF @TransactionType = 'Expense' AND @Balance < @Amount
            THROW 50034, 'Not enough balance in this account for this expense.', 1;

        INSERT INTO dbo.Transactions (UserID, AccountID, CategoryID, Amount, TransactionType, TransactionDate, Note)
        VALUES (@UserID, @AccountID, @CategoryID, @Amount, @TransactionType, @TransactionDate, NULLIF(LTRIM(RTRIM(@Note)), N''));

        DECLARE @TransactionID INT = SCOPE_IDENTITY();

        COMMIT TRANSACTION;

        -- Return the new row id and, for expenses, what is left of the budget
        SELECT @TransactionID AS TransactionID,
               CASE WHEN @TransactionType = 'Expense'
                    THEN dbo.fn_RemainingBudget(@UserID, @CategoryID, @TransactionDate)
               END AS RemainingBudget;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   usp_UpdateTransaction
   Optimistic (timestamp-based) concurrency control:
   the caller sends back the RowVer value it read. If another session
   changed the row in the meantime, RowVer no longer matches, no row is
   updated and the caller is told to reload.
   Pass @RowVer = NULL to skip this check.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_UpdateTransaction
    @UserID          INT,
    @TransactionID   INT,
    @CategoryID      INT,
    @Amount          DECIMAL(12,2),
    @TransactionDate DATE,
    @Note            NVARCHAR(200) = NULL,
    @RowVer          BINARY(8)     = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        DECLARE @Type VARCHAR(12);

        SELECT @Type = TransactionType
        FROM dbo.Transactions
        WHERE TransactionID = @TransactionID AND UserID = @UserID;

        IF @Type IS NULL
            THROW 50040, 'Transaction not found.', 1;

        IF @Type NOT IN ('Income', 'Expense')
            THROW 50041, 'Transfers cannot be edited.', 1;

        IF @Amount IS NULL OR @Amount <= 0
            THROW 50031, 'Amount must be greater than zero.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.Categories
                       WHERE CategoryID = @CategoryID AND UserID = @UserID AND CategoryType = @Type)
            THROW 50032, 'Choose a category that matches the transaction type.', 1;

        BEGIN TRANSACTION;

        UPDATE dbo.Transactions
        SET CategoryID      = @CategoryID,
            Amount          = @Amount,
            TransactionDate = @TransactionDate,
            Note            = NULLIF(LTRIM(RTRIM(@Note)), N'')
        WHERE TransactionID = @TransactionID
          AND UserID = @UserID
          AND (@RowVer IS NULL OR RowVer = @RowVer);     -- the timestamp check

        IF @@ROWCOUNT = 0
            THROW 50042, 'This transaction was changed by another session. Reload the page and try again.', 1;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

        -- The trigger tried to push the account balance below zero
        IF ERROR_NUMBER() = 547 AND ERROR_MESSAGE() LIKE '%CK_Accounts_Balance%'
            THROW 50043, 'This change would make the account balance negative.', 1;

        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   usp_DeleteTransaction
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_DeleteTransaction
    @UserID        INT,
    @TransactionID INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        DECLARE @Type VARCHAR(12);

        SELECT @Type = TransactionType
        FROM dbo.Transactions
        WHERE TransactionID = @TransactionID AND UserID = @UserID;

        IF @Type IS NULL
            THROW 50040, 'Transaction not found.', 1;

        IF @Type NOT IN ('Income', 'Expense')
            THROW 50044, 'Transfers cannot be deleted.', 1;

        BEGIN TRANSACTION;

        DELETE FROM dbo.Transactions
        WHERE TransactionID = @TransactionID AND UserID = @UserID;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

        IF ERROR_NUMBER() = 547 AND ERROR_MESSAGE() LIKE '%CK_Accounts_Balance%'
            THROW 50043, 'This change would make the account balance negative.', 1;

        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   usp_TransferFunds
   Moves money between two accounts of the same user as ONE transaction
   (atomicity): both rows are written, or neither is.

   Deadlock prevention: the two account rows are always locked in the
   same order (lowest AccountID first). Two opposite transfers running
   at the same moment therefore wait for each other instead of
   deadlocking.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_TransferFunds
    @UserID        INT,
    @FromAccountID INT,
    @ToAccountID   INT,
    @Amount        DECIMAL(12,2),
    @Note          NVARCHAR(200) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        IF @FromAccountID = @ToAccountID
            THROW 50050, 'Choose two different accounts.', 1;

        IF @Amount IS NULL OR @Amount <= 0
            THROW 50031, 'Amount must be greater than zero.', 1;

        DECLARE @FirstID  INT = IIF(@FromAccountID < @ToAccountID, @FromAccountID, @ToAccountID);
        DECLARE @SecondID INT = IIF(@FromAccountID < @ToAccountID, @ToAccountID, @FromAccountID);
        DECLARE @FirstBalance  DECIMAL(14,2);
        DECLARE @SecondBalance DECIMAL(14,2);

        BEGIN TRANSACTION;

        -- Lock both rows in a fixed order and hold the locks until COMMIT
        SELECT @FirstBalance = Balance
        FROM dbo.Accounts WITH (UPDLOCK, ROWLOCK)
        WHERE AccountID = @FirstID AND UserID = @UserID;

        SELECT @SecondBalance = Balance
        FROM dbo.Accounts WITH (UPDLOCK, ROWLOCK)
        WHERE AccountID = @SecondID AND UserID = @UserID;

        IF @FirstBalance IS NULL OR @SecondBalance IS NULL
            THROW 50051, 'Account not found.', 1;

        IF IIF(@FromAccountID = @FirstID, @FirstBalance, @SecondBalance) < @Amount
            THROW 50052, 'Not enough balance in the source account. Nothing was transferred.', 1;

        DECLARE @CleanNote NVARCHAR(200) = NULLIF(LTRIM(RTRIM(@Note)), N'');

        INSERT INTO dbo.Transactions (UserID, AccountID, CategoryID, Amount, TransactionType, TransactionDate, Note)
        VALUES (@UserID, @FromAccountID, NULL, @Amount, 'TransferOut', CAST(GETDATE() AS DATE), @CleanNote);

        INSERT INTO dbo.Transactions (UserID, AccountID, CategoryID, Amount, TransactionType, TransactionDate, Note)
        VALUES (@UserID, @ToAccountID, NULL, @Amount, 'TransferIn', CAST(GETDATE() AS DATE), @CleanNote);

        COMMIT TRANSACTION;

        SELECT AccountID, AccountName, Balance
        FROM dbo.Accounts
        WHERE AccountID IN (@FromAccountID, @ToAccountID);
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   usp_SetBudget
   Creates the budget, or changes the limit when it already exists.
   UPDLOCK + HOLDLOCK keeps a second session from inserting the same
   budget between our check and our insert.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_SetBudget
    @UserID      INT,
    @CategoryID  INT,
    @BudgetMonth DATE,
    @LimitAmount DECIMAL(12,2)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        IF @LimitAmount IS NULL OR @LimitAmount <= 0
            THROW 50060, 'Budget limit must be greater than zero.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.Categories
                       WHERE CategoryID = @CategoryID AND UserID = @UserID AND CategoryType = 'Expense')
            THROW 50061, 'Budgets can only be set for your expense categories.', 1;

        -- Always store the first day of the month
        SET @BudgetMonth = DATEFROMPARTS(YEAR(@BudgetMonth), MONTH(@BudgetMonth), 1);

        BEGIN TRANSACTION;

        DECLARE @BudgetID INT;

        SELECT @BudgetID = BudgetID
        FROM dbo.Budgets WITH (UPDLOCK, HOLDLOCK)
        WHERE UserID = @UserID AND CategoryID = @CategoryID AND BudgetMonth = @BudgetMonth;

        IF @BudgetID IS NULL
        BEGIN
            INSERT INTO dbo.Budgets (UserID, CategoryID, BudgetMonth, LimitAmount)
            VALUES (@UserID, @CategoryID, @BudgetMonth, @LimitAmount);

            SET @BudgetID = SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            UPDATE dbo.Budgets
            SET LimitAmount = @LimitAmount
            WHERE BudgetID = @BudgetID;

            -- The limit changed, so old alerts no longer describe the budget
            DELETE FROM dbo.Alerts WHERE BudgetID = @BudgetID;
        END;

        -- Money may already be spent in this category: raise the alert now
        INSERT INTO dbo.Alerts (UserID, BudgetID, AlertType, Message)
        SELECT v.UserID, v.BudgetID, v.BudgetStatus,
               CONCAT(IIF(v.BudgetStatus = 'Exceeded', N'Budget exceeded: ', N'Budget warning: '),
                      CAST(v.PercentUsed AS VARCHAR(20)), N'% of your ', v.CategoryName,
                      N' budget for ', FORMAT(v.BudgetMonth, 'MMMM yyyy'), N' is used (',
                      FORMAT(v.Spent, 'N0'), N' of ', FORMAT(v.LimitAmount, 'N0'), N').')
        FROM dbo.vw_BudgetVsActual v
        WHERE v.BudgetID = @BudgetID
          AND v.BudgetStatus IN ('Warning', 'Exceeded');

        COMMIT TRANSACTION;

        SELECT BudgetID, CategoryID, CategoryName, BudgetMonth, LimitAmount, Spent, Remaining, PercentUsed, BudgetStatus
        FROM dbo.vw_BudgetVsActual
        WHERE BudgetID = @BudgetID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

/* ---------------------------------------------------------------------
   usp_DeleteBudget   (its alerts are removed by ON DELETE CASCADE)
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_DeleteBudget
    @UserID   INT,
    @BudgetID INT
AS
BEGIN
    SET NOCOUNT ON;

    DELETE FROM dbo.Budgets
    WHERE BudgetID = @BudgetID AND UserID = @UserID;

    IF @@ROWCOUNT = 0
        THROW 50062, 'Budget not found.', 1;
END;
GO

/* ---------------------------------------------------------------------
   usp_MarkAlertsRead
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_MarkAlertsRead
    @UserID INT
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE dbo.Alerts
    SET IsRead = 1
    WHERE UserID = @UserID AND IsRead = 0;
END;
GO

/* ---------------------------------------------------------------------
   usp_GetDashboard
   Returns four result sets for the dashboard page:
     1. totals for the current month
     2. the latest transactions
     3. spending per category this month
     4. income and expense for the last six months
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_GetDashboard
    @UserID INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Today      DATE = CAST(GETDATE() AS DATE);
    DECLARE @MonthStart DATE = DATEFROMPARTS(YEAR(@Today), MONTH(@Today), 1);
    DECLARE @MonthEnd   DATE = EOMONTH(@Today);

    -- 1. totals
    SELECT
        @MonthStart AS MonthStart,
        ISNULL((SELECT TotalIncome  FROM dbo.vw_MonthlySummary WHERE UserID = @UserID AND MonthStart = @MonthStart), 0) AS MonthIncome,
        ISNULL((SELECT TotalExpense FROM dbo.vw_MonthlySummary WHERE UserID = @UserID AND MonthStart = @MonthStart), 0) AS MonthExpense,
        ISNULL((SELECT Savings      FROM dbo.vw_MonthlySummary WHERE UserID = @UserID AND MonthStart = @MonthStart), 0) AS MonthSavings,
        ISNULL((SELECT SUM(Balance) FROM dbo.Accounts WHERE UserID = @UserID), 0) AS TotalBalance,
        ISNULL((SELECT SUM(LimitAmount) FROM dbo.vw_BudgetVsActual WHERE UserID = @UserID AND BudgetMonth = @MonthStart), 0) AS BudgetLimit,
        ISNULL((SELECT SUM(Spent)       FROM dbo.vw_BudgetVsActual WHERE UserID = @UserID AND BudgetMonth = @MonthStart), 0) AS BudgetSpent,
        ISNULL((SELECT SUM(Remaining)   FROM dbo.vw_BudgetVsActual WHERE UserID = @UserID AND BudgetMonth = @MonthStart), 0) AS BudgetRemaining,
        (SELECT COUNT(*) FROM dbo.Alerts WHERE UserID = @UserID AND IsRead = 0) AS UnreadAlerts;

    -- 2. latest transactions
    SELECT TOP (8)
           t.TransactionID, t.TransactionDate, t.TransactionType, t.Amount, t.Note,
           a.AccountName, c.CategoryName
    FROM dbo.Transactions t
    JOIN dbo.Accounts a ON a.AccountID = t.AccountID
    LEFT JOIN dbo.Categories c ON c.CategoryID = t.CategoryID
    WHERE t.UserID = @UserID
    ORDER BY t.TransactionDate DESC, t.TransactionID DESC;

    -- 3. spending per category this month (uses the table-valued function)
    SELECT CategoryName, TotalSpent, TransactionCount
    FROM dbo.fn_CategorySpending(@UserID, @MonthStart, @MonthEnd)
    ORDER BY TotalSpent DESC;

    -- 4. last six months (uses the view)
    SELECT MonthStart, TotalIncome, TotalExpense, Savings
    FROM dbo.vw_MonthlySummary
    WHERE UserID = @UserID
      AND MonthStart >= DATEADD(MONTH, -5, @MonthStart)
    ORDER BY MonthStart;
END;
GO

/* ---------------------------------------------------------------------
   usp_GetMonthlyReport
   Returns four result sets for one month:
     1. summary
     2. expense categories ranked with RANK() and share of the total
     3. daily spending with a running total (window function)
     4. income per category
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_GetMonthlyReport
    @UserID INT,
    @Year   INT,
    @Month  INT
AS
BEGIN
    SET NOCOUNT ON;

    IF @Month NOT BETWEEN 1 AND 12 OR @Year NOT BETWEEN 2000 AND 2100
        THROW 50070, 'Choose a valid month and year.', 1;

    DECLARE @MonthStart DATE = DATEFROMPARTS(@Year, @Month, 1);
    DECLARE @MonthEnd   DATE = EOMONTH(@MonthStart);

    -- 1. summary (always one row, even for an empty month)
    SELECT @MonthStart AS MonthStart,
           ISNULL(SUM(CASE WHEN TransactionType = 'Income'  THEN Amount END), 0) AS TotalIncome,
           ISNULL(SUM(CASE WHEN TransactionType = 'Expense' THEN Amount END), 0) AS TotalExpense,
           ISNULL(SUM(CASE WHEN TransactionType = 'Income'  THEN Amount
                           WHEN TransactionType = 'Expense' THEN -Amount END), 0) AS Savings,
           COUNT(CASE WHEN TransactionType IN ('Income', 'Expense') THEN 1 END) AS TransactionCount
    FROM dbo.Transactions
    WHERE UserID = @UserID
      AND TransactionDate BETWEEN @MonthStart AND @MonthEnd;

    -- 2. category ranking
    SELECT CategoryName,
           TotalSpent,
           TransactionCount,
           CAST(RANK() OVER (ORDER BY TotalSpent DESC) AS INT) AS SpendRank,
           CAST(TotalSpent * 100.0 / SUM(TotalSpent) OVER () AS DECIMAL(5,2)) AS PercentOfTotal
    FROM dbo.fn_CategorySpending(@UserID, @MonthStart, @MonthEnd)
    ORDER BY SpendRank, CategoryName;

    -- 3. daily spending and running total
    SELECT TransactionDate,
           SUM(Amount) AS DailyExpense,
           SUM(SUM(Amount)) OVER (ORDER BY TransactionDate
                                  ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS RunningTotal
    FROM dbo.Transactions
    WHERE UserID = @UserID
      AND TransactionType = 'Expense'
      AND TransactionDate BETWEEN @MonthStart AND @MonthEnd
    GROUP BY TransactionDate
    ORDER BY TransactionDate;

    -- 4. income per category
    SELECT c.CategoryName, SUM(t.Amount) AS TotalIncome, COUNT(*) AS TransactionCount
    FROM dbo.Transactions t
    JOIN dbo.Categories c ON c.CategoryID = t.CategoryID
    WHERE t.UserID = @UserID
      AND t.TransactionType = 'Income'
      AND t.TransactionDate BETWEEN @MonthStart AND @MonthEnd
    GROUP BY c.CategoryName
    ORDER BY TotalIncome DESC;
END;
GO

/* ---------------------------------------------------------------------
   usp_GetSpendingTrend
   Month-over-month change using the LAG() window function.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.usp_GetSpendingTrend
    @UserID INT,
    @Months INT = 12
AS
BEGIN
    SET NOCOUNT ON;

    IF @Months IS NULL OR @Months NOT BETWEEN 1 AND 60
        SET @Months = 12;

    DECLARE @ThisMonth DATE = DATEFROMPARTS(YEAR(GETDATE()), MONTH(GETDATE()), 1);

    SELECT MonthStart,
           TotalIncome,
           TotalExpense,
           Savings,
           LAG(TotalExpense) OVER (ORDER BY MonthStart) AS PreviousExpense,
           TotalExpense - LAG(TotalExpense) OVER (ORDER BY MonthStart) AS ExpenseChange,
           CAST((TotalExpense - LAG(TotalExpense) OVER (ORDER BY MonthStart)) * 100.0
                / NULLIF(LAG(TotalExpense) OVER (ORDER BY MonthStart), 0) AS DECIMAL(9,2)) AS ExpenseChangePercent
    FROM dbo.vw_MonthlySummary
    WHERE UserID = @UserID
      AND MonthStart > DATEADD(MONTH, -@Months, @ThisMonth)
    ORDER BY MonthStart;
END;
GO

PRINT 'Stored procedures created.';
GO
