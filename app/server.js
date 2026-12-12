'use strict';

const express = require('express');
const os = require('node:os');
const { performance } = require('node:perf_hooks');

const app = express();
const hostname = os.hostname();
const version = process.env.APP_VERSION || require('./package.json').version;
const message = process.env.APP_MESSAGE || 'Una respuesta, una réplica del clúster.';
const port = Number(process.env.PORT || 8080);
const namespace = process.env.POD_NAMESPACE || 'radar';
const rolloutServices = [
  {
    name: 'radar',
    strategy: 'Canary',
    role: 'Tráfico de aplicación; el peso se aproxima con la proporción de réplicas.',
    port: 8000
  },
  {
    name: 'radar-stable',
    strategy: 'Canary',
    role: 'Versión estable que atiende tráfico antes de completar la promoción.',
    port: 8001
  },
  {
    name: 'radar-canary-preview',
    strategy: 'Canary',
    role: 'Versión candidata para validar antes de promover cada etapa.',
    port: 8002
  },
  {
    name: 'radar-bluegreen',
    strategy: 'Blue/Green',
    role: 'Servicio activo; conserva la versión aprobada hasta promover.',
    port: 8003
  },
  {
    name: 'radar-bluegreen-preview',
    strategy: 'Blue/Green',
    role: 'Vista previa de la nueva versión antes de cambiar el servicio activo.',
    port: 8004
  }
];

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

app.get('/api/services', async (_request, response) => {
  const services = await Promise.all(rolloutServices.map(async (service) => {
    const url = `http://${service.name}.${namespace}.svc.cluster.local/api/info`;

    try {
      const result = await fetch(url, { signal: AbortSignal.timeout(2000) });
      if (!result.ok) {
        throw new Error(`HTTP ${result.status}`);
      }

      const info = await result.json();
      return {
        ...service,
        available: true,
        hostname: info.hostname,
        version: info.version
      };
    } catch (error) {
      const detail = error.name === 'TimeoutError' ? 'Tiempo de espera agotado' : error.message;
      return { ...service, available: false, error: detail };
    }
  }));

  response.json({ namespace, services });
});

app.get('/', (_request, response) => {
  response.type('html').send(`<!doctype html>
<html lang="es">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Radar de réplicas | Argo Rollouts</title>
  <style>
    :root { color-scheme: light; font-family: system-ui, sans-serif; color: #172554; background: #eff6ff; }
    * { box-sizing: border-box; }
    body { margin: 0; min-height: 100vh; padding: 2rem 0; }
    main { width: min(1120px, calc(100% - 2rem)); margin: 0 auto; padding: 2rem; border: 1px solid #bfdbfe; border-radius: 1rem; background: white; box-shadow: 0 12px 32px #1e3a8a18; }
    h1 { margin-top: 0; color: #1d4ed8; }
    .pod { padding: 1rem; border-radius: .6rem; background: #eff6ff; overflow-wrap: anywhere; }
    code { color: #0f766e; }
    a { color: #1d4ed8; }
    .section-heading { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: .75rem; margin-top: 2rem; }
    .section-heading h2 { margin: 0; }
    button { border: 0; border-radius: .5rem; padding: .65rem 1rem; color: white; background: #1d4ed8; font: inherit; cursor: pointer; }
    button:disabled { cursor: wait; opacity: .65; }
    .muted { color: #475569; }
    .services { display: grid; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: 1rem; margin-top: 1rem; }
    .service { min-width: 0; padding: 1rem; border: 1px solid #cbd5e1; border-radius: .75rem; background: #fff; }
    .service h3 { margin: 0; overflow-wrap: anywhere; }
    .service p { line-height: 1.5; }
    .badges { display: flex; flex-wrap: wrap; gap: .5rem; margin: .75rem 0; }
    .badge { display: inline-block; border-radius: 999px; padding: .2rem .65rem; font-size: .85rem; font-weight: 650; }
    .canary { color: #075985; background: #e0f2fe; }
    .bluegreen { color: #6b21a8; background: #f3e8ff; }
    .available { color: #166534; background: #dcfce7; }
    .unavailable { color: #991b1b; background: #fee2e2; }
    .service code { overflow-wrap: anywhere; }
    .service-command { padding: .6rem; border-radius: .4rem; background: #f1f5f9; }
    #services-message { min-height: 1.5rem; }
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
    <section aria-labelledby="services-title">
      <div class="section-heading">
        <h2 id="services-title">Servicios de Argo Rollouts</h2>
        <button id="refresh-services" type="button">Actualizar servicios</button>
      </div>
      <p class="muted">Namespace: <code id="namespace">${escapeHtml(namespace)}</code>. El estado y la versión se consultan directamente en cada Service del clúster.</p>
      <p id="services-message" class="muted" aria-live="polite">Cargando servicios…</p>
      <div id="services" class="services" aria-live="polite"></div>
    </section>
    <p class="muted">Para ver los pasos, pausas y promociones manuales, abre el Dashboard de Argo Rollouts en el puerto 3100.</p>
  </main>
  <script>
    const servicesElement = document.querySelector('#services');
    const messageElement = document.querySelector('#services-message');
    const refreshButton = document.querySelector('#refresh-services');

    function addText(parent, tag, text, className) {
      const element = document.createElement(tag);
      element.textContent = text;
      if (className) element.className = className;
      parent.append(element);
      return element;
    }

    function renderService(service) {
      const card = document.createElement('article');
      card.className = 'service';
      addText(card, 'h3', service.name);

      const badges = document.createElement('div');
      badges.className = 'badges';
      addText(badges, 'span', service.strategy, service.strategy === 'Canary' ? 'badge canary' : 'badge bluegreen');
      addText(badges, 'span', service.available ? 'Disponible' : 'No disponible', service.available ? 'badge available' : 'badge unavailable');
      card.append(badges);

      addText(card, 'p', service.role);
      if (service.available) {
        addText(card, 'p', 'Versión: ' + service.version);
        addText(card, 'p', 'Pod: ' + service.hostname);
      } else {
        addText(card, 'p', 'Detalle: ' + service.error);
      }

      const command = document.createElement('p');
      command.className = 'service-command';
      addText(command, 'code', 'kubectl port-forward -n ' + document.querySelector('#namespace').textContent + ' svc/' + service.name + ' ' + service.port + ':80');
      card.append(command);
      addText(card, 'p', 'Vista local: http://localhost:' + service.port);
      return card;
    }

    async function loadServices() {
      refreshButton.disabled = true;
      messageElement.textContent = 'Consultando los servicios…';
      try {
        const response = await fetch('/api/services');
        if (!response.ok) throw new Error('HTTP ' + response.status);
        const result = await response.json();
        servicesElement.replaceChildren(...result.services.map(renderService));
        const unavailable = result.services.filter((service) => !service.available).length;
        messageElement.textContent = unavailable
          ? unavailable + ' de ' + result.services.length + ' servicios no están disponibles; revisa el estado del Rollout.'
          : 'Los cinco servicios están disponibles.';
      } catch (error) {
        messageElement.textContent = 'No se pudo cargar el estado de los servicios: ' + error.message;
      } finally {
        refreshButton.disabled = false;
      }
    }

    refreshButton.addEventListener('click', loadServices);
    loadServices();
    window.setInterval(loadServices, 10000);
  </script>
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
