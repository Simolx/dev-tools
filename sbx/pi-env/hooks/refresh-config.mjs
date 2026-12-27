#!/usr/bin/env node
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';

const here = path.dirname(fileURLToPath(import.meta.url));
const probeScript = path.join(here, 'probe-models.mjs');
const writeScript = path.join(here, 'write-config.mjs');
const env = process.env;
const probeFile = env.PI_ENV_PROBE_FILE || '/tmp/pi-env-probe.json';

function readJson(file) {
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch {
    return undefined;
  }
}

function runNode(script, childEnv) {
  return spawnSync(process.execPath, [script], { env: childEnv, encoding: 'utf8' });
}

const probeRun = runNode(probeScript, env);
if (probeRun.stderr) process.stderr.write(probeRun.stderr);

let probe = readJson(probeFile);
if (!probe || typeof probe !== 'object' || Array.isArray(probe) || Object.keys(probe).length === 0) {
  // No runtime metadata available (e.g. credential missing or network blocked):
  // keep the configuration written at install time.
  process.exit(0);
}

// Preserve metadata for models that the gateway did not report (e.g. an extra
// model with explicit values or a previous probe result).
const agentDir = env.PI_CODING_AGENT_DIR || path.join(os.homedir(), '.pi', 'agent');
const existing = readJson(path.join(agentDir, 'models.json'));
const providerId = env.PI_ENV_PROVIDER_ID || 'gateway';
const provider = existing?.providers?.[providerId];
if (provider && Array.isArray(provider.models)) {
  for (const model of provider.models) {
    if (!model || typeof model.id !== 'string' || !model.id) continue;
    if (!probe[model.id] || typeof probe[model.id] !== 'object' || Array.isArray(probe[model.id])) {
      probe[model.id] = {};
    }
    const target = probe[model.id];
    if (target.contextWindow == null && typeof model.contextWindow === 'number') target.contextWindow = model.contextWindow;
    if (target.maxTokens == null && typeof model.maxTokens === 'number') target.maxTokens = model.maxTokens;
    if (target.reasoning == null && typeof model.reasoning === 'boolean') target.reasoning = model.reasoning;
    if (target.input == null && Array.isArray(model.input)) target.input = model.input;
  }
}

const mergedFile = `${probeFile}.merged.json`;
fs.writeFileSync(mergedFile, `${JSON.stringify(probe)}\n`);
const writeRun = runNode(writeScript, { ...env, PI_ENV_PROBE_FILE: mergedFile, PI_ENV_REFRESH_ONLY: '1' });
try {
  fs.rmSync(mergedFile, { force: true });
} catch {
  // ignore cleanup failures
}
if (writeRun.stdout) process.stdout.write(writeRun.stdout);
if (writeRun.stderr) process.stderr.write(writeRun.stderr);
process.exit(writeRun.status ?? 1);
