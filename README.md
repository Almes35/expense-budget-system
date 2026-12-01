# Expense Budget Management System

A web application for tracking personal income, expenses and monthly budgets.
It is a semester project for the Advanced Database Management Systems (ADBMS) course, so the
rules live in the database: Microsoft SQL Server checks the budgets, keeps the balances,
writes the audit history and protects transfers. The website only shows the results.

| Layer | Tools |
| --- | --- |
| Database | Microsoft SQL Server, SSMS |
| Backend | Node.js, Express, `mssql` |
| Frontend | HTML, CSS, JavaScript, Chart.js |
| Hosting | GitHub (code), GitHub Pages (frontend) |

![Dashboard](screenshots/dashboard.png)

## What it does

- Register, log in and change password (passwords are stored as bcrypt hashes).
- Record income and expenses, then edit or delete them.
- Keep separate balances for cash, bank and wallet accounts, and transfer money between them.
- Set a monthly limit per expense category and get an automatic alert at 80% and at 100%.
- Dashboard and reports: monthly summary, category ranking, running total, month-by-month change.
- A change history that shows every edited or deleted transaction.

| Budgets and alerts | Reports |
| --- | --- |
| ![Budgets](screenshots/budgets.png) | ![Reports](screenshots/reports.png) |

## Where each ADBMS topic is used

| Course topic | Where to find it in this project |
| --- | --- |
| Need for concurrency control, lost update | `usp_AddTransaction` reads the balance `WITH (UPDLOCK)`; demo 1 in `08a` / `08b` |
| Dirty read, unrepeatable read | Demos 2 and 3 in `08a` / `08b` (isolation levels) |
| Shared and exclusive locks, lock compatibility | Demo 4: `sys.dm_tran_locks` shows the S, X and IX locks |
| Two-phase locking, strict 2PL | SQL Server keeps exclusive locks until COMMIT; demo 3 fix keeps shared locks too (`REPEATABLE READ`) |
| Timestamp-based concurrency control | `RowVer ROWVERSION` column on `Transactions`, checked in `usp_UpdateTransaction`; demo 6 |
| Deadlock concept, detection, wait-for graph | Demo 5 (error 1205, victim chosen by SQL Server); demo 4 block A8 shows who waits for whom |
| Deadlock prevention | `usp_TransferFunds` always locks the lower `AccountID` first; demo 5 fix |
| Recovering from a deadlock | `withDeadlockRetry` in `backend/db.js` re-runs the transaction of the victim |
| Transaction recovery | `BEGIN TRANSACTION`, `TRY...CATCH`, `ROLLBACK`, `XACT_ABORT`, savepoints: `09_recovery_demo.sql` parts 1 to 3 |
| Write-ahead logging, immediate modification, checkpoints | `09_recovery_demo.sql` parts 4 and 5 read the transaction log with `fn_dblog` |
| System recovery | Full backup and restore in `10_backup_restore_demo.sql` |
| Database integrity | Primary and foreign keys, `UNIQUE`, `CHECK`, `DEFAULT` in `01_schema.sql`; three triggers in `04_triggers.sql` |
| Database security and administration | Login, user, roles, `GRANT` and `DENY` in `06_security.sql`; the website login cannot change tables directly |
| Physical design and performance tuning | Non-clustered covering indexes in `01_schema.sql`; before and after test on 500,000 rows in `07_index_performance_test.sql` |
| Stored procedures, views, functions, window functions | `03_stored_procedures.sql`, `02_functions_views.sql` (`RANK`, `LAG`, running `SUM`) |

Not covered: shadow paging and deferred modification (SQL Server does not use them) and
distributed databases (the project runs on one server).

## Folder structure

```
expense-budget-system/
├── database/                 SQL scripts, run in number order
│   ├── 01_schema.sql                 tables, constraints, indexes
│   ├── 02_functions_views.sql        fn_RemainingBudget, fn_CategorySpending, two views
│   ├── 03_stored_procedures.sql      15 procedures
│   ├── 04_triggers.sql               trg_UpdateBalance, trg_CheckBudget, trg_AuditTransaction
│   ├── 05_seed_data.sql              demo user with six months of data
│   ├── 06_security.sql               login, roles, permissions
│   ├── 07_index_performance_test.sql optional demo
│   ├── 08a_concurrency_window_A.sql  optional demo (two SSMS windows)
│   ├── 08b_concurrency_window_B.sql
│   ├── 09_recovery_demo.sql          optional demo
│   └── 10_backup_restore_demo.sql    optional demo
├── backend/                  Node.js API
│   ├── server.js             starts the API and serves the frontend
│   ├── db.js                 connection pool, deadlock retry
│   ├── helpers.js            input validation
│   ├── middleware/auth.js    login token check
│   └── routes/               auth, accounts, transactions, budgets, reports
├── docs/                     the frontend (this folder is published by GitHub Pages)
│   ├── *.html                one file per page
│   ├── css/style.css
│   ├── js/                   config.js, app.js and one file per page
│   └── vendor/chart.umd.js   Chart.js, included so it works offline
├── screenshots/              images used in this README
└── README.md
```

## Setup

