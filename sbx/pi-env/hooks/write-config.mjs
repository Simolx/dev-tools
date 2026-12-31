#!/usr/bin/env node
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  parseArgsFromEnv,
  validateArgs,
  resolveMetadata,
  buildModelsConfig,
  buildSettingsPatch,
  mergeSettings,
  buildEnvRecord,
  buildPstackModelsSheet,
} from './config-lib.mjs';

function writeJsonAtomic(file, value) {
  const dir = path.dirname(file);
  fs.mkdirSync(dir, { recursive: true });
  const tmp = `${file}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, `${JSON.stringify(value, null, 2)}\n`);
  fs.renameSync(tmp, file);
}

function writeTextAtomic(file, text) {
  const dir = path.dirname(file);
  fs.mkdirSync(dir, { recursive: true });
  const tmp = `${file}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, text);
  fs.renameSync(tmp, file);
}

function readJsonFile(file) {
  if (!fs.existsSync(file)) return undefined;
  const text = fs.readFileSync(file, 'utf8');
  try {
    return JSON.parse(text);
  } catch (err) {
    throw new Error(`pi-env: existing ${file} is not valid JSON: ${err.message}`);
  }
}

function main() {
  const env = process.env;
  const args = validateArgs(parseArgsFromEnv(env));
  const agentDir = env.PI_CODING_AGENT_DIR || path.join(os.homedir(), '.pi', 'agent');
  const probeFile = env.PI_ENV_PROBE_FILE || '/tmp/pi-env-probe.json';

  let probe = {};
  if (fs.existsSync(probeFile)) {
    try {
      const parsed = JSON.parse(fs.readFileSync(probeFile, 'utf8'));
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) probe = parsed;
    } catch (err) {
      process.stderr.write(`pi-env: warning: ignoring invalid probe file ${probeFile}: ${err.message}\n`);
    }
  }

  const metadata = resolveMetadata({ args, probe });
  const modelsConfig = buildModelsConfig({ args, metadata, probe });
  const settingsPatch = buildSettingsPatch({ args, metadata });

  const modelsFile = path.join(agentDir, 'models.json');
  const settingsFile = path.join(agentDir, 'settings.json');
  const envFile = path.join(agentDir, '.pi-env.json');
  const pstackModelsFile = path.join(agentDir, 'pstack-models.md');

  const existingSettings = readJsonFile(settingsFile);
  if (existingSettings !== undefined && (existingSettings === null || typeof existingSettings !== 'object' || Array.isArray(existingSettings))) {
    throw new Error(`pi-env: existing ${settingsFile} must be a JSON object`);
  }
  const refreshOnly = env.PI_ENV_REFRESH_ONLY === '1';
  const mergedSettings = refreshOnly && existingSettings !== undefined
    ? mergeSettings(existingSettings, { compaction: settingsPatch.compaction })
    : mergeSettings(existingSettings ?? {}, settingsPatch);
  const models = modelsConfig.providers[args.providerId].models.map((model) => model.id);
  const envRecord = buildEnvRecord({ args, metadata, models });

  writeJsonAtomic(modelsFile, modelsConfig);
  writeJsonAtomic(settingsFile, mergedSettings);
  writeJsonAtomic(envFile, envRecord);
  if (args.packageProfile !== 'minimal' && !refreshOnly) {
    writeTextAtomic(pstackModelsFile, buildPstackModelsSheet(args));
  }

  const src = metadata.sources;
  const packageCount = Array.isArray(mergedSettings.packages) ? mergedSettings.packages.length : 0;
  process.stdout.write(`pi-env: provider=${args.providerId} model=${args.modelId} default=${envRecord.defaultModelId}\n`);
  process.stdout.write(
    `pi-env: metadata contextWindow=${metadata.contextWindow}(${src.contextWindow}) maxTokens=${metadata.maxTokens}(${src.maxTokens}) reasoning=${metadata.reasoning}(${src.reasoning}) input=${metadata.input.join('+')}(${src.input})\n`,
  );
  process.stdout.write(`pi-env: packages=${packageCount} models=${models.length} agentDir=${agentDir}\n`);
}

try {
  main();
} catch (err) {
  const message = err instanceof Error ? err.message : String(err);
  process.stderr.write(message.startsWith('pi-env: ') ? `${message}\n` : `pi-env: ${message}\n`);
  process.exit(1);
}
