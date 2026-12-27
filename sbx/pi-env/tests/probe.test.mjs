import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';

const execFileAsync = promisify(execFile);
const probeScript = path.resolve('sbx/pi-env/hooks/probe-models.mjs');

function baseEnv(overrides = {}) {
  return {
    PATH: process.env.PATH,
    HOME: process.env.HOME,
    PI_ENV_GATEWAY_BASE_URL: 'http://127.0.0.1:1/v1',
    PI_ENV_API: 'openai-completions',
    PI_ENV_MODEL_ID: 'example/model-a',
    PI_ENV_EXTRA_MODELS_JSON: '',
    PI_ENV_API_KEY_ENV: 'PI_GATEWAY_API_KEY',
    PI_GATEWAY_API_KEY: 'placeholder',
    ...overrides,
  };
}

async function runProbe(env) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pi-env-probe-test-'));
  const probeFile = path.join(dir, 'probe.json');
  await execFileAsync(process.execPath, [probeScript], {
    env: baseEnv({ PI_ENV_PROBE_FILE: probeFile, ...env }),
    encoding: 'utf8',
  });
  return JSON.parse(fs.readFileSync(probeFile, 'utf8'));
}

test('probe writes metadata from /models response', async () => {
  let authHeader = '';
  const server = http.createServer((req, res) => {
    authHeader = req.headers.authorization || '';
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(
      JSON.stringify({
        data: [
          {
            id: 'example/model-a',
            context_length: 1048576,
            max_completion_tokens: 393216,
            supports_reasoning: true,
          },
        ],
      }),
    );
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  try {
    const result = await runProbe({ PI_ENV_GATEWAY_BASE_URL: `http://127.0.0.1:${port}/v1` });
    assert.deepEqual(result, {
      'example/model-a': {
        contextWindow: 1048576,
        maxTokens: 393216,
        reasoning: true,
      },
    });
    assert.equal(authHeader, 'Bearer placeholder');
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('probe writes {} on HTTP 500 and still exits 0', async () => {
  const server = http.createServer((req, res) => {
    res.writeHead(500);
    res.end('error');
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  try {
    const result = await runProbe({ PI_ENV_GATEWAY_BASE_URL: `http://127.0.0.1:${port}/v1` });
    assert.deepEqual(result, {});
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('probe writes {} on connection failure and still exits 0', async () => {
  const result = await runProbe({ PI_ENV_GATEWAY_BASE_URL: 'http://127.0.0.1:1/v1' });
  assert.deepEqual(result, {});
});

test('probe skips non-OpenAI-compatible API without making requests', async () => {
  let requests = 0;
  const server = http.createServer((req, res) => {
    requests += 1;
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ data: [] }));
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  try {
    const result = await runProbe({
      PI_ENV_API: 'anthropic-messages',
      PI_ENV_GATEWAY_BASE_URL: `http://127.0.0.1:${port}/v1`,
    });
    assert.deepEqual(result, {});
    assert.equal(requests, 0);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});
