// routes/reports.js - dashboard and reports; each calls one stored procedure
const express = require('express');
const { sql, getPool } = require('../db');
const { asyncHandler, toMonth } = require('../helpers');

const router = express.Router();

// GET /api/dashboard  - usp_GetDashboard returns four result sets
router.get('/dashboard', asyncHandler(async (req, res) => {
  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .execute('dbo.usp_GetDashboard');

  const [totals, recent, categories, months] = result.recordsets;
  res.json({ totals: totals[0], recent, categories, months });
}));

// GET /api/reports/monthly?month=YYYY-MM  - RANK() and running total
router.get('/reports/monthly', asyncHandler(async (req, res) => {
  const { year, month } = toMonth(req.query.month);

  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('Year', sql.Int, year)
    .input('Month', sql.Int, month)
    .execute('dbo.usp_GetMonthlyReport');

  const [summary, categories, daily, income] = result.recordsets;
  res.json({ summary: summary[0], categories, daily, income });
}));

// GET /api/reports/trend?months=12  - month-over-month change with LAG()
router.get('/reports/trend', asyncHandler(async (req, res) => {
  const months = Number.parseInt(req.query.months, 10) || 12;

  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('Months', sql.Int, months)
    .execute('dbo.usp_GetSpendingTrend');
  res.json(result.recordset);
}));

module.exports = router;
