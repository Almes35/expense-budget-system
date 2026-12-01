// app.js - code shared by every page: login session, API calls, formatting, sidebar

/* ---------- login session (kept in the browser) ---------- */

const TOKEN_KEY = 'ebms_token';
const USER_KEY = 'ebms_user';

function getToken() {
  return localStorage.getItem(TOKEN_KEY);
}

function getUser() {
  try {
    return JSON.parse(localStorage.getItem(USER_KEY)) || null;
  } catch (err) {
    return null;
  }
}

function saveSession(token, user) {
  localStorage.setItem(TOKEN_KEY, token);
  localStorage.setItem(USER_KEY, JSON.stringify(user));
}

function clearSession() {
  localStorage.removeItem(TOKEN_KEY);
  localStorage.removeItem(USER_KEY);
}

function logOut() {
  clearSession();
  location.href = 'login.html';
}

/* ---------- API calls ---------- */

// api('/accounts')                      -> GET
// api('/accounts', { method: 'POST', body: {...} })
async function api(path, { method = 'GET', body } = {}) {
  const headers = {};
  if (getToken()) headers.Authorization = 'Bearer ' + getToken();
  if (body !== undefined) headers['Content-Type'] = 'application/json';

  let response;
  try {
    response = await fetch(CONFIG.API_BASE + path, {
      method,
      headers,
      body: body !== undefined ? JSON.stringify(body) : undefined
    });
  } catch (err) {
    showApiDownBanner();
    throw new Error('The API is not running. Start it with "npm start" in the backend folder.');
  }

  let data = null;
  try {
    data = await response.json();
  } catch (err) {
    data = null;
  }

  // Token missing or expired: go back to the login page
  if (response.status === 401 && !path.startsWith('/auth/login')) {
    clearSession();
    location.href = 'login.html';
    throw new Error('Please log in.');
  }

  if (!response.ok) {
    throw new Error((data && data.error) || 'The request failed.');
  }
  return data;
}

function showApiDownBanner() {
  if (document.getElementById('api-down')) return;
  const banner = document.createElement('div');
  banner.id = 'api-down';
  banner.className = 'banner';
  banner.innerHTML =
    'The API is not reachable at <code>' + esc(CONFIG.API_BASE) + '</code>. ' +
    'Open a terminal in the <code>backend</code> folder, run <code>npm start</code>, then reload this page.';
  const target = document.querySelector('.main') || document.querySelector('.auth-card') || document.body;
  target.prepend(banner);
}

/* ---------- formatting ---------- */

const numberFormat = new Intl.NumberFormat('en-US', { minimumFractionDigits: 0, maximumFractionDigits: 2 });
const MONTH_NAMES = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December'];

function money(value) {
  const n = Number(value) || 0;
  return (n < 0 ? '-' : '') + CONFIG.CURRENCY + ' ' + numberFormat.format(Math.abs(n));
}

// "2026-11-30..." -> "30 Nov 2026"   (works on the text, so no time-zone shift)
function formatDate(value) {
  const text = String(value).slice(0, 10);
  const [y, m, d] = text.split('-').map(Number);
  return `${d} ${MONTH_NAMES[m - 1].slice(0, 3)} ${y}`;
}

// "2026-11-01..." or "2026-11" -> "November 2026"
function formatMonth(value) {
  const [y, m] = String(value).slice(0, 7).split('-').map(Number);
  return `${MONTH_NAMES[m - 1]} ${y}`;
}

function shortMonth(value) {
  const [y, m] = String(value).slice(0, 7).split('-').map(Number);
  return `${MONTH_NAMES[m - 1].slice(0, 3)} ${String(y).slice(2)}`;
}

function todayText() {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
}

function currentMonthText() {
  return todayText().slice(0, 7);
}