You need SQL Server 2016 or newer (Express or Developer edition) with SSMS,
Node.js 18 or newer, Visual Studio Code and Git.

### 1. Create the database

Open SSMS, connect to your server and run these files **in order** (File > Open, then F5):

1. `database/01_schema.sql`
2. `database/02_functions_views.sql`
3. `database/03_stored_procedures.sql`
4. `database/04_triggers.sql`
5. `database/05_seed_data.sql`
6. `database/06_security.sql`

After step 5 you have a demo user. After step 6 you have the login `expense_app`
that the website uses.

### 2. Let the website log in to SQL Server

The website connects with a SQL login over TCP. Two server settings are needed once.

**Mixed mode authentication**

1. In SSMS, right-click the server name > Properties > Security.
2. Choose "SQL Server and Windows Authentication mode", then OK.

**TCP/IP on port 1433**

1. Open "SQL Server Configuration Manager".
2. SQL Server Network Configuration > Protocols for your instance > TCP/IP > Enable.
3. Double-click TCP/IP > IP Addresses tab > scroll to IPAll > set TCP Port to `1433`
   and clear TCP Dynamic Ports.
4. SQL Server Services > right-click SQL Server > Restart.

### 3. Start the website

In VS Code open the project folder, then open a terminal (Terminal > New Terminal):

```
cd backend
copy .env.example .env
npm install
npm start
```

On macOS or Linux use `cp` instead of `copy`. Open `backend/.env` and replace the
`JWT_SECRET` value with any long random text.

You should see:

```
Expense Budget Management System running at http://localhost:3000
Connected to SQL Server.
```

Open http://localhost:3000 and log in with the demo account:

- Email: `demo@expense.local`
- Password: `Demo@1234`

## Put it on GitHub

1. Create a new empty repository on github.com (no README, no .gitignore).
2. In the VS Code terminal, from the project folder:

```
git init
git add .
git commit -m "Expense Budget Management System"
git branch -M main
git remote add origin https://github.com/YOUR-USERNAME/YOUR-REPOSITORY.git
git push -u origin main
```

`node_modules` and your `.env` file are not uploaded (see `.gitignore`).

### Publish the frontend with GitHub Pages

1. On GitHub open the repository > Settings > Pages.
2. Under "Build and deployment" choose Source: "Deploy from a branch".
3. Branch: `main`, folder: `/docs`, then Save.
4. After a minute the site is live at `https://YOUR-USERNAME.github.io/YOUR-REPOSITORY/`.

GitHub Pages can only host static files. The published pages therefore call the API on
the computer that opens them, at `http://localhost:3000`. To use the published site, run
`npm start` on that computer first. The browser may ask for permission to reach the local
network: choose Allow. For the class demonstration, opening http://localhost:3000 directly
is the simplest option.

## Five-minute demonstration

1. **Budget alert (trigger).** Budgets and alerts page: Shopping is still below its limit.
   On the Transactions page add a Shopping expense large enough to pass the limit.
   A message says the category is over budget and a new alert appears. No website code
   created that alert: `trg_CheckBudget` did.
2. **Atomic transfer (transaction).** Accounts page: transfer more than the source account
   holds. The error appears and both balances are unchanged. Then transfer a valid amount.
3. **Optimistic concurrency (row version).** Open the Transactions page in two browser tabs.
   Click Edit on the same row in both. Save in tab 1, then save in tab 2: the second save is
   refused because the row version changed.
4. **Audit history (trigger).** Edit and delete a transaction, then open Change history.
5. **Security.** Run `06_security.sql`: the direct `UPDATE` by the website login is blocked,
   the stored procedure call is allowed.
6. **Concurrency in SSMS.** Open `08a` and `08b` in two query windows and run demo 1
   (lost update), its fix, and demo 5 (deadlock).
7. **Index.** Run `07_index_performance_test.sql` with Ctrl+M on and compare the two plans
   and the logical reads.
8. **Recovery.** Run `09_recovery_demo.sql` and read the log records of the committed and
   the rolled back transaction.

## Troubleshooting

| Message | What to do |
| --- | --- |
| `Login failed for user 'expense_app'` | Mixed mode is off (step 2), or the password in `.env` differs from the one in `06_security.sql`. Restart SQL Server after changing the mode. |
| `Failed to connect to localhost:1433` | TCP/IP is disabled or uses another port (step 2). For a named instance you can instead set `DB_INSTANCE=SQLEXPRESS` in `.env` and start the "SQL Server Browser" service. |
| `Missing settings. Copy backend/.env.example ...` | The `.env` file is missing in the `backend` folder. |
| `EADDRINUSE: address already in use :::3000` | Another program uses port 3000. Change `PORT` in `.env` and `API_PORT` in `docs/js/config.js`. |
| The page says "The API is not reachable" | The backend is not running. Run `npm start` in the `backend` folder. |
| Restore fails in `10_backup_restore_demo.sql` | Stop the API first (Ctrl+C) so no other connection uses the database. |

## Notes

- The password of `expense_app` in `06_security.sql` and `.env.example` is for a local
  development database only. Change both if the database is ever shared.
- Chart.js is included under the MIT licence (`docs/vendor/chart.js-LICENSE.md`).
