// accounts.js - accounts, transfers (usp_TransferFunds) and categories

const transferForm = $('#transfer-form');
const accountForm = $('#account-form');
const categoryForm = $('#category-form');

async function loadAccounts() {
  const accounts = await api('/accounts');

  $('#account-rows').innerHTML = accounts.map((a) => `
    <tr>
      <td>${esc(a.AccountName)}</td>
      <td>${esc(a.AccountType)}</td>
      <td class="num money">${money(a.Balance)}</td>
    </tr>`).join('');
  $('#account-total').textContent = money(accounts.reduce((sum, a) => sum + a.Balance, 0));

  const options = accounts.map((a) => ({ ...a, Label: `${a.AccountName} (${money(a.Balance)})` }));
  fillSelect(transferForm.fromAccountId, options, 'AccountID', 'Label');
  fillSelect(transferForm.toAccountId, options, 'AccountID', 'Label');

  // start with two different accounts selected
  if (accounts.length > 1 && transferForm.fromAccountId.value === transferForm.toAccountId.value) {
    transferForm.toAccountId.selectedIndex = transferForm.fromAccountId.selectedIndex === 0 ? 1 : 0;
  }
}

async function loadCategories() {
  const categories = await api('/categories');

  const chip = (c) => c.TimesUsed > 0
    ? `<li class="locked" title="Used by ${c.TimesUsed} transactions">${esc(c.CategoryName)}</li>`
    : `<li>${esc(c.CategoryName)}<button type="button" data-delete="${c.CategoryID}" data-name="${esc(c.CategoryName)}" aria-label="Delete ${esc(c.CategoryName)}">&times;</button></li>`;

  $('#expense-chips').innerHTML = categories.filter((c) => c.CategoryType === 'Expense').map(chip).join('');
  $('#income-chips').innerHTML = categories.filter((c) => c.CategoryType === 'Income').map(chip).join('');
}

onSubmit(transferForm, async () => {
  await api('/transfers', {
    method: 'POST',
    body: {
      fromAccountId: transferForm.fromAccountId.value,
      toAccountId: transferForm.toAccountId.value,
      amount: transferForm.amount.value,
      note: transferForm.note.value
    }
  });
  toast(`Transferred ${money(transferForm.amount.value)}.`);
  transferForm.amount.value = '';
  transferForm.note.value = '';
  await loadAccounts();
});

onSubmit(accountForm, async () => {
  const account = await api('/accounts', {
    method: 'POST',
    body: {
      accountName: accountForm.accountName.value,
      accountType: accountForm.accountType.value,
      openingBalance: accountForm.openingBalance.value
    }
  });
  toast(`Account added: ${account.AccountName}.`);
  accountForm.reset();
  await loadAccounts();
});

onSubmit(categoryForm, async () => {
  const category = await api('/categories', {
    method: 'POST',
    body: {
      categoryName: categoryForm.categoryName.value,
      categoryType: categoryForm.categoryType.value
    }
  });
  toast(`Category added: ${category.CategoryName}.`);
  categoryForm.categoryName.value = '';
  await loadCategories();
});

document.querySelectorAll('.chips').forEach((list) => {
  list.addEventListener('click', async (event) => {
    const id = event.target.dataset.delete;
    if (!id) return;
    if (!confirm(`Delete the category ${event.target.dataset.name}?`)) return;
    try {
      await api('/categories/' + id, { method: 'DELETE' });
      toast('Category deleted.');
      await loadCategories();
    } catch (err) {
      toast(err.message, true);
    }
  });
});

if (startPage()) {
  Promise.all([loadAccounts(), loadCategories()]).catch((err) => toast(err.message, true));
}
