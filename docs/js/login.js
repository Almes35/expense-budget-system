// login.js - log in and create account

if (getToken()) location.href = 'index.html';

const loginForm = $('#login-form');
const registerForm = $('#register-form');

function show(which) {
  $('#login-view').classList.toggle('hidden', which !== 'login');
  $('#register-view').classList.toggle('hidden', which !== 'register');
}

$('#show-register').addEventListener('click', () => show('register'));
$('#show-login').addEventListener('click', () => show('login'));

// Fills the form with the sample account created by database/05_seed_data.sql
$('#use-demo').addEventListener('click', () => {
  show('login');
  loginForm.email.value = 'demo@expense.local';
  loginForm.password.value = 'Demo@1234';
  loginForm.querySelector('button[type="submit"]').focus();
});

loginForm.addEventListener('submit', async (event) => {
  event.preventDefault();
  const message = $('#login-message');
  setMessage(message, 'Logging in...');
  try {
    const result = await api('/auth/login', {
      method: 'POST',
      body: { email: loginForm.email.value, password: loginForm.password.value }
    });
    saveSession(result.token, result.user);
    location.href = 'index.html';
  } catch (err) {
    setMessage(message, err.message, 'error');
  }
});

registerForm.addEventListener('submit', async (event) => {
  event.preventDefault();
  const message = $('#register-message');

  if (registerForm.password.value !== registerForm.confirm.value) {
    setMessage(message, 'The two passwords do not match.', 'error');
    return;
  }

  setMessage(message, 'Creating your account...');
  try {
    const result = await api('/auth/register', {
      method: 'POST',
      body: {
        fullName: registerForm.fullName.value,
        email: registerForm.email.value,
        password: registerForm.password.value
      }
    });
    saveSession(result.token, result.user);
    location.href = 'index.html';
  } catch (err) {
    setMessage(message, err.message, 'error');
  }
});

// Tell the user early if the backend is not running
api('/health').catch(() => {});
