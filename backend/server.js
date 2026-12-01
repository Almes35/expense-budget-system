// server.js - Expense Budget Management System API
// Start with:  npm start   (then open http://localhost:3000)
require('dotenv').config();

const path = require('path');
const express = require('express');
const cors = require('cors');
const { getPool } = require('./db');
const { requireAuth } = require('./middleware/auth');
const { UserError } = require('./helpers');

if (!process.env.JWT_SECRET || !process.env.DB_USER || !process.env.DB_PASSWORD) {
  console.error('Missing settings. Copy backend/.env.example to backend/.env and fill it in.');
  process.exit(1);
}

const app = express();

// Allow the copy of the frontend on GitHub Pages to call this API on localhost
app.use((req, res, next) => {
  res.setHeader('Access-Control-Allow-Private-Network', 'true');
  next();
});
app.use(cors());
app.use(express.json({ limit: '50kb' }));

// ---- API routes ----
app.get('/api/health', async (req, res) => {
  try {
    const pool = await getPool();
    await pool.request().query('SELECT 1 AS ok');
    res.json({ api: 'ok', database: 'ok' });
  } catch (err) {
    res.status(503).json({ api: 'ok', database: 'unreachable', detail: err.message });
  }
});

app.use('/api/auth', require('./routes/auth'));
app.use('/api/transactions', requireAuth, require('./routes/transactions'));
app.use('/api', requireAuth, require('./routes/accounts'));
app.use('/api', requireAuth, require('./routes/budgets'));
app.use('/api', requireAuth, require('./routes/reports'));

app.use('/api', (req, res) => res.status(404).json({ error: 'Unknown API address.' }));

// ---- frontend: the static pages in /docs ----
app.use(express.static(path.join(__dirname, '..', 'docs')));

// ---- one place that turns every error into a clear JSON answer ----
// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  // Problems found by the API itself (validation, wrong password ...)
  if (err instanceof UserError) {
    return res.status(err.status).json({ error: err.message });
  }
  // Badly formed JSON in the request
  if (err.type === 'entity.parse.failed') {
    return res.status(400).json({ error: 'The request could not be read.' });
  }
  // Business rules raised with THROW 5xxxx in a stored procedure
  if (err.number >= 50000) {
    return res.status(400).json({ error: err.message });
  }
  // Constraint violations
  if (err.number === 2627 || err.number === 2601) {
    return res.status(409).json({ error: 'This record already exists.' });
  }
  if (err.number === 547) {
    return res.status(400).json({ error: 'The database rejected this change because it breaks a data rule.' });
  }
  // Deadlock victim (after the automatic retries) or lock timeout
  if (err.number === 1205 || err.number === 1222) {
    return res.status(503).json({ error: 'The database is busy. Please try again.' });
  }
  // Could not reach or log in to SQL Server
  if (['ESOCKET', 'ELOGIN', 'ETIMEOUT', 'ECONNCLOSED', 'ENOTOPEN', 'EINSTLOOKUP'].includes(err.code)) {
    console.error('Database connection problem:', err.message);
    return res.status(503).json({ error: 'The database cannot be reached. Check that SQL Server is running.' });
  }

  console.error(err);
  res.status(500).json({ error: 'Something went wrong on the server.' });
});

const port = Number(process.env.PORT) || 3000;
app.listen(port, () => {
  console.log(`Expense Budget Management System running at http://localhost:${port}`);
  getPool()
    .then(() => console.log('Connected to SQL Server.'))
    .catch((err) => console.error('Could not connect to SQL Server yet:', err.message));
});
