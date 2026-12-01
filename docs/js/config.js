// config.js - the only file you need to edit if your setup is different

const API_PORT = 3000;          // must match PORT in backend/.env

const CONFIG = {
  // Opened from the Node server (http://localhost:3000): the API is at the same address.
  // Opened from GitHub Pages or any other address: the API is expected on this computer.
  API_BASE:
    ['localhost', '127.0.0.1'].includes(location.hostname) && location.port === String(API_PORT)
      ? '/api'
      : `http://localhost:${API_PORT}/api`,

  CURRENCY: 'Rs'                // shown in front of every amount
};
