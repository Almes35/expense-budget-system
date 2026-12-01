// reports.js - monthly report (RANK, running total) and month-by-month trend (LAG)

const monthPicker = $('#month-picker');
let dailyChart = null;

async function loadMonthlyReport() {
  const report = await api('/reports/monthly?month=' + monthPicker.value);
  const s = report.summary;

  $('#page-sub').textContent = `${formatMonth(monthPicker.value)}, ${s.TransactionCount} transactions`;
  $('#r-income').textContent = money(s.TotalIncome);
  $('#r-expense').textContent = money(s.TotalExpense);
  $('#r-saved').textContent = money(s.Savings);
  $('#r-saved').className = 'value money ' + (s.Savings >= 0 ? 'in' : 'out');

  // ---- categories ranked by spending ----
  $('#rank-rows').innerHTML = report.categories.map((c) => `
    <tr>
      <td>${c.SpendRank}</td>
      <td>${esc(c.CategoryName)}</td>
      <td class="num money">${money(c.TotalSpent)}</td>
      <td class="num">${c.PercentOfTotal}%</td>
      <td><div class="share-bar"><span style="width:${c.PercentOfTotal}%"></span></div></td>
    </tr>`).join('');
  $('#rank-empty').classList.toggle('hidden', report.categories.length > 0);

  // ---- income by source ----
  $('#income-rows').innerHTML = report.income.map((i) => `
    <tr>
      <td>${esc(i.CategoryName)}</td>
      <td class="num">${i.TransactionCount}</td>
      <td class="num money in">${money(i.TotalIncome)}</td>
    </tr>`).join('');
  $('#income-empty').classList.toggle('hidden', report.income.length > 0);

  // ---- daily spending with running total ----
  if (dailyChart) dailyChart.destroy();
  const hasDaily = report.daily.length > 0;
  $('#daily-chart').parentElement.classList.toggle('hidden', !hasDaily);
  $('#daily-empty').classList.toggle('hidden', hasDaily);

  if (hasDaily) {
    dailyChart = new Chart($('#daily-chart'), {
      data: {
        labels: report.daily.map((d) => Number(String(d.TransactionDate).slice(8, 10))),
        datasets: [
          { type: 'line', label: 'Running total', data: report.daily.map((d) => d.RunningTotal),
            borderColor: CHART_COLORS.pine, backgroundColor: CHART_COLORS.pine, yAxisID: 'total', tension: 0.2, pointRadius: 2 },
          { type: 'bar', label: 'Spent that day', data: report.daily.map((d) => d.DailyExpense),
            backgroundColor: CHART_COLORS.expense, yAxisID: 'day', borderRadius: 2 }
        ]
      },
      options: {
        maintainAspectRatio: false,
        scales: {
          x: { grid: { display: false }, title: { display: true, text: 'Day of the month' } },
          day: { position: 'left', beginAtZero: true, title: { display: true, text: 'Spent that day' }, ticks: { callback: (v) => numberFormat.format(v) } },
          total: { position: 'right', beginAtZero: true, grid: { display: false }, title: { display: true, text: 'Running total' }, ticks: { callback: (v) => numberFormat.format(v) } }
        },
        plugins: { tooltip: { callbacks: { label: (c) => `${c.dataset.label}: ${money(c.parsed.y)}` } } }
      }
    });
  }
}

async function loadTrend() {
  const trend = await api('/reports/trend?months=12');

  $('#trend-rows').innerHTML = trend.slice().reverse().map((m) => {
    let change = '<span class="muted">first month</span>';
    if (m.ExpenseChange !== null) {
      const up = m.ExpenseChange > 0;
      const percent = m.ExpenseChangePercent === null ? '' : ` (${up ? '+' : ''}${m.ExpenseChangePercent}%)`;
      change = m.ExpenseChange === 0
        ? 'no change'
        : `<span class="change ${up ? 'up' : 'down'}">${up ? '&#9650;' : '&#9660;'} ${money(Math.abs(m.ExpenseChange))}${percent}</span>`;
    }
    return `
      <tr>
        <td class="date">${formatMonth(m.MonthStart)}</td>
        <td class="num money in">${money(m.TotalIncome)}</td>
        <td class="num money out">${money(m.TotalExpense)}</td>
        <td class="num money">${money(m.Savings)}</td>
        <td class="num">${change}</td>
      </tr>`;
  }).join('');
  $('#trend-empty').classList.toggle('hidden', trend.length > 0);
}

monthPicker.addEventListener('change', () => {
  if (monthPicker.value) loadMonthlyReport().catch((err) => toast(err.message, true));
});

if (startPage()) {
  monthPicker.value = currentMonthText();
  Promise.all([loadMonthlyReport(), loadTrend()]).catch((err) => toast(err.message, true));
}
