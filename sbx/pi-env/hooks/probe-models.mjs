#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { parseProbeResponse } from './config-lib.mjs';

const OPENAI_COMPATIBLE_APIS = new Set(['openai-completions', 'openai-responses']);

function writeResult(file, value) {
  const dir = path.dirname(file);
  try {
    fs.mkdirSync(dir, { recursive: true });
    const tmp = `${file}.${process.pid}.tmp`;
    fs.writeFileSync(tmp, `${JSON.stringify(value, null, 2)}\n`);
    fs.renameSync(tmp, file);
  } catch (err) {
    process.stderr.write(`pi-env: warning: could not write probe file ${file}: ${err.message}\n`);
  }
}

async function main() {
  const env = process.env;
  const probeFile = env.PI_ENV_PROBE_FILE || '/tmp/pi-env-probe.json';
  const api = env.PI_ENV_API || 'openai-completions';
  if (!OPENAI_COMPATIBLE_APIS.has(api)) {
    writeResult(probeFile, {});
    return;
  }

  const baseUrl = env.PI_ENV_GATEWAY_BASE_URL || '';
  const modelId = env.PI_ENV_MODEL_ID || '';
  const apiKeyEnv = env.PI_ENV_API_KEY_ENV || 'PI_GATEWAY_API_KEY';
  const apiKey = env[apiKeyEnv] || '';
  if (!baseUrl || !modelId || !apiKey) {
    writeResult(probeFile, {});
    return;
  }

  const modelIds = [modelId];
  if (env.PI_ENV_EXTRA_MODELS_JSON) {
    try {
      const extra = JSON.parse(env.PI_ENV_EXTRA_MODELS_JSON);
      if (Array.isArray(extra)) {
        for (const item of extra) {
          if (item && typeof item.id === 'string' && item.id) modelIds.push(item.id);
        }
      }
    } catch {
      // Invalid extraModelsJson is validated later by write-config.mjs.
    }
  }

  const url = `${baseUrl.replace(/\/+$/, '')}/models`;
  try {
    const response = await fetch(url, {
      headers: { Authorization: `Bearer ${apiKey}` },
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) {
      process.stderr.write(`pi-env: warning: model probe ${url} returned HTTP ${response.status}\n`);
      writeResult(probeFile, {});
      return;
    }
    const body = await response.json();
    writeResult(probeFile, parseProbeResponse(body, modelIds));
  } catch (err) {
    process.stderr.write(`pi-env: warning: model probe failed: ${err.message}\n`);
    writeResult(probeFile, {});
  }
}

main().catch((err) => {
  process.stderr.write(`pi-env: warning: model probe failed: ${err.message}\n`);
  try {
    const probeFile = process.env.PI_ENV_PROBE_FILE || '/tmp/pi-env-probe.json';
    writeResult(probeFile, {});
  } catch {
    // ignore
  }
});
