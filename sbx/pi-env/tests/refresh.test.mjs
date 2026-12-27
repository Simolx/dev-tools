import test from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';

const execFileAsync = promisify(execFile);
const refreshScript = path.resolve('sbx/pi-env/hooks/refresh-config.mjs');

function existingModels() {
  return {
    $schema: 'https://pi.dev/schemas/models.schema.json',
    providers: {
      gateway: {
        name: 'Custom Gateway',
        baseUrl: 'https://gateway.example.com/v1',
        api: 'openai-completions',
        apiKey: '$PI_GATEWAY_API_KEY',
        models: [
          {
            id: 'primary',
            name: 'primary',
            contextWindow: 128000,
            maxTokens: 16384,
            reasoning: false,
            input: ['text'],
            cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
          },
          {
            id: 'extra',
            name: 'extra',
            contextWindow: 111,
            maxTokens: 222,
            reasoning: false,
            input: ['text'],
            cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
          },
        ],
      },
    },
  };
}

async function runRefresh({ port, serverHandler }) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pi-env-refresh-test-'));
  const modelsFile = path.join(dir, 'models.json');
  fs.writeFileSync(modelsFile, `${JSON.stringify(existingModels(), null, 2)}\n`);
  const server = http.createServer(serverHandler);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const actualPort = port ?? server.address().port;
  try {
    const env = {
      PATH: process.env.PATH,
      HOME: process.env.HOME,
      PI_CODING_AGENT_DIR: dir,
      PI_ENV_PROBE_FILE: path.join(dir, 'probe.json'),
      PI_ENV_GATEWAY_HOST: '127.0.0.1',
      PI_ENV_GATEWAY_PORT: String(actualPort),
      PI_ENV_GATEWAY_BASE_URL: `http://127.0.0.1:${actualPort}/v1`,
      PI_ENV_ALLOW_INSECURE_HTTP: 'true',
      PI_ENV_API: 'openai-completions',
      PI_ENV_PROVIDER_ID: 'gateway',
      PI_ENV_MODEL_ID: 'primary',
      PI_ENV_EXTRA_MODELS_JSON: '[{"id":"extra"}]',
      PI_ENV_API_KEY_ENV: 'PI_GATEWAY_API_KEY',
      PI_GATEWAY_API_KEY: 'placeholder',
    };
    const result = await execFileAsync(process.execPath, [refreshScript], { env, encoding: 'utf8' });
    return { dir, result, models: JSON.parse(fs.readFileSync(modelsFile, 'utf8')) };
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

test('refresh-config updates probe metadata and preserves existing extra model metadata', async () => {
  const { dir, models } = await runRefresh({
    serverHandler: (req, res) => {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(
        JSON.stringify({
          data: [{ id: 'primary', context_length: 200000, max_completion_tokens: 1000, supports_reasoning: true }],
        }),
      );
    },
  });
  const provider = models.providers.gateway;
  const primary = provider.models.find((m) => m.id === 'primary');
  const extra = provider.models.find((m) => m.id === 'extra');
  assert.equal(primary.contextWindow, 200000);
  assert.equal(primary.maxTokens, 1000);
  assert.equal(primary.reasoning, true);
  assert.equal(extra.contextWindow, 111);
  assert.equal(extra.maxTokens, 222);
  const envRecord = JSON.parse(fs.readFileSync(path.join(dir, '.pi-env.json'), 'utf8'));
  assert.equal(envRecord.metadata.sources.contextWindow, 'probe');
  assert.equal(envRecord.metadata.sources.maxTokens, 'probe');
  assert.equal(envRecord.metadata.sources.reasoning, 'probe');
});

test('refresh-config leaves existing models.json untouched when probe fails', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pi-env-refresh-fail-'));
  const modelsFile = path.join(dir, 'models.json');
  const original = `${JSON.stringify(existingModels(), null, 2)}\n`;
  fs.writeFileSync(modelsFile, original);
  const server = http.createServer((req, res) => {
    res.writeHead(500);
    res.end('error');
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  try {
    const env = {
      PATH: process.env.PATH,
      HOME: process.env.HOME,
      PI_CODING_AGENT_DIR: dir,
      PI_ENV_PROBE_FILE: path.join(dir, 'probe.json'),
      PI_ENV_GATEWAY_HOST: '127.0.0.1',
      PI_ENV_GATEWAY_PORT: String(port),
      PI_ENV_GATEWAY_BASE_URL: `http://127.0.0.1:${port}/v1`,
      PI_ENV_ALLOW_INSECURE_HTTP: 'true',
      PI_ENV_API: 'openai-completions',
      PI_ENV_PROVIDER_ID: 'gateway',
      PI_ENV_MODEL_ID: 'primary',
      PI_ENV_EXTRA_MODELS_JSON: '[{"id":"extra"}]',
      PI_ENV_API_KEY_ENV: 'PI_GATEWAY_API_KEY',
      PI_GATEWAY_API_KEY: 'placeholder',
    };
    await execFileAsync(process.execPath, [refreshScript], { env, encoding: 'utf8' });
    assert.equal(fs.readFileSync(modelsFile, 'utf8'), original);
    assert.equal(fs.existsSync(path.join(dir, '.pi-env.json')), false);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('refresh-config preserves user settings and packages on startup', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pi-env-refresh-settings-'));
  fs.writeFileSync(path.join(dir, 'models.json'), `${JSON.stringify(existingModels(), null, 2)}\n`);
  const settingsFile = path.join(dir, 'settings.json');
  const originalSettings = {
    defaultProjectTrust: 'always',
    defaultThinkingLevel: 'low',
    defaultTools: ['read'],
    packages: ['npm:user-pkg@1.2.3'],
    custom: 'keep',
    compaction: { modelOverrides: { 'gateway/other': { reserveTokens: 1234 } } },
  };
  fs.writeFileSync(settingsFile, `${JSON.stringify(originalSettings, null, 2)}\n`);
  const server = http.createServer((req, res) => {
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ data: [{ id: 'primary', context_length: 200000, max_completion_tokens: 1000, supports_reasoning: true }] }));
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  try {
    const env = {
      PATH: process.env.PATH,
      HOME: process.env.HOME,
      PI_CODING_AGENT_DIR: dir,
      PI_ENV_PROBE_FILE: path.join(dir, 'probe.json'),
      PI_ENV_GATEWAY_HOST: '127.0.0.1',
      PI_ENV_GATEWAY_PORT: String(port),
      PI_ENV_GATEWAY_BASE_URL: `http://127.0.0.1:${port}/v1`,
      PI_ENV_ALLOW_INSECURE_HTTP: 'true',
      PI_ENV_API: 'openai-completions',
      PI_ENV_PROVIDER_ID: 'gateway',
      PI_ENV_MODEL_ID: 'primary',
      PI_ENV_EXTRA_MODELS_JSON: '[{"id":"extra"}]',
      PI_ENV_API_KEY_ENV: 'PI_GATEWAY_API_KEY',
      PI_GATEWAY_API_KEY: 'placeholder',
    };
    await execFileAsync(process.execPath, [refreshScript], { env, encoding: 'utf8' });
    const settings = JSON.parse(fs.readFileSync(settingsFile, 'utf8'));
    assert.deepEqual(settings.packages, ['npm:user-pkg@1.2.3']);
    assert.equal(settings.defaultThinkingLevel, 'low');
    assert.deepEqual(settings.defaultTools, ['read']);
    assert.equal(settings.custom, 'keep');
    assert.equal(settings.defaultProjectTrust, 'always');
    assert.equal(settings.compaction.modelOverrides['gateway/other'].reserveTokens, 1234);
    assert.equal(settings.compaction.modelOverrides['gateway/primary'].reserveTokens, 50000);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('refresh-config preserves existing metadata for partial or empty probe entries', async () => {
  for (const entry of [
    { id: 'primary', context_length: 200000 },
    { id: 'primary', unknown_field: 1 },
  ]) {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pi-env-refresh-partial-'));
    const models = existingModels();
    models.providers.gateway.models[0].contextWindow = 1048576;
    models.providers.gateway.models[0].maxTokens = 393216;
    models.providers.gateway.models[0].reasoning = true;
    fs.writeFileSync(path.join(dir, 'models.json'), `${JSON.stringify(models, null, 2)}\n`);
    const server = http.createServer((req, res) => {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ data: [entry] }));
    });
    await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
    const { port } = server.address();
    try {
      const env = {
        PATH: process.env.PATH,
        HOME: process.env.HOME,
        PI_CODING_AGENT_DIR: dir,
        PI_ENV_PROBE_FILE: path.join(dir, 'probe.json'),
        PI_ENV_GATEWAY_HOST: '127.0.0.1',
        PI_ENV_GATEWAY_PORT: String(port),
        PI_ENV_GATEWAY_BASE_URL: `http://127.0.0.1:${port}/v1`,
        PI_ENV_ALLOW_INSECURE_HTTP: 'true',
        PI_ENV_API: 'openai-completions',
        PI_ENV_PROVIDER_ID: 'gateway',
        PI_ENV_MODEL_ID: 'primary',
        PI_ENV_EXTRA_MODELS_JSON: '[{"id":"extra"}]',
        PI_ENV_API_KEY_ENV: 'PI_GATEWAY_API_KEY',
        PI_GATEWAY_API_KEY: 'placeholder',
      };
      await execFileAsync(process.execPath, [refreshScript], { env, encoding: 'utf8' });
      const updated = JSON.parse(fs.readFileSync(path.join(dir, 'models.json'), 'utf8'));
      const primary = updated.providers.gateway.models.find((m) => m.id === 'primary');
      if (entry.context_length) {
        assert.equal(primary.contextWindow, 200000);
      } else {
        assert.equal(primary.contextWindow, 1048576);
      }
      assert.equal(primary.maxTokens, 393216);
      assert.equal(primary.reasoning, true);
    } finally {
      await new Promise((resolve) => server.close(resolve));
    }
  }
});
