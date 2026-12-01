// routes/auth.js - register, log in, current user, change password
const express = require('express');
const bcrypt = require('bcryptjs');
const { sql, getPool } = require('../db');
const { requireAuth, createToken } = require('../middleware/auth');
const { asyncHandler, UserError, toText } = require('../helpers');

const router = express.Router();
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function checkPassword(password) {
  if (typeof password !== 'string' || password.length < 8) {
    throw new UserError('Password must be at least 8 characters.');
  }
  if (password.length > 72) {
    throw new UserError('Password must be at most 72 characters.');
  }
}

// POST /api/auth/register
router.post('/register', asyncHandler(async (req, res) => {
  const fullName = toText(req.body.fullName, 'Full name', 100);
  const email = toText(req.body.email, 'Email', 150).toLowerCase();
  if (!EMAIL_PATTERN.test(email)) throw new UserError('Enter a valid email address.');
  checkPassword(req.body.password);

  // Only the bcrypt hash is stored; the plain password never reaches the database.
  const passwordHash = await bcrypt.hash(req.body.password, 10);

  const pool = await getPool();
  const result = await pool.request()
    .input('FullName', sql.NVarChar(100), fullName)
    .input('Email', sql.VarChar(150), email)
    .input('PasswordHash', sql.VarChar(100), passwordHash)
    .execute('dbo.usp_RegisterUser');

  const user = { id: result.recordset[0].UserID, name: fullName, email };
  res.status(201).json({ token: createToken(user), user });
}));

// POST /api/auth/login
router.post('/login', asyncHandler(async (req, res) => {
  const email = toText(req.body.email, 'Email', 150).toLowerCase();
  const password = typeof req.body.password === 'string' ? req.body.password : '';

  const pool = await getPool();
  const result = await pool.request()
    .input('Email', sql.VarChar(150), email)
    .query('SELECT UserID, FullName, Email, PasswordHash FROM dbo.Users WHERE Email = @Email');

  const row = result.recordset[0];
  const passwordMatches = row ? await bcrypt.compare(password, row.PasswordHash) : false;

  // Same message for a wrong email and a wrong password
  if (!passwordMatches) throw new UserError('Email or password is incorrect.', 401);

  const user = { id: row.UserID, name: row.FullName, email: row.Email };
  res.json({ token: createToken(user), user });
}));

// GET /api/auth/me
router.get('/me', requireAuth, asyncHandler(async (req, res) => {
  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .query(`SELECT UserID AS id, FullName AS name, Email AS email,
                   CONVERT(VARCHAR(10), CreatedAt, 23) AS memberSince
            FROM dbo.Users WHERE UserID = @UserID`);

  if (!result.recordset[0]) throw new UserError('Please log in.', 401);
  res.json(result.recordset[0]);
}));

// PUT /api/auth/password
router.put('/password', requireAuth, asyncHandler(async (req, res) => {
  const currentPassword = typeof req.body.currentPassword === 'string' ? req.body.currentPassword : '';
  checkPassword(req.body.newPassword);

  const pool = await getPool();
  const result = await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .query('SELECT PasswordHash FROM dbo.Users WHERE UserID = @UserID');

  const row = result.recordset[0];
  if (!row || !(await bcrypt.compare(currentPassword, row.PasswordHash))) {
    throw new UserError('Current password is incorrect.');
  }

  const newHash = await bcrypt.hash(req.body.newPassword, 10);
  await pool.request()
    .input('UserID', sql.Int, req.user.id)
    .input('NewPasswordHash', sql.VarChar(100), newHash)
    .execute('dbo.usp_ChangePassword');

  res.json({ message: 'Password changed.' });
}));

module.exports = router;
