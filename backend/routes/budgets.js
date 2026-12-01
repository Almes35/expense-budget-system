// routes/budgets.js - budgets, the alerts raised by the budget trigger, and the audit log
const express = require('express');
const { sql, getPool } = require('../db');
const { asyncHandler, toId, toAmount, toMonth } = require('../helpers');

const router = express.Router();

// GET /api/budgets?month=YYYY-MM   (reads the view vw_BudgetVsActual)
router.get('/budgets', asyncHandler(async (req, res) => {
  const { first } = toMonth(req.query.month);

  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('BudgetMonth', sql.Date, first)
    .query(`SELECT BudgetID, CategoryID, CategoryName, LimitAmount, Spent, Remaining, PercentUsed, BudgetStatus
            FROM dbo.vw_BudgetVsActual
            WHERE UserID = @UserID AND BudgetMonth = @BudgetMonth
            ORDER BY PercentUsed DESC`);
  res.json(result.recordset);
}));

// POST /api/budgets  - creates the budget or changes its limit
router.post('/budgets', asyncHandler(async (req, res) => {
  const { first } = toMonth(req.body.month);

  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('CategoryID', sql.Int, toId(req.body.categoryId, 'category'))
    .input('BudgetMonth', sql.Date, first)
    .input('LimitAmount', sql.Decimal(12, 2), toAmount(req.body.limitAmount))
    .execute('dbo.usp_SetBudget');
  res.status(201).json(result.recordset[0]);
}));

// DELETE /api/budgets/:id
router.delete('/budgets/:id', asyncHandler(async (req, res) => {
  const pool = await getPool();
  await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('BudgetID', sql.Int, toId(req.params.id, 'budget'))
    .execute('dbo.usp_DeleteBudget');
  res.json({ message: 'Budget deleted.' });
}));

// GET /api/alerts
router.get('/alerts', asyncHandler(async (req, res) => {
  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .query(`SELECT TOP (50) AlertID, AlertType, Message, IsRead,
                   CONVERT(VARCHAR(16), CreatedAt, 120) AS CreatedAt
            FROM dbo.Alerts
            WHERE UserID = @UserID
            ORDER BY AlertID DESC`);
  res.json(result.recordset);
}));

// POST /api/alerts/read
router.post('/alerts/read', asyncHandler(async (req, res) => {
  const pool = await getPool();
  await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .execute('dbo.usp_MarkAlertsRead');
  res.json({ message: 'Alerts marked as read.' });
}));

// GET /api/audit  - rows written by the trigger trg_AuditTransaction
router.get('/audit', asyncHandler(async (req, res) => {
  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .query(`SELECT TOP (200) AuditID, TransactionID, ActionType, OldAmount, NewAmount, Details,
                   CONVERT(VARCHAR(16), ChangedAt, 120) AS ChangedAt
            FROM dbo.AuditLog
            WHERE UserID = @UserID
            ORDER BY AuditID DESC`);
  res.json(result.recordset);
}));

module.exports = router;
