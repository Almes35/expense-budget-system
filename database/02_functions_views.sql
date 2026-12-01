/* =====================================================================
   02_functions_views.sql  -  user-defined functions and views
   Run after 01_schema.sql.
   ===================================================================== */
USE ExpenseBudgetDB;
GO

/* ---------------------------------------------------------------------
   Scalar function: money left in one category budget for one month.
   Returns NULL when no budget is set for that category and month.
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION dbo.fn_RemainingBudget
(
    @UserID      INT,
    @CategoryID  INT,
    @BudgetMonth DATE
)
RETURNS DECIMAL(12,2)
AS
BEGIN
    DECLARE @MonthStart DATE = DATEFROMPARTS(YEAR(@BudgetMonth), MONTH(@BudgetMonth), 1);
    DECLARE @Limit DECIMAL(12,2);
    DECLARE @Spent DECIMAL(12,2);

    SELECT @Limit = LimitAmount
    FROM dbo.Budgets
    WHERE UserID = @UserID AND CategoryID = @CategoryID AND BudgetMonth = @MonthStart;

    IF @Limit IS NULL
        RETURN NULL;

    SELECT @Spent = ISNULL(SUM(Amount), 0)
    FROM dbo.Transactions
    WHERE UserID = @UserID
      AND CategoryID = @CategoryID
      AND TransactionType = 'Expense'
      AND TransactionDate >= @MonthStart
      AND TransactionDate <  DATEADD(MONTH, 1, @MonthStart);

    RETURN @Limit - @Spent;
END;
GO

/* ---------------------------------------------------------------------
   Inline table-valued function: spending per expense category
   between two dates (both dates included).
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION dbo.fn_CategorySpending
(
    @UserID   INT,
    @FromDate DATE,
    @ToDate   DATE
)
RETURNS TABLE
AS
RETURN
(
    SELECT c.CategoryID,
           c.CategoryName,
           SUM(t.Amount) AS TotalSpent,
           COUNT(*)      AS TransactionCount
    FROM dbo.Transactions t
    JOIN dbo.Categories c ON c.CategoryID = t.CategoryID
    WHERE t.UserID = @UserID
      AND t.TransactionType = 'Expense'
      AND t.TransactionDate BETWEEN @FromDate AND @ToDate
    GROUP BY c.CategoryID, c.CategoryName
);
GO

/* ---------------------------------------------------------------------
   View: income, expense and savings per user per month.
   Transfers are left out because they only move money between accounts.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.vw_MonthlySummary
AS
SELECT t.UserID,
       DATEFROMPARTS(YEAR(t.TransactionDate), MONTH(t.TransactionDate), 1) AS MonthStart,
       SUM(CASE WHEN t.TransactionType = 'Income'  THEN t.Amount ELSE 0 END) AS TotalIncome,
       SUM(CASE WHEN t.TransactionType = 'Expense' THEN t.Amount ELSE 0 END) AS TotalExpense,
       SUM(CASE WHEN t.TransactionType = 'Income'  THEN t.Amount ELSE -t.Amount END) AS Savings,
       COUNT(*) AS TransactionCount
FROM dbo.Transactions t
WHERE t.TransactionType IN ('Income', 'Expense')
GROUP BY t.UserID, DATEFROMPARTS(YEAR(t.TransactionDate), MONTH(t.TransactionDate), 1);
GO

/* ---------------------------------------------------------------------
   View: each budget compared with what was actually spent.
   BudgetStatus is OK below 80%, Warning from 80%, Exceeded from 100%.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.vw_BudgetVsActual
AS
SELECT b.BudgetID,
       b.UserID,
       b.CategoryID,
       c.CategoryName,
       b.BudgetMonth,
       b.LimitAmount,
       ISNULL(s.Spent, 0)                 AS Spent,
       b.LimitAmount - ISNULL(s.Spent, 0) AS Remaining,
       CAST(ISNULL(s.Spent, 0) * 100.0 / b.LimitAmount AS DECIMAL(9,2)) AS PercentUsed,
       CASE
           WHEN ISNULL(s.Spent, 0) >= b.LimitAmount        THEN 'Exceeded'
           WHEN ISNULL(s.Spent, 0) >= b.LimitAmount * 0.80 THEN 'Warning'
           ELSE 'OK'
       END AS BudgetStatus
FROM dbo.Budgets b
JOIN dbo.Categories c ON c.CategoryID = b.CategoryID
OUTER APPLY (
    SELECT SUM(t.Amount) AS Spent
    FROM dbo.Transactions t
    WHERE t.UserID = b.UserID
      AND t.CategoryID = b.CategoryID
      AND t.TransactionType = 'Expense'
      AND t.TransactionDate >= b.BudgetMonth
      AND t.TransactionDate <  DATEADD(MONTH, 1, b.BudgetMonth)
) s;
GO

PRINT 'Functions and views created.';
GO
