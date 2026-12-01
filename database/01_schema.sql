/* =====================================================================
   Expense Budget Management System
   01_schema.sql  -  database, tables, constraints and indexes
   Run this file first in SQL Server Management Studio (SSMS).
   It is safe to run again: it drops and recreates the tables.
   ===================================================================== */

IF DB_ID('ExpenseBudgetDB') IS NULL
    CREATE DATABASE ExpenseBudgetDB;
GO

USE ExpenseBudgetDB;
GO

-- Drop tables in child-to-parent order so foreign keys do not block the drop
DROP TABLE IF EXISTS dbo.AuditLog;
DROP TABLE IF EXISTS dbo.Alerts;
DROP TABLE IF EXISTS dbo.Budgets;
DROP TABLE IF EXISTS dbo.Transactions;
DROP TABLE IF EXISTS dbo.Categories;
DROP TABLE IF EXISTS dbo.Accounts;
DROP TABLE IF EXISTS dbo.Users;
GO

/* ---------------------------------------------------------------------
   Users: people who use the system
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Users (
    UserID        INT IDENTITY(1,1) NOT NULL,
    FullName      NVARCHAR(100)     NOT NULL,
    Email         VARCHAR(150)      NOT NULL,
    PasswordHash  VARCHAR(100)      NOT NULL,   -- bcrypt hash, never the plain password
    CreatedAt     DATETIME2(0)      NOT NULL CONSTRAINT DF_Users_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT PK_Users PRIMARY KEY (UserID),
    CONSTRAINT UQ_Users_Email UNIQUE (Email),
    CONSTRAINT CK_Users_Email CHECK (Email LIKE '%_@_%._%')
);
GO

/* ---------------------------------------------------------------------
   Accounts: cash, bank and wallet balances
   Balance is kept correct by the trigger trg_UpdateBalance.
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Accounts (
    AccountID    INT IDENTITY(1,1) NOT NULL,
    UserID       INT               NOT NULL,
    AccountName  NVARCHAR(60)      NOT NULL,
    AccountType  VARCHAR(20)       NOT NULL,
    Balance      DECIMAL(14,2)     NOT NULL CONSTRAINT DF_Accounts_Balance DEFAULT 0,
    CreatedAt    DATETIME2(0)      NOT NULL CONSTRAINT DF_Accounts_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT PK_Accounts PRIMARY KEY (AccountID),
    CONSTRAINT FK_Accounts_Users FOREIGN KEY (UserID) REFERENCES dbo.Users (UserID),
    CONSTRAINT UQ_Accounts_User_Name UNIQUE (UserID, AccountName),
    CONSTRAINT CK_Accounts_Type CHECK (AccountType IN ('Cash', 'Bank', 'Wallet')),
    CONSTRAINT CK_Accounts_Balance CHECK (Balance >= 0)      -- an account can never go negative
);
GO

/* ---------------------------------------------------------------------
   Categories: income and expense categories
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Categories (
    CategoryID    INT IDENTITY(1,1) NOT NULL,
    UserID        INT               NOT NULL,
    CategoryName  NVARCHAR(60)      NOT NULL,
    CategoryType  VARCHAR(10)       NOT NULL,
    CONSTRAINT PK_Categories PRIMARY KEY (CategoryID),
    CONSTRAINT FK_Categories_Users FOREIGN KEY (UserID) REFERENCES dbo.Users (UserID),
    CONSTRAINT UQ_Categories_User_Name_Type UNIQUE (UserID, CategoryName, CategoryType),
    CONSTRAINT CK_Categories_Type CHECK (CategoryType IN ('Income', 'Expense'))
);
GO

/* ---------------------------------------------------------------------
   Transactions: every income, expense and transfer entry
   A transfer is stored as two rows: TransferOut and TransferIn.
   RowVer is a ROWVERSION (timestamp) column used for optimistic
   concurrency control when a transaction is edited.
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Transactions (
    TransactionID    INT IDENTITY(1,1) NOT NULL,
    UserID           INT               NOT NULL,
    AccountID        INT               NOT NULL,
    CategoryID       INT               NULL,       -- NULL only for transfers
    Amount           DECIMAL(12,2)     NOT NULL,
    TransactionType  VARCHAR(12)       NOT NULL,
    TransactionDate  DATE              NOT NULL CONSTRAINT DF_Transactions_Date DEFAULT CAST(GETDATE() AS DATE),
    Note             NVARCHAR(200)     NULL,
    CreatedAt        DATETIME2(0)      NOT NULL CONSTRAINT DF_Transactions_CreatedAt DEFAULT SYSDATETIME(),
    RowVer           ROWVERSION        NOT NULL,
    CONSTRAINT PK_Transactions PRIMARY KEY (TransactionID),
    CONSTRAINT FK_Transactions_Users      FOREIGN KEY (UserID)     REFERENCES dbo.Users (UserID),
    CONSTRAINT FK_Transactions_Accounts   FOREIGN KEY (AccountID)  REFERENCES dbo.Accounts (AccountID),
    CONSTRAINT FK_Transactions_Categories FOREIGN KEY (CategoryID) REFERENCES dbo.Categories (CategoryID),
    CONSTRAINT CK_Transactions_Amount CHECK (Amount > 0),
    CONSTRAINT CK_Transactions_Type CHECK (TransactionType IN ('Income', 'Expense', 'TransferIn', 'TransferOut')),
    -- income and expense rows must have a category; transfer rows must not
    CONSTRAINT CK_Transactions_Category CHECK (
        (TransactionType IN ('Income', 'Expense') AND CategoryID IS NOT NULL)
        OR (TransactionType IN ('TransferIn', 'TransferOut') AND CategoryID IS NULL)
    )
);
GO

/* ---------------------------------------------------------------------
   Budgets: monthly limit per expense category
   BudgetMonth is always stored as the first day of the month.
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Budgets (
    BudgetID     INT IDENTITY(1,1) NOT NULL,
    UserID       INT               NOT NULL,
    CategoryID   INT               NOT NULL,
    BudgetMonth  DATE              NOT NULL,
    LimitAmount  DECIMAL(12,2)     NOT NULL,
    CreatedAt    DATETIME2(0)      NOT NULL CONSTRAINT DF_Budgets_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT PK_Budgets PRIMARY KEY (BudgetID),
    CONSTRAINT FK_Budgets_Users      FOREIGN KEY (UserID)     REFERENCES dbo.Users (UserID),
    CONSTRAINT FK_Budgets_Categories FOREIGN KEY (CategoryID) REFERENCES dbo.Categories (CategoryID),
    CONSTRAINT UQ_Budgets_User_Category_Month UNIQUE (UserID, CategoryID, BudgetMonth),
    CONSTRAINT CK_Budgets_Limit CHECK (LimitAmount > 0),
    CONSTRAINT CK_Budgets_Month CHECK (DAY(BudgetMonth) = 1)
);
GO

/* ---------------------------------------------------------------------
   Alerts: warnings created automatically by the budget trigger
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Alerts (
    AlertID    INT IDENTITY(1,1) NOT NULL,
    UserID     INT               NOT NULL,
    BudgetID   INT               NOT NULL,
    AlertType  VARCHAR(10)       NOT NULL,
    Message    NVARCHAR(300)     NOT NULL,
    IsRead     BIT               NOT NULL CONSTRAINT DF_Alerts_IsRead DEFAULT 0,
    CreatedAt  DATETIME2(0)      NOT NULL CONSTRAINT DF_Alerts_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT PK_Alerts PRIMARY KEY (AlertID),
    CONSTRAINT FK_Alerts_Users   FOREIGN KEY (UserID)   REFERENCES dbo.Users (UserID),
    CONSTRAINT FK_Alerts_Budgets FOREIGN KEY (BudgetID) REFERENCES dbo.Budgets (BudgetID) ON DELETE CASCADE,
    CONSTRAINT CK_Alerts_Type CHECK (AlertType IN ('Warning', 'Exceeded')),
    CONSTRAINT UQ_Alerts_Budget_Type UNIQUE (BudgetID, AlertType)   -- one warning and one exceeded alert per budget
);
GO

/* ---------------------------------------------------------------------
   AuditLog: history of changed or deleted transactions
   Filled only by the trigger trg_AuditTransaction.
   TransactionID has no foreign key because the row may be deleted.
   --------------------------------------------------------------------- */
