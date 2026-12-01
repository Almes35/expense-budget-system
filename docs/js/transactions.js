// transactions.js - add, filter, edit and delete transactions

const addForm = $('#add-form');
const filterForm = $('#filter-form');
const editForm = $('#edit-form');
const editDialog = $('#edit-dialog');

let accounts = [];
let categories = [];
let rows = [];            // the transactions currently shown
let editing = null;       // the row being edited

function categoriesOfType(type) {
  return categories.filter((c) => c.CategoryType === type);
}

function fillAddCategories() {
  const type = addForm.transactionType.value;
  fillSelect(addForm.categoryId, categoriesOfType(type), 'CategoryID', 'CategoryName');
}

async function loadLists() {
  [accounts, categories] = await Promise.all([api('/accounts'), api('/categories')]);

  fillSelect(addForm.accountId, accounts.map((a) => ({ ...a, Label: `${a.AccountName} (${money(a.Balance)})` })), 'AccountID', 'Label');
  fillAddCategories();

  fillSelect(filterForm.categoryId, categories, 'CategoryID', 'CategoryName', 'All categories');
  fillSelect(filterForm.accountId, accounts, 'AccountID', 'AccountName', 'All accounts');
}

async function loadRows() {
  const query = new URLSearchParams();
  ['month', 'type', 'categoryId', 'accountId'].forEach((name) => {
    if (filterForm[name].value) query.set(name, filterForm[name].value);
  });

  rows = await api('/transactions?' + query.toString());

  const income = rows.filter((r) => r.TransactionType === 'Income').reduce((sum, r) => sum + r.Amount, 0);
  const expense = rows.filter((r) => r.TransactionType === 'Expense').reduce((sum, r) => sum + r.Amount, 0);
  $('#list-title').textContent = `Transactions in ${formatMonth(filterForm.month.value)}`;
  $('#list-total').textContent = `${rows.length} rows, income ${money(income)}, expenses ${money(expense)}`;

  $('#rows').innerHTML = rows.map((row) => {
    const isTransfer = row.TransactionType.startsWith('Transfer');
    const isIn = row.TransactionType === 'Income' || row.TransactionType === 'TransferIn';
    const title = isTransfer ? (isIn ? 'Transfer in' : 'Transfer out') : row.CategoryName;
    return `
      <tr>
        <td class="date">${formatDate(row.TransactionDate)}</td>
        <td>${esc(title)}${row.Note ? `<span class="note">${esc(row.Note)}</span>` : ''}</td>
        <td>${esc(row.AccountName)}</td>
        <td class="num"><span class="money ${isIn ? 'in' : 'out'}">${isIn ? '+' : '-'} ${money(row.Amount)}</span></td>
        <td class="row-actions">${isTransfer ? '' : `
          <button type="button" class="link" data-edit="${row.TransactionID}">Edit</button>
          <button type="button" class="link danger" data-delete="${row.TransactionID}">Delete</button>`}
        </td>
      </tr>`;
  }).join('');
  $('#rows-empty').classList.toggle('hidden', rows.length > 0);
}

/* ---------- add ---------- */

addForm.querySelectorAll('input[name="transactionType"]').forEach((radio) => {
  radio.addEventListener('change', fillAddCategories);
});

onSubmit(addForm, async () => {
  const type = addForm.transactionType.value;
  const result = await api('/transactions', {
    method: 'POST',
    body: {
      transactionType: type,
      transactionDate: addForm.transactionDate.value,
      accountId: addForm.accountId.value,
      categoryId: addForm.categoryId.value,
      amount: addForm.amount.value,
      note: addForm.note.value
    }
  });

  // usp_AddTransaction returns what is left of the category budget (fn_RemainingBudget)
  let message = `${type} added.`;
  if (result.remainingBudget !== null && result.remainingBudget !== undefined) {
    message += result.remainingBudget >= 0
      ? ` ${money(result.remainingBudget)} left in this category's budget.`
      : ` This category is over budget by ${money(-result.remainingBudget)}.`;
  }
  toast(message, result.remainingBudget < 0);

  addForm.amount.value = '';
  addForm.note.value = '';
  filterForm.month.value = addForm.transactionDate.value.slice(0, 7);
  await Promise.all([loadLists(), loadRows()]);
  api('/alerts').then((alerts) => showAlertCount(alerts.filter((a) => !a.IsRead).length)).catch(() => {});
});

/* ---------- filter ---------- */

filterForm.addEventListener('change', () => loadRows().catch((err) => toast(err.message, true)));
filterForm.addEventListener('submit', (event) => event.preventDefault());

/* ---------- edit and delete ---------- */

$('#rows').addEventListener('click', async (event) => {
  const editId = event.target.dataset.edit;
  const deleteId = event.target.dataset.delete;

  if (editId) {
    editing = rows.find((r) => String(r.TransactionID) === editId);
    fillSelect(editForm.categoryId, categoriesOfType(editing.TransactionType), 'CategoryID', 'CategoryName');
    editForm.categoryId.value = editing.CategoryID;
    editForm.transactionDate.value = editing.TransactionDate;
    editForm.amount.value = editing.Amount;
    editForm.note.value = editing.Note || '';
    editDialog.showModal();
  }

  if (deleteId) {
    const row = rows.find((r) => String(r.TransactionID) === deleteId);
    if (!confirm(`Delete this ${row.TransactionType.toLowerCase()} of ${money(row.Amount)}? It stays visible in Change history.`)) return;
    try {
      await api('/transactions/' + deleteId, { method: 'DELETE' });
      toast('Transaction deleted.');
      await Promise.all([loadLists(), loadRows()]);
    } catch (err) {
      toast(err.message, true);
    }
  }
});

$('#edit-cancel').addEventListener('click', () => editDialog.close());

onSubmit(editForm, async () => {
  try {
    await api('/transactions/' + editing.TransactionID, {
      method: 'PUT',
      body: {
        categoryId: editForm.categoryId.value,
        amount: editForm.amount.value,
        transactionDate: editForm.transactionDate.value,
        note: editForm.note.value,
        rowVer: editing.RowVer          // the version we loaded; the database compares it
      }
    });
    editDialog.close();
    toast('Transaction updated.');
  } catch (err) {
    editDialog.close();
    toast(err.message, true);
  }
  await Promise.all([loadLists(), loadRows()]);
});

/* ---------- start ---------- */

if (startPage()) {
  addForm.transactionDate.value = todayText();
  filterForm.month.value = currentMonthText();
  loadLists().then(loadRows).catch((err) => toast(err.message, true));
}