// Makes text safe to place inside HTML (prevents script injection through notes and names)
function esc(value) {
  return String(value === null || value === undefined ? '' : value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

/* ---------- small page helpers ---------- */

const $ = (selector) => document.querySelector(selector);

let toastTimer = null;
function toast(message, isError = false) {
  const box = $('#toast');
  if (!box) return;
  box.textContent = message;
  box.className = 'show' + (isError ? ' error' : '');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { box.className = ''; }, isError ? 6000 : 3500);
}

function setMessage(element, text, kind) {
  element.textContent = text || '';
  element.className = 'form-message' + (kind ? ' ' + kind : '');
}

// Fills a <select> with rows. placeholder adds a first empty option.
function fillSelect(select, rows, valueKey, labelKey, placeholder) {
  const keep = select.value;
  select.innerHTML = '';
  if (placeholder) select.add(new Option(placeholder, ''));
  rows.forEach((row) => select.add(new Option(row[labelKey], row[valueKey])));
  if ([...select.options].some((o) => o.value === keep)) select.value = keep;
}

// Runs a form handler with the submit button disabled while the request is in flight.
function onSubmit(form, handler) {
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    const button = form.querySelector('button[type="submit"], button:not([type])');
    if (button) button.disabled = true;
    try {
      await handler(new FormData(form));
    } catch (err) {
      toast(err.message, true);
    } finally {
      if (button) button.disabled = false;
    }
  });
}

/* ---------- Chart.js defaults ---------- */

const CHART_COLORS = {
  income: '#1e8e5a',
  expense: '#b4343a',
  pine: '#123b36',
  set: ['#0f6b5c', '#b97a0a', '#b4343a', '#3b6fb6', '#7a5ba8', '#5e8c31', '#d0703c', '#6b7c85', '#2a9d9a', '#8a6d3b']
};

if (window.Chart) {
  Chart.defaults.font.family = '"Segoe UI Variable Text", "Segoe UI", system-ui, sans-serif';
  Chart.defaults.color = '#5c6b66';
  Chart.defaults.plugins.legend.labels.boxWidth = 12;
  Chart.defaults.animation.duration = 300;
}

/* ---------- sidebar (drawn here once, used by every page) ---------- */

const NAV_ITEMS = [
  { page: 'dashboard', href: 'index.html', label: 'Dashboard' },
  { page: 'transactions', href: 'transactions.html', label: 'Transactions' },
  { page: 'budgets', href: 'budgets.html', label: 'Budgets and alerts' },
  { page: 'accounts', href: 'accounts.html', label: 'Accounts and categories' },
  { page: 'reports', href: 'reports.html', label: 'Reports' },
  { page: 'audit', href: 'audit.html', label: 'Change history' },
  { page: 'settings', href: 'settings.html', label: 'Settings' }
];

function drawSidebar() {
  const sidebar = $('#sidebar');
  if (!sidebar) return;
  const page = document.body.dataset.page;
  const user = getUser() || {};

  sidebar.innerHTML = `
    <div class="brand">Expense Budget<small>Management System</small></div>
    <nav class="nav" aria-label="Main">
      ${NAV_ITEMS.map((item) => `
        <a href="${item.href}" ${item.page === page ? 'aria-current="page"' : ''}>
          <span>${item.label}</span>
          ${item.page === 'budgets' ? '<span class="count hidden" id="alert-count"></span>' : ''}
        </a>`).join('')}
    </nav>
    <div class="sidebar-foot">
      <div class="who">Signed in as <strong>${esc(user.name || '')}</strong></div>
      <button type="button" id="logout-button">Log out</button>
    </div>`;

  $('#logout-button').addEventListener('click', logOut);
}

function showAlertCount(count) {
  const badge = $('#alert-count');
  if (!badge) return;
  badge.textContent = count;
  badge.classList.toggle('hidden', !count);
}

// Every page except login.html calls this first.
function startPage() {
  if (!getToken()) {
    location.href = 'login.html';
    return false;
  }
  drawSidebar();
  // unread alert badge (the dashboard fills it from its own data)
  if (document.body.dataset.page !== 'dashboard') {
    api('/alerts')
      .then((alerts) => showAlertCount(alerts.filter((a) => !a.IsRead).length))
      .catch(() => {});
  }
  return true;
}
