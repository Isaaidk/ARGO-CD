'use strict';

const express = require('express');
const os = require('node:os');
const path = require('node:path');
const { performance } = require('node:perf_hooks');
const resolveReleaseVariant = require('./release');

const app = express();
const hostname = os.hostname();
const version = process.env.APP_VERSION || require('./package.json').version;
const releaseVariant = resolveReleaseVariant(version);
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
  response.json({ hostname, version, releaseVariant, message });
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

app.use(express.static(path.join(__dirname, 'public')));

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
