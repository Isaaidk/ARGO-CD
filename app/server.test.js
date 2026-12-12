'use strict';

const assert = require('node:assert/strict');
const { after, before, test } = require('node:test');
const os = require('node:os');
const app = require('./server');
const resolveReleaseVariant = require('./release');

let server;
let baseUrl;

before(async () => {
  server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  baseUrl = `http://127.0.0.1:${server.address().port}`;
});

after(async () => {
  await new Promise((resolve, reject) => {
    server.close((error) => (error ? reject(error) : resolve()));
  });
});

test('la página presenta el foro y el estado de los servicios', async () => {
  const response = await fetch(baseUrl);
  const html = await response.text();

  assert.equal(response.status, 200);
  assert.match(html, /MediForo/);
  assert.match(html, /Debates recientes/);
  assert.match(html, /Tráfico gradual/);
  assert.match(html, /Cambio por promoción/);
  assert.match(html, /radar-canary-preview/);
  assert.match(html, /radar-bluegreen-preview/);
  assert.match(html, /Servicios de la plataforma/);
  assert.match(html, /src="\/app\.js"/);
  assert.match(html, /\/api\/info/);
  assert.match(html, /id="services"/);
  assert.match(html, /No ingreses datos identificables/);
});

test('la página sirve los recursos estáticos del foro', async () => {
  const [stylesResponse, appResponse] = await Promise.all([
    fetch(`${baseUrl}/styles.css`),
    fetch(`${baseUrl}/app.js`)
  ]);
  const [styles, script] = await Promise.all([stylesResponse.text(), appResponse.text()]);

  assert.equal(stylesResponse.status, 200);
  assert.match(styles, /\.discussion-card/);
  assert.match(styles, /body\[data-release="v2"\]/);
  assert.equal(appResponse.status, 200);
  assert.match(script, /function renderDiscussions/);
  assert.match(script, /savedDiscussionIds/);
  assert.match(script, /applyReleaseVariant/);
});

test('la información de réplica expone hostname y versión', async () => {
  const response = await fetch(`${baseUrl}/api/info`);
  const body = await response.json();

  assert.equal(response.status, 200);
  assert.equal(body.hostname, os.hostname());
  assert.equal(body.version, require('./package.json').version);
  assert.equal(body.releaseVariant, 'v1');
});

test('resuelve las variantes v1 y v2 desde la versión de despliegue', () => {
  assert.equal(resolveReleaseVariant('v1'), 'v1');
  assert.equal(resolveReleaseVariant('v2'), 'v2');
  assert.equal(resolveReleaseVariant('2.0.0'), 'v2');
  assert.equal(resolveReleaseVariant('1.0.0'), 'v1');
});

test('el panel devuelve el estado diferenciado de los cinco Services', async () => {
  const originalFetch = global.fetch;
  const requestedUrls = [];

  global.fetch = async (url) => {
    requestedUrls.push(String(url));
    const serviceName = new URL(url).hostname.split('.')[0];
    return new Response(JSON.stringify({
      hostname: `${serviceName}-pod`,
      version: serviceName.includes('bluegreen') ? 'v2' : 'v1',
      message: 'ok'
    }), { status: 200, headers: { 'content-type': 'application/json' } });
  };

  try {
    const response = await originalFetch(`${baseUrl}/api/services`);
    const body = await response.json();

    assert.equal(response.status, 200);
    assert.equal(body.namespace, 'radar');
    assert.deepEqual(body.services.map((service) => service.name), [
      'radar',
      'radar-stable',
      'radar-canary-preview',
      'radar-bluegreen',
      'radar-bluegreen-preview'
    ]);
    assert.ok(body.services.every((service) => service.available));
    assert.equal(body.services[2].strategy, 'Canary');
    assert.equal(body.services[2].version, 'v1');
    assert.equal(body.services[4].strategy, 'Blue/Green');
    assert.equal(body.services[4].version, 'v2');
    assert.equal(requestedUrls.length, 5);
  } finally {
    global.fetch = originalFetch;
  }
});

test('el panel informa cuando un Service no está disponible', async () => {
  const originalFetch = global.fetch;

  global.fetch = async (url) => {
    const serviceName = new URL(url).hostname.split('.')[0];
    if (serviceName === 'radar-canary-preview') {
      return new Response('no disponible', { status: 503 });
    }

    return new Response(JSON.stringify({ hostname: 'pod', version: 'v1' }), {
      status: 200,
      headers: { 'content-type': 'application/json' }
    });
  };

  try {
    const response = await originalFetch(`${baseUrl}/api/services`);
    const body = await response.json();
    const preview = body.services.find((service) => service.name === 'radar-canary-preview');

    assert.equal(response.status, 200);
    assert.equal(preview.available, false);
    assert.equal(preview.error, 'HTTP 503');
  } finally {
    global.fetch = originalFetch;
  }
});

test('el endpoint de salud responde correctamente', async () => {
  const response = await fetch(`${baseUrl}/healthz`);

  assert.equal(response.status, 200);
  assert.equal(await response.text(), 'ok\n');
});

test('el endpoint de carga responde con el pod, la versión y la duración', async () => {
  const response = await fetch(`${baseUrl}/stress?seconds=1`);
  const body = await response.json();

  assert.equal(response.status, 200);
  assert.equal(body.hostname, os.hostname());
  assert.equal(body.version, require('./package.json').version);
  assert.equal(body.durationSeconds, 1);
  assert.equal(typeof body.checksum, 'number');
});

test('el endpoint de carga limita la duración y rechaza valores inválidos', async () => {
  const response = await fetch(`${baseUrl}/stress?seconds=11`);
  const body = await response.json();

  assert.equal(response.status, 400);
  assert.match(body.error, /entre 1 y 10/);
});
