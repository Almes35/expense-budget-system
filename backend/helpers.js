// helpers.js - small utilities shared by the routes

// Lets a route be written with async/await; errors go to the error handler.
const asyncHandler = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

// An error whose message is safe to show to the user.
class UserError extends Error {
  constructor(message, status = 400) {
    super(message);
    this.status = status;
  }
}

function toId(value, label = 'id') {
  const n = Number(value);
  if (!Number.isInteger(n) || n <= 0) throw new UserError(`Choose a valid ${label}.`);
  return n;
}

function toAmount(value) {
  const n = Number(value);
  if (!Number.isFinite(n) || n <= 0) throw new UserError('Amount must be a number greater than zero.');
  if (n > 9999999999.99) throw new UserError('Amount is too large.');
  return Math.round(n * 100) / 100;
}

// Accepts "YYYY-MM-DD" and returns a Date at midnight UTC (what the driver expects for DATE).
function toDate(value, label = 'date') {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new UserError(`Enter a valid ${label} (YYYY-MM-DD).`);
  }
  const d = new Date(value + 'T00:00:00Z');
  if (Number.isNaN(d.getTime()) || d.toISOString().slice(0, 10) !== value) {
    throw new UserError(`Enter a valid ${label} (YYYY-MM-DD).`);
  }
  return d;
}

// Accepts "YYYY-MM" (or nothing, meaning the current month) and returns { year, month, first }.
function toMonth(value) {
  let text = value;
  if (!text) {
    const now = new Date();
    text = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`;
  }
  if (typeof text !== 'string' || !/^\d{4}-(0[1-9]|1[0-2])$/.test(text)) {
    throw new UserError('Choose a valid month (YYYY-MM).');
  }
  const [year, month] = text.split('-').map(Number);
  return { year, month, first: new Date(`${text}-01T00:00:00Z`) };
}

function toText(value, label, maxLength, required = true) {
  const text = typeof value === 'string' ? value.trim() : '';
  if (!text && required) throw new UserError(`${label} is required.`);
  if (text.length > maxLength) throw new UserError(`${label} must be at most ${maxLength} characters.`);
  return text || null;
}

module.exports = { asyncHandler, UserError, toId, toAmount, toDate, toMonth, toText };
