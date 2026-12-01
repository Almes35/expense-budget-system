// settings.js - profile, change password, connection check

const passwordForm = $('#password-form');

async function loadProfile() {
  const me = await api('/auth/me');
  $('#p-name').textContent = me.name;
  $('#p-email').textContent = me.email;
  $('#p-since').textContent = formatDate(me.memberSince);
}

async function checkConnection() {
  $('#c-api').textContent = CONFIG.API_BASE.startsWith('/') ? location.origin + CONFIG.API_BASE : CONFIG.API_BASE;
  try {
    const response = await fetch(CONFIG.API_BASE + '/health');
    const health = await response.json();
    $('#c-api-status').textContent = 'Running';
    $('#c-db-status').textContent = health.database === 'ok' ? 'Connected' : 'Not reachable: ' + (health.detail || 'unknown error');
  } catch (err) {
    $('#c-api-status').textContent = 'Not running';
    $('#c-db-status').textContent = 'Unknown';
  }
}

onSubmit(passwordForm, async () => {
  if (passwordForm.newPassword.value !== passwordForm.confirm.value) {
    throw new Error('The two new passwords do not match.');
  }
  await api('/auth/password', {
    method: 'PUT',
    body: {
      currentPassword: passwordForm.currentPassword.value,
      newPassword: passwordForm.newPassword.value
    }
  });
  passwordForm.reset();
  toast('Password changed.');
});

if (startPage()) {
  loadProfile().catch((err) => toast(err.message, true));
  checkConnection();
}
