// budgets.js - budgets (view vw_BudgetVsActual) and alerts (trigger trg_CheckBudget)

const budgetForm = $('#budget-form');

async function loadCategories() {
  const categories = await api('/categories');
  fillSelect(budgetForm.categoryId, categories.filter((c) => c.CategoryType === 'Expense'), 'CategoryID', 'CategoryName');
}

async function loadBudgets() {
  const month = budgetForm.month.value;
  const budgets = await api('/budgets?month=' + month);

  const limit = budgets.reduce((sum, b) => sum + b.LimitAmount, 0);
  const spent = budgets.reduce((sum, b) => sum + b.Spent, 0);
  $('#budget-title').textContent = `Budgets for ${formatMonth(month)}`;
  $('#budget-total').textContent = budgets.length ? `${money(spent)} of ${money(limit)} used` : '';

  $('#budget-list').innerHTML = budgets.map((b) => {
    const status = b.BudgetStatus.toLowerCase();                 // ok, warning, exceeded
    const width = Math.min(100, b.PercentUsed);
    const left = b.Remaining >= 0 ? `${money(b.Remaining)} left` : `${money(-b.Remaining)} over`;
    return `
      <div class="budget">
        <div class="budget-top">
          <span class="budget-name">${esc(b.CategoryName)} <span class="tag ${status}">${b.BudgetStatus === 'OK' ? 'On track' : b.BudgetStatus}</span></span>
          <span class="money">${money(b.Spent)} of ${money(b.LimitAmount)}</span>
        </div>
        <div class="meter ${status}" role="img" aria-label="${b.PercentUsed}% used"><span style="width:${width}%"></span></div>
        <div class="budget-bottom">
          <span>${b.PercentUsed}% used, ${left}</span>
          <span>
            <button type="button" class="link" data-change="${b.CategoryID}" data-limit="${b.LimitAmount}">Change limit</button>
            <button type="button" class="link danger" data-delete="${b.BudgetID}" data-name="${esc(b.CategoryName)}">Delete</button>
          </span>
        </div>
      </div>`;
  }).join('');
  $('#budget-empty').classList.toggle('hidden', budgets.length > 0);
}

async function loadAlerts() {
  const alerts = await api('/alerts');
  $('#alert-list').innerHTML = alerts.map((a) => `
    <div class="alert-item ${a.AlertType.toLowerCase()} ${a.IsRead ? 'read' : ''}">
      ${esc(a.Message)}
      <time>${esc(a.CreatedAt)}${a.IsRead ? ', read' : ''}</time>
    </div>`).join('');
  $('#alert-empty').classList.toggle('hidden', alerts.length > 0);

  const unread = alerts.filter((a) => !a.IsRead).length;
  $('#mark-read').classList.toggle('hidden', unread === 0);
  showAlertCount(unread);
}

onSubmit(budgetForm, async () => {
  const saved = await api('/budgets', {
    method: 'POST',
    body: {
      month: budgetForm.month.value,
      categoryId: budgetForm.categoryId.value,
      limitAmount: budgetForm.limitAmount.value
    }
  });
  toast(`Budget saved: ${saved.CategoryName}, ${money(saved.LimitAmount)}.`);
  budgetForm.limitAmount.value = '';
  await Promise.all([loadBudgets(), loadAlerts()]);
});

budgetForm.month.addEventListener('change', () => loadBudgets().catch((err) => toast(err.message, true)));

$('#budget-list').addEventListener('click', async (event) => {
  const { change, limit, name } = event.target.dataset;
  const deleteId = event.target.dataset.delete;

  if (change) {
    // put the budget back into the form so the limit can be changed
    budgetForm.categoryId.value = change;
    budgetForm.limitAmount.value = limit;
    budgetForm.limitAmount.focus();
  }

  if (deleteId) {
    if (!confirm(`Delete the ${name} budget? Its alerts are deleted too.`)) return;
    try {
      await api('/budgets/' + deleteId, { method: 'DELETE' });
      toast('Budget deleted.');
      await Promise.all([loadBudgets(), loadAlerts()]);
    } catch (err) {
      toast(err.message, true);
    }
  }
});

$('#mark-read').addEventListener('click', async () => {
  try {
    await api('/alerts/read', { method: 'POST', body: {} });
    await loadAlerts();
  } catch (err) {
    toast(err.message, true);
  }
});

if (startPage()) {
  budgetForm.month.value = currentMonthText();
  Promise.all([loadCategories(), loadBudgets(), loadAlerts()]).catch((err) => toast(err.message, true));
}
