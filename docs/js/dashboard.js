// dashboard.js - one API call (usp_GetDashboard) fills the whole page

function signedAmount(row) {
  const isIn = row.TransactionType === 'Income' || row.TransactionType === 'TransferIn';
  return `<span class="money ${isIn ? 'in' : 'out'}">${isIn ? '+' : '-'} ${money(row.Amount)}</span>`;
}

function describe(row) {
  if (row.TransactionType === 'TransferIn') return 'Transfer in';
  if (row.TransactionType === 'TransferOut') return 'Transfer out';
  return row.CategoryName;
}

async function loadDashboard() {
  const data = await api('/dashboard');
  const t = data.totals;
  const monthName = formatMonth(t.MonthStart);

  $('#page-sub').textContent = `${monthName}, for ${getUser().name}`;

  // ---- hero: what is left of this month's income ----
  $('#hero-label').textContent = t.MonthSavings >= 0 ? `Saved in ${monthName}` : `Overspent in ${monthName}`;
  $('#hero-figure').textContent = money(Math.abs(t.MonthSavings));
  $('#hero-figure').classList.toggle('negative', t.MonthSavings < 0);

  const spentShare = t.MonthIncome > 0 ? Math.min(100, (t.MonthExpense / t.MonthIncome) * 100) : (t.MonthExpense > 0 ? 100 : 0);
  $('#flow-spent').style.width = spentShare + '%';
  $('#flow-saved').style.width = (t.MonthIncome > 0 ? 100 - spentShare : 0) + '%';
  $('#k-income').textContent = money(t.MonthIncome);
  $('#k-spent').textContent = money(t.MonthExpense);
  $('#k-saved').textContent = money(t.MonthSavings);

  // ---- three figures ----
  $('#s-balance').textContent = money(t.TotalBalance);
  if (t.BudgetLimit > 0) {
    $('#s-budget-label').textContent = t.BudgetRemaining >= 0 ? "Left in this month's budgets" : "Over this month's budgets by";
    $('#s-budget').textContent = money(Math.abs(t.BudgetRemaining));
  } else {
    $('#s-budget-label').textContent = 'No budgets set for this month';
    $('#s-budget').textContent = 'Set one';
  }
  $('#s-alerts').textContent = t.UnreadAlerts;
  showAlertCount(t.UnreadAlerts);

  // ---- chart: last six months ----
  if (data.months.length) {
    new Chart($('#months-chart'), {
      type: 'bar',
      data: {
        labels: data.months.map((m) => shortMonth(m.MonthStart)),
        datasets: [
          { label: 'Income', data: data.months.map((m) => m.TotalIncome), backgroundColor: CHART_COLORS.income, borderRadius: 3 },
          { label: 'Expenses', data: data.months.map((m) => m.TotalExpense), backgroundColor: CHART_COLORS.expense, borderRadius: 3 }
        ]
      },
      options: {
        maintainAspectRatio: false,
        scales: {
          x: { grid: { display: false } },
          y: { beginAtZero: true, ticks: { callback: (v) => numberFormat.format(v) } }
        },
        plugins: { tooltip: { callbacks: { label: (c) => `${c.dataset.label}: ${money(c.parsed.y)}` } } }
      }
    });
  } else {
    $('#months-chart').parentElement.classList.add('hidden');
    $('#months-empty').classList.remove('hidden');
  }

  // ---- chart: categories this month ----
  if (data.categories.length) {
    new Chart($('#category-chart'), {
      type: 'doughnut',
      data: {
        labels: data.categories.map((c) => c.CategoryName),
        datasets: [{ data: data.categories.map((c) => c.TotalSpent), backgroundColor: CHART_COLORS.set, borderWidth: 2, borderColor: '#ffffff' }]
      },
      options: {
        maintainAspectRatio: false,
        cutout: '58%',
        plugins: {
          legend: { position: 'right' },
          tooltip: { callbacks: { label: (c) => `${c.label}: ${money(c.parsed)}` } }
        }
      }
    });
  } else {
    $('#category-chart').parentElement.classList.add('hidden');
    $('#category-empty').classList.remove('hidden');
  }

  // ---- latest transactions ----
  $('#recent-rows').innerHTML = data.recent.map((row) => `
    <tr>
      <td class="date">${formatDate(row.TransactionDate)}</td>
      <td>${esc(describe(row))}${row.Note ? `<span class="note">${esc(row.Note)}</span>` : ''}</td>
      <td>${esc(row.AccountName)}</td>
      <td class="num">${signedAmount(row)}</td>
    </tr>`).join('');
  $('#recent-empty').classList.toggle('hidden', data.recent.length > 0);
}

if (startPage()) {
  loadDashboard().catch((err) => toast(err.message, true));
}
