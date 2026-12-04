'use strict';

const assert = require('node:assert/strict');
const { after, before, test } = require('node:test');
const os = require('node:os');
const app = require('./server');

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

test('la página identifica el pod y la versión', async () => {
  const response = await fetch(baseUrl);
  const html = await response.text();

  assert.equal(response.status, 200);
  assert.match(html, /Radar de réplicas/);
  assert.ok(html.includes(os.hostname()));
  assert.ok(html.includes(require('./package.json').version));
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
