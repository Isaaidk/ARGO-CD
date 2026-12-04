'use strict';

const express = require('express');
const os = require('node:os');
const { performance } = require('node:perf_hooks');

const app = express();
const hostname = os.hostname();
const version = process.env.APP_VERSION || require('./package.json').version;
const message = process.env.APP_MESSAGE || 'Una respuesta, una réplica del clúster.';
const port = Number(process.env.PORT || 8080);

function escapeHtml(value) {
  return String(value).replace(/[&<>"']/g, (character) => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;'
  })[character]);
}

function burnCpu(seconds) {
  const deadline = performance.now() + seconds * 1000;
  let checksum = 1;

  while (performance.now() < deadline) {
    checksum = (Math.imul(checksum, 1664525) + 1013904223) | 0;
  }

  return checksum >>> 0;
}

app.get('/healthz', (_request, response) => {
  response.status(200).send('ok\n');
});

app.get('/api/info', (_request, response) => {
  response.json({ hostname, version, message });
});

app.get('/', (_request, response) => {
  response.type('html').send(`<!doctype html>
<html lang="es">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Radar de réplicas</title>
  <style>
    :root { color-scheme: light; font-family: system-ui, sans-serif; color: #172554; background: #eff6ff; }
    * { box-sizing: border-box; }
    body { margin: 0; min-height: 100vh; display: grid; place-items: center; }
    main { width: min(680px, calc(100% - 2rem)); padding: 2rem; border: 1px solid #bfdbfe; border-radius: 1rem; background: white; box-shadow: 0 12px 32px #1e3a8a18; }
    h1 { margin-top: 0; color: #1d4ed8; }
    .pod { padding: 1rem; border-radius: .6rem; background: #eff6ff; overflow-wrap: anywhere; }
    code { color: #0f766e; }
    a { color: #1d4ed8; }
  </style>
</head>
<body>
  <main>
    <h1>Radar de réplicas</h1>
    <p>${escapeHtml(message)}</p>
    <div class="pod">
      <p><strong>Pod (hostname):</strong> <code>${escapeHtml(hostname)}</code></p>
      <p><strong>Versión:</strong> <code>${escapeHtml(version)}</code></p>
    </div>
    <p>Genera carga para observar el HPA: <a href="/stress?seconds=5">/stress?seconds=5</a></p>
    <p>Información JSON: <a href="/api/info">/api/info</a></p>
  </main>
</body>
</html>`);
});

function handleStress(request, response) {
  const rawSeconds = request.query.seconds === undefined ? '5' : request.query.seconds;
  if (typeof rawSeconds !== 'string' || !/^\d+$/.test(rawSeconds)) {
    return response.status(400).json({ error: 'seconds debe ser un entero entre 1 y 10.' });
  }

  const seconds = Number(rawSeconds);
  if (seconds < 1 || seconds > 10) {
    return response.status(400).json({ error: 'seconds debe ser un entero entre 1 y 10.' });
  }

  const checksum = burnCpu(seconds);
  return response.json({ hostname, version, durationSeconds: seconds, checksum });
}

app.get('/stress', handleStress);
app.get('/carga', handleStress);

if (require.main === module) {
  app.listen(port, '0.0.0.0', () => {
    console.log(`Radar de réplicas escuchando en el puerto ${port}`);
  });
}

module.exports = app;
