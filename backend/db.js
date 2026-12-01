// db.js - one shared connection pool to SQL Server
const sql = require('mssql');

const config = {
  server: process.env.DB_SERVER || 'localhost',
  database: process.env.DB_NAME || 'ExpenseBudgetDB',
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  options: {
    encrypt: false,                 // local development server
    trustServerCertificate: true
  },
  pool: { max: 10, min: 0, idleTimeoutMillis: 30000 }
};

// Use either a named instance (DB_INSTANCE) or a TCP port (DB_PORT)
if (process.env.DB_INSTANCE) {
  config.options.instanceName = process.env.DB_INSTANCE;
} else {
  config.port = Number(process.env.DB_PORT) || 1433;
}

let poolPromise = null;

// Returns the pool, connecting on first use. If the connection fails,
// the next request tries again instead of failing forever.
function getPool() {
  if (!poolPromise) {
    const pool = new sql.ConnectionPool(config);
    pool.on('error', (err) => console.error('SQL pool error:', err.message));
    poolPromise = pool.connect().catch((err) => {
      poolPromise = null;
      throw err;
    });
  }
  return poolPromise;
}

// Deadlock handling: SQL Server detects a deadlock, rolls back one
// transaction (the "victim") and reports error 1205. The safe response
// is to run that transaction again.
async function withDeadlockRetry(work, attempts = 3) {
  for (let attempt = 1; ; attempt++) {
    try {
      return await work();
    } catch (err) {
      if (err.number !== 1205 || attempt >= attempts) throw err;
      console.warn(`Deadlock victim, retrying (attempt ${attempt + 1} of ${attempts})`);
      await new Promise((resolve) => setTimeout(resolve, 100 * attempt));
    }
  }
}

module.exports = { sql, getPool, withDeadlockRetry };
