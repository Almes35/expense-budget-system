// routes/transactions.js - list, add, edit and delete income and expense rows
const express = require('express');
const { sql, getPool, withDeadlockRetry } = require('../db');
const { asyncHandler, UserError, toId, toAmount, toDate, toMonth, toText } = require('../helpers');

const router = express.Router();

// GET /api/transactions?month=YYYY-MM&type=Expense&categoryId=4&accountId=1
router.get('/', asyncHandler(async (req, res) => {
  const { first } = toMonth(req.query.month);
  const type = req.query.type || null;
  if (type && !['Income', 'Expense', 'Transfer'].includes(type)) throw new UserError('Choose a valid type.');
  const categoryId = req.query.categoryId ? toId(req.query.categoryId, 'category') : null;
  const accountId = req.query.accountId ? toId(req.query.accountId, 'account') : null;

  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('MonthStart', sql.Date, first)
    .input('Type', sql.VarChar(12), type)
    .input('CategoryID', sql.Int, categoryId)
    .input('AccountID', sql.Int, accountId)
    .query(`SELECT t.TransactionID,
                   CONVERT(CHAR(10), t.TransactionDate, 23) AS TransactionDate,
                   t.TransactionType, t.Amount, t.Note,
                   t.AccountID, a.AccountName,
                   t.CategoryID, c.CategoryName,
                   CONVERT(VARCHAR(18), CAST(t.RowVer AS BINARY(8)), 1) AS RowVer   -- row version as text, e.g. 0x00000000000007D4
            FROM dbo.Transactions t
            JOIN dbo.Accounts a ON a.AccountID = t.AccountID
            LEFT JOIN dbo.Categories c ON c.CategoryID = t.CategoryID
            WHERE t.UserID = @UserID
              AND t.TransactionDate >= @MonthStart
              AND t.TransactionDate <  DATEADD(MONTH, 1, @MonthStart)
              AND (@Type IS NULL
                   OR t.TransactionType = @Type
                   OR (@Type = 'Transfer' AND t.TransactionType IN ('TransferIn', 'TransferOut')))
              AND (@CategoryID IS NULL OR t.CategoryID = @CategoryID)
              AND (@AccountID  IS NULL OR t.AccountID  = @AccountID)
            ORDER BY t.TransactionDate DESC, t.TransactionID DESC`);
  res.json(result.recordset);
}));

// POST /api/transactions
router.post('/', asyncHandler(async (req, res) => {
  const type = req.body.transactionType;
  if (!['Income', 'Expense'].includes(type)) throw new UserError('Choose Income or Expense.');
  const accountId = toId(req.body.accountId, 'account');
  const categoryId = toId(req.body.categoryId, 'category');
  const amount = toAmount(req.body.amount);
  const date = toDate(req.body.transactionDate);
  const note = toText(req.body.note, 'Note', 200, false);

  const pool = await getPool();
  const result = await withDeadlockRetry(() => pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('AccountID', sql.Int, accountId)
    .input('CategoryID', sql.Int, categoryId)
    .input('Amount', sql.Decimal(12, 2), amount)
    .input('TransactionType', sql.VarChar(12), type)
    .input('TransactionDate', sql.Date, date)
    .input('Note', sql.NVarChar(200), note)
    .execute('dbo.usp_AddTransaction'));

  // The procedure returns the new id and what is left of the category budget
  res.status(201).json({
    transactionId: result.recordset[0].TransactionID,
    remainingBudget: result.recordset[0].RemainingBudget
  });
}));

// PUT /api/transactions/:id
router.put('/:id', asyncHandler(async (req, res) => {
  const id = toId(req.params.id, 'transaction');
  const categoryId = toId(req.body.categoryId, 'category');
  const amount = toAmount(req.body.amount);
  const date = toDate(req.body.transactionDate);
  const note = toText(req.body.note, 'Note', 200, false);

  // The browser sends back the row version it loaded (optimistic concurrency control)
  const rowVerText = req.body.rowVer;
  if (typeof rowVerText !== 'string' || !/^0x[0-9a-fA-F]{16}$/.test(rowVerText)) {
    throw new UserError('Reload the page and try again.');
  }
  const rowVer = Buffer.from(rowVerText.slice(2), 'hex');

  const pool = await getPool();
  await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('TransactionID', sql.Int, id)
    .input('CategoryID', sql.Int, categoryId)
    .input('Amount', sql.Decimal(12, 2), amount)
    .input('TransactionDate', sql.Date, date)
    .input('Note', sql.NVarChar(200), note)
    .input('RowVer', sql.VarBinary(8), rowVer)
    .execute('dbo.usp_UpdateTransaction');
  res.json({ message: 'Transaction updated.' });
}));

// DELETE /api/transactions/:id
router.delete('/:id', asyncHandler(async (req, res) => {
  const pool = await getPool();
  await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('TransactionID', sql.Int, toId(req.params.id, 'transaction'))
    .execute('dbo.usp_DeleteTransaction');
  res.json({ message: 'Transaction deleted.' });
}));

module.exports = router;
