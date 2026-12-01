// audit.js - history written by the trigger trg_AuditTransaction

async function loadAudit() {
  const rows = await api('/audit');

  $('#audit-rows').innerHTML = rows.map((r) => `
    <tr>
      <td class="date">${esc(r.ChangedAt)}</td>
      <td><span class="tag ${r.ActionType.toLowerCase()}">${r.ActionType === 'UPDATE' ? 'Edited' : 'Deleted'}</span></td>
      <td>#${r.TransactionID}</td>
      <td class="num money">${r.OldAmount === null ? '' : money(r.OldAmount)}</td>
      <td class="num money">${r.NewAmount === null ? '<span class="muted">none</span>' : money(r.NewAmount)}</td>
      <td>${esc(r.Details || '')}</td>
    </tr>`).join('');
  $('#audit-empty').classList.toggle('hidden', rows.length > 0);
}

if (startPage()) {
  loadAudit().catch((err) => toast(err.message, true));
}
