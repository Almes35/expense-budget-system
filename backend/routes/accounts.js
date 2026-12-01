// routes/accounts.js - accounts, transfers between accounts, categories
const express = require('express');
const { sql, getPool, withDeadlockRetry } = require('../db');
const { asyncHandler, UserError, toId, toAmount, toText } = require('../helpers');

const router = express.Router();

// GET /api/accounts
router.get('/accounts', asyncHandler(async (req, res) => {
  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .query(`SELECT AccountID, AccountName, AccountType, Balance
            FROM dbo.Accounts
            WHERE UserID = @UserID
            ORDER BY AccountName`);
  res.json(result.recordset);
}));

// POST /api/accounts
router.post('/accounts', asyncHandler(async (req, res) => {
  const name = toText(req.body.accountName, 'Account name', 60);
  const type = toText(req.body.accountType, 'Account type', 20);
  const opening = req.body.openingBalance === undefined || req.body.openingBalance === ''
    ? 0
    : Number(req.body.openingBalance);
  if (!Number.isFinite(opening) || opening < 0) throw new UserError('Opening balance cannot be negative.');

  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('AccountName', sql.NVarChar(60), name)
    .input('AccountType', sql.VarChar(20), type)
    .input('OpeningBalance', sql.Decimal(14, 2), opening)
    .execute('dbo.usp_AddAccount');
  res.status(201).json(result.recordset[0]);
}));

// POST /api/transfers  - one atomic transaction inside usp_TransferFunds
router.post('/transfers', asyncHandler(async (req, res) => {
  const fromId = toId(req.body.fromAccountId, 'source account');
  const toIdValue = toId(req.body.toAccountId, 'destination account');
  const amount = toAmount(req.body.amount);
  const note = toText(req.body.note, 'Note', 200, false);

  const pool = await getPool();
  const result = await withDeadlockRetry(() => pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('FromAccountID', sql.Int, fromId)
    .input('ToAccountID', sql.Int, toIdValue)
    .input('Amount', sql.Decimal(12, 2), amount)
    .input('Note', sql.NVarChar(200), note)
    .execute('dbo.usp_TransferFunds'));
  res.status(201).json({ message: 'Transfer completed.', accounts: result.recordset });
}));

// GET /api/categories
router.get('/categories', asyncHandler(async (req, res) => {
  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .query(`SELECT c.CategoryID, c.CategoryName, c.CategoryType,
                   (SELECT COUNT(*) FROM dbo.Transactions t WHERE t.CategoryID = c.CategoryID) AS TimesUsed
            FROM dbo.Categories c
            WHERE c.UserID = @UserID
            ORDER BY c.CategoryType, c.CategoryName`);
  res.json(result.recordset);
}));

// POST /api/categories
router.post('/categories', asyncHandler(async (req, res) => {
  const name = toText(req.body.categoryName, 'Category name', 60);
  const type = toText(req.body.categoryType, 'Category type', 10);

  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('CategoryName', sql.NVarChar(60), name)
    .input('CategoryType', sql.VarChar(10), type)
    .execute('dbo.usp_AddCategory');
  res.status(201).json(result.recordset[0]);
}));

// DELETE /api/categories/:id
router.delete('/categories/:id', asyncHandler(async (req, res) => {
  const pool = await getPool();
  await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('CategoryID', sql.Int, toId(req.params.id, 'category'))
    .execute('dbo.usp_DeleteCategory');
  res.json({ message: 'Category deleted.' });
}));

module.exports = router;
