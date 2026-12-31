import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';

const execFileAsync = promisify(execFile);
const writeConfig = path.resolve('sbx/pi-env/hooks/write-config.mjs');

async function runWriteConfig(overrides = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pi-env-write-config-'));
  const env = {
    PATH: process.env.PATH,
    HOME: process.env.HOME,
    PI_CODING_AGENT_DIR: dir,
    PI_ENV_PROBE_FILE: path.join(dir, 'missing-probe.json'),
    PI_ENV_GATEWAY_HOST: 'gateway.example.com',
    PI_ENV_GATEWAY_PORT: '443',
    PI_ENV_GATEWAY_BASE_URL: 'https://gateway.example.com/v1',
    PI_ENV_PROVIDER_ID: 'gateway',
    PI_ENV_MODEL_ID: 'example/model-a',
    PI_ENV_DEFAULT_MODEL_ID: '',
    PI_ENV_API_KEY_ENV: 'PI_GATEWAY_API_KEY',
    PI_ENV_PACKAGE_PROFILE: 'baseline',
    ...overrides,
  };
  await execFileAsync(process.execPath, [writeConfig], { env, encoding: 'utf8' });
  return dir;
}

test('write-config writes a baseline pstack-models.md mapping all aliases to the gateway model', async () => {
  const dir = await runWriteConfig();
  const sheet = fs.readFileSync(path.join(dir, 'pstack-models.md'), 'utf8');
  assert.match(sheet, /^pi models: opus=gateway\/example\/model-a, fable=gateway\/example\/model-a, sonnet=gateway\/example\/model-a, haiku=gateway\/example\/model-a$/m);
  assert.match(sheet, /^session hook: on$/m);
  const envRecord = JSON.parse(fs.readFileSync(path.join(dir, '.pi-env.json'), 'utf8'));
  assert.equal(envRecord.version, '0.3.0');
  assert.equal(envRecord.packageProfile, 'baseline');
});

test('write-config uses defaultModelId in pstack-models.md when set', async () => {
  const dir = await runWriteConfig({
    PI_ENV_MODEL_ID: 'example/model-a',
    PI_ENV_DEFAULT_MODEL_ID: 'example/default-b',
    PI_ENV_EXTRA_MODELS_JSON: JSON.stringify([{ id: 'example/default-b' }]),
  });
  const sheet = fs.readFileSync(path.join(dir, 'pstack-models.md'), 'utf8');
  assert.match(sheet, /^pi models: opus=gateway\/example\/default-b, fable=gateway\/example\/default-b, sonnet=gateway\/example\/default-b, haiku=gateway\/example\/default-b$/m);
});

test('write-config skips pstack-models.md for packageProfile=minimal', async () => {
  const dir = await runWriteConfig({ PI_ENV_PACKAGE_PROFILE: 'minimal' });
  assert.equal(fs.existsSync(path.join(dir, 'pstack-models.md')), false);
  const envRecord = JSON.parse(fs.readFileSync(path.join(dir, '.pi-env.json'), 'utf8'));
  assert.equal(envRecord.packageProfile, 'minimal');
});

test('write-config refresh-only mode preserves a user-edited pstack-models.md', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pi-env-write-config-refresh-'));
  fs.writeFileSync(path.join(dir, 'pstack-models.md'), '# custom pstack sheet\n');
  const env = {
    PATH: process.env.PATH,
    HOME: process.env.HOME,
    PI_CODING_AGENT_DIR: dir,
    PI_ENV_PROBE_FILE: path.join(dir, 'missing-probe.json'),
    PI_ENV_GATEWAY_HOST: 'gateway.example.com',
    PI_ENV_GATEWAY_PORT: '443',
    PI_ENV_GATEWAY_BASE_URL: 'https://gateway.example.com/v1',
    PI_ENV_PROVIDER_ID: 'gateway',
    PI_ENV_MODEL_ID: 'example/model-a',
    PI_ENV_API_KEY_ENV: 'PI_GATEWAY_API_KEY',
    PI_ENV_PACKAGE_PROFILE: 'baseline',
    PI_ENV_REFRESH_ONLY: '1',
  };
  await execFileAsync(process.execPath, [writeConfig], { env, encoding: 'utf8' });
  assert.equal(fs.readFileSync(path.join(dir, 'pstack-models.md'), 'utf8'), '# custom pstack sheet\n');
});