CREATE TABLE dbo.AuditLog (
    AuditID        INT IDENTITY(1,1) NOT NULL,
    TransactionID  INT               NOT NULL,
    UserID         INT               NOT NULL,
    ActionType     VARCHAR(10)       NOT NULL,
    OldAmount      DECIMAL(12,2)     NULL,
    NewAmount      DECIMAL(12,2)     NULL,
    Details        NVARCHAR(300)     NULL,
    ChangedBy      SYSNAME           NOT NULL CONSTRAINT DF_AuditLog_ChangedBy DEFAULT SUSER_SNAME(),
    ChangedAt      DATETIME2(0)      NOT NULL CONSTRAINT DF_AuditLog_ChangedAt DEFAULT SYSDATETIME(),
    CONSTRAINT PK_AuditLog PRIMARY KEY (AuditID),
    CONSTRAINT FK_AuditLog_Users FOREIGN KEY (UserID) REFERENCES dbo.Users (UserID),
    CONSTRAINT CK_AuditLog_Action CHECK (ActionType IN ('UPDATE', 'DELETE'))
);
GO

/* ---------------------------------------------------------------------
   Indexes (physical design and performance tuning)
   The primary keys above already create one clustered index per table.
   These non-clustered indexes support the most frequent queries.
   --------------------------------------------------------------------- */

-- Transaction history and monthly reports: "this user's rows in this date range"
CREATE NONCLUSTERED INDEX IX_Transactions_User_Date
    ON dbo.Transactions (UserID, TransactionDate)
    INCLUDE (Amount, TransactionType, CategoryID, AccountID);

-- Budget checks: "what did this user spend on this category this month"
CREATE NONCLUSTERED INDEX IX_Transactions_User_Category_Date
    ON dbo.Transactions (UserID, CategoryID, TransactionDate)
    INCLUDE (Amount, TransactionType);

-- Unread alerts on the dashboard
CREATE NONCLUSTERED INDEX IX_Alerts_User_IsRead
    ON dbo.Alerts (UserID, IsRead);

-- Audit history page, newest first
CREATE NONCLUSTERED INDEX IX_AuditLog_User_ChangedAt
    ON dbo.AuditLog (UserID, ChangedAt DESC);
GO

PRINT 'Schema created: 7 tables, constraints and indexes.';
GO
