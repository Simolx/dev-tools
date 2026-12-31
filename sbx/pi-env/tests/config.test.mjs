import test from 'node:test';
import assert from 'node:assert/strict';
import {
  DEFAULTS,
  BASELINE_PACKAGES,
  VALID_APIS,
  parseArgsFromEnv,
  validateArgs,
  parseProbeResponse,
  resolveMetadata,
  buildModelsConfig,
  buildSettingsPatch,
  mergeSettings,
  buildEnvRecord,
  buildPstackModelsSheet,
} from '../hooks/config-lib.mjs';

function baseArgs(overrides = {}) {
  return {
    gatewayHost: 'gateway.example.com',
    gatewayPort: '443',
    gatewayBaseUrl: 'https://gateway.example.com/v1',
    api: 'openai-completions',
    allowInsecureHttp: 'false',
    providerId: 'gateway',
    modelId: 'example/model-a',
    defaultModelId: '',
    apiKeyEnv: 'PI_GATEWAY_API_KEY',
    authHeader: 'auto',
    extraModelsJson: '',
    thinkingLevelMapJson: '',
    contextWindow: '',
    maxTokens: '',
    reasoning: 'auto',
    input: 'text',
    defaultThinkingLevel: 'medium',
    compactionReserveTokens: '',
    packageProfile: 'baseline',
    ...overrides,
  };
}

function argsWith(overrides = {}) {
  return validateArgs(baseArgs(overrides));
}

test('defaults when no args and no probe', () => {
  const metadata = resolveMetadata({ args: argsWith(), probe: {} });
  assert.equal(metadata.contextWindow, DEFAULTS.contextWindow);
  assert.equal(metadata.contextWindow, 128000);
  assert.equal(metadata.maxTokens, DEFAULTS.maxTokens);
  assert.equal(metadata.maxTokens, 16384);
  assert.equal(metadata.reasoning, false);
  assert.deepEqual(metadata.input, ['text']);
  assert.deepEqual(metadata.sources, {
    contextWindow: 'default',
    maxTokens: 'default',
    reasoning: 'default',
    input: 'default',
  });
});

test('probe values are used when args are empty', () => {
  const probe = {
    'example/model-a': {
      contextWindow: 1048576,
      maxTokens: 393216,
      reasoning: true,
    },
  };
  const metadata = resolveMetadata({ args: argsWith(), probe });
  assert.equal(metadata.contextWindow, 1048576);
  assert.equal(metadata.maxTokens, 393216);
  assert.equal(metadata.reasoning, true);
  assert.equal(metadata.sources.contextWindow, 'probe');
  assert.equal(metadata.sources.maxTokens, 'probe');
  assert.equal(metadata.sources.reasoning, 'probe');
});

test('explicit args override probe; reasoning=auto uses probe', () => {
  const probe = {
    'example/model-a': {
      contextWindow: 1048576,
      maxTokens: 393216,
      reasoning: true,
    },
  };
  const explicit = resolveMetadata({
    args: argsWith({ contextWindow: '1048576', maxTokens: '393216', reasoning: 'true' }),
    probe,
  });
  assert.equal(explicit.contextWindow, 1048576);
  assert.equal(explicit.maxTokens, 393216);
  assert.equal(explicit.reasoning, true);
  assert.equal(explicit.sources.contextWindow, 'arg');
  assert.equal(explicit.sources.maxTokens, 'arg');
  assert.equal(explicit.sources.reasoning, 'arg');

  const auto = resolveMetadata({ args: argsWith({ reasoning: 'auto' }), probe });
  assert.equal(auto.reasoning, true);
  assert.equal(auto.sources.reasoning, 'probe');

  const forcedFalse = resolveMetadata({ args: argsWith({ reasoning: 'false' }), probe });
  assert.equal(forcedFalse.reasoning, false);
  assert.equal(forcedFalse.sources.reasoning, 'arg');
});

test('input text+image maps to array', () => {
  const metadata = resolveMetadata({ args: argsWith({ input: 'text+image' }), probe: {} });
  assert.deepEqual(metadata.input, ['text', 'image']);
  assert.equal(metadata.sources.input, 'arg');
});

test('apiKey references apiKeyEnv (custom and default)', () => {
  const custom = buildModelsConfig({
    args: argsWith({ apiKeyEnv: 'CUSTOM_GATEWAY_API_KEY' }),
    metadata: resolveMetadata({ args: argsWith({ apiKeyEnv: 'CUSTOM_GATEWAY_API_KEY' }), probe: {} }),
    probe: {},
  });
  assert.equal(custom.providers.gateway.apiKey, '$CUSTOM_GATEWAY_API_KEY');

  const def = buildModelsConfig({
    args: argsWith(),
    metadata: resolveMetadata({ args: argsWith(), probe: {} }),
    probe: {},
  });
  assert.equal(def.providers.gateway.apiKey, '$PI_GATEWAY_API_KEY');
});

test('authHeader auto omits field; true/false write boolean', () => {
  for (const [value, expected] of [['auto', undefined], ['true', true], ['false', false]]) {
    const args = argsWith({ authHeader: value });
    const cfg = buildModelsConfig({ args, metadata: resolveMetadata({ args, probe: {} }), probe: {} });
    if (expected === undefined) {
      assert.equal(Object.hasOwn(cfg.providers.gateway, 'authHeader'), false);
    } else {
      assert.equal(cfg.providers.gateway.authHeader, expected);
    }
  }
});

test('extraModelsJson merges extra models and fills missing fields from probe/defaults', () => {
  const probe = {
    'example/model-b': { contextWindow: 1048576, maxTokens: 131072, reasoning: false },
  };
  const args = argsWith({
    extraModelsJson: JSON.stringify([
      { id: 'example/model-b', input: ['text', 'image'] },
      { id: 'example/model-c', contextWindow: 1048576, maxTokens: 393216 },
    ]),
  });
  const cfg = buildModelsConfig({ args, metadata: resolveMetadata({ args, probe }), probe });
  const models = cfg.providers.gateway.models;
  assert.equal(models.length, 3);
  const glm = models.find((m) => m.id === 'example/model-b');
  assert.equal(glm.contextWindow, 1048576);
  assert.equal(glm.maxTokens, 131072);
  assert.equal(glm.reasoning, false);
  assert.deepEqual(glm.input, ['text', 'image']);
  assert.equal(glm.name, 'example/model-b');
  const modelC = models.find((m) => m.id === 'example/model-c');
  assert.equal(modelC.contextWindow, 1048576);
  assert.equal(modelC.maxTokens, 393216);
  assert.deepEqual(modelC.input, ['text']);
  assert.deepEqual(modelC.cost, { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 });

  assert.throws(() => argsWith({ extraModelsJson: '{bad' }), /pi-env:/);
  assert.throws(() => argsWith({ extraModelsJson: '{"id":"x"}' }), /pi-env:/);
});

test('thinkingLevelMapJson is written to primary model and validated', () => {
  const map = { minimal: null, low: 'low', medium: 'medium', high: 'high' };
  const args = argsWith({ thinkingLevelMapJson: JSON.stringify(map) });
  const cfg = buildModelsConfig({ args, metadata: resolveMetadata({ args, probe: {} }), probe: {} });
  assert.deepEqual(cfg.providers.gateway.models[0].thinkingLevelMap, map);
  assert.throws(() => argsWith({ thinkingLevelMapJson: '[]' }), /pi-env:/);
  assert.throws(() => argsWith({ thinkingLevelMapJson: 'not-json' }), /pi-env:/);
});

test('compactionReserveTokens defaults to 25% of contextWindow and explicit wins', () => {
  const probe = { 'example/model-a': { contextWindow: 1048576, maxTokens: 393216 } };
  const args = argsWith();
  const metadata = resolveMetadata({ args, probe });
  const patch = buildSettingsPatch({ args, metadata });
  assert.equal(patch.compaction.modelOverrides['gateway/example/model-a'].reserveTokens, 262144);

  const explicit = argsWith({ compactionReserveTokens: '100000' });
  const patch2 = buildSettingsPatch({ args: explicit, metadata: resolveMetadata({ args: explicit, probe }) });
  assert.equal(patch2.compaction.modelOverrides['gateway/example/model-a'].reserveTokens, 100000);
});

test('mergeSettings preserves unknown keys and deep merges; packages follow packageProfile', () => {
  const existing = {
    defaultProjectTrust: 'always',
    lastChangelogVersion: '1.12.0',
    custom: { keep: true },
    compaction: { modelOverrides: { 'other/model': { reserveTokens: 1000 } } },
  };
  const args = argsWith({ defaultThinkingLevel: 'high' });
  const probe = { 'example/model-a': { contextWindow: 1048576 } };
  const patch = buildSettingsPatch({ args, metadata: resolveMetadata({ args, probe }) });
  const merged = mergeSettings(existing, patch);
  assert.equal(merged.defaultProjectTrust, 'always');
  assert.equal(merged.lastChangelogVersion, '1.12.0');
  assert.deepEqual(merged.custom, { keep: true });
  assert.equal(merged.defaultProvider, 'gateway');
  assert.equal(merged.defaultModel, 'example/model-a');
  assert.equal(merged.defaultThinkingLevel, 'high');
  assert.deepEqual(merged.defaultTools, ['read', 'bash', 'edit', 'write', 'grep', 'find', 'ls', '+codemode', '+tool_search']);
  assert.equal(merged.compaction.modelOverrides['other/model'].reserveTokens, 1000);
  assert.equal(merged.compaction.modelOverrides['gateway/example/model-a'].reserveTokens, 262144);
  assert.deepEqual(merged.packages, BASELINE_PACKAGES);
  assert.equal(merged.packages.length, 9);

  const minimalArgs = argsWith({ packageProfile: 'minimal' });
  const minimalPatch = buildSettingsPatch({ args: minimalArgs, metadata: resolveMetadata({ args: minimalArgs, probe }) });
  assert.deepEqual(minimalPatch.packages, []);
});

test('http baseUrl rejected unless allowInsecureHttp=true', () => {
  assert.throws(() => argsWith({ gatewayBaseUrl: 'http://x/v1' }), /pi-env:/);
  const ok = argsWith({ gatewayBaseUrl: 'http://x/v1', allowInsecureHttp: 'true' });
  assert.equal(ok.gatewayBaseUrl, 'http://x/v1');
});

test('invalid args throw with pi-env prefix', () => {
  assert.throws(() => argsWith({ api: 'bogus' }), /^Error: pi-env:/);
  assert.throws(() => argsWith({ apiKeyEnv: 'lower' }), /^Error: pi-env:/);
  assert.throws(() => argsWith({ modelId: '' }), /^Error: pi-env:/);
  assert.throws(() => argsWith({ modelId: 'has space' }), /^Error: pi-env:/);
  assert.throws(() => argsWith({ providerId: 'Bad' }), /^Error: pi-env:/);
  assert.throws(() => argsWith({ gatewayHost: 'http://x' }), /^Error: pi-env:/);
  assert.throws(() => argsWith({ gatewayPort: '99999' }), /^Error: pi-env:/);
  assert.throws(() => argsWith({ input: 'audio' }), /^Error: pi-env:/);
  assert.throws(() => argsWith({ defaultThinkingLevel: 'ultra' }), /^Error: pi-env:/);
  assert.throws(() => argsWith({ packageProfile: 'other' }), /^Error: pi-env:/);
  const args = argsWith({ defaultModelId: 'missing/model' });
  assert.throws(
    () => buildModelsConfig({ args, metadata: resolveMetadata({ args, probe: {} }), probe: {} }),
    /^Error: pi-env:/,
  );
});

test('parseProbeResponse supports shapes, aliases, and ignores invalid numbers', () => {
  const body = {
    data: [
      {
        id: 'example/model-a',
        context_length: 1048576,
        max_completion_tokens: 393216,
        supports_reasoning: true,
      },
      {
        id: 'example/model-b',
        context_window: 1000000,
        top_provider: { max_completion_tokens: 131072 },
        reasoning: false,
      },
      { id: 'bad/model', context_length: 'nope', max_output_tokens: -5 },
    ],
  };
  const parsed = parseProbeResponse(body, [
    'example/model-a',
    'example/model-b',
    'bad/model',
  ]);
  assert.deepEqual(parsed['example/model-a'], {
    contextWindow: 1048576,
    maxTokens: 393216,
    reasoning: true,
  });
  assert.deepEqual(parsed['example/model-b'], {
    contextWindow: 1000000,
    maxTokens: 131072,
    reasoning: false,
  });
  assert.deepEqual(parsed['bad/model'], {});

  const arr = parseProbeResponse(
    [{ id: 'x', max_context_length: 64000, capabilities: { reasoning: true } }],
    ['x'],
  );
  assert.deepEqual(arr.x, { contextWindow: 64000, reasoning: true });
  assert.deepEqual(parseProbeResponse(null, ['x']), {});
});

test('buildEnvRecord contains expected fields and no key values', () => {
  const args = argsWith({ defaultModelId: 'example/model-b', extraModelsJson: JSON.stringify([{ id: 'example/model-b' }]), gatewayHost: 'gateway.example.com', gatewayPort: '8443', apiKeyEnv: 'CUSTOM_GATEWAY_API_KEY' });
  const metadata = resolveMetadata({ args, probe: {} });
  const cfg = buildModelsConfig({ args, metadata, probe: {} });
  const record = buildEnvRecord({
    args,
    metadata,
    models: cfg.providers.gateway.models.map((m) => m.id),
  });
  assert.equal(record.gatewayHost, 'gateway.example.com');
  assert.equal(record.version, '0.3.0');
  assert.equal(record.gatewayPort, 8443);
  assert.equal(record.providerId, 'gateway');
  assert.equal(record.modelId, 'example/model-a');
  assert.equal(record.defaultModelId, 'example/model-b');
  assert.equal(record.apiKeyEnv, 'CUSTOM_GATEWAY_API_KEY');
  assert.deepEqual(record.metadata.sources, metadata.sources);
  assert.deepEqual(record.models, ['example/model-a', 'example/model-b']);
  assert.equal(record.packageProfile, 'baseline');
  assert.equal(JSON.stringify(record).includes('sk-'), false);
});

test('parseArgsFromEnv maps all PI_ENV_ variables', () => {
  const env = {
    PI_ENV_GATEWAY_HOST: 'gateway.example.com',
    PI_ENV_GATEWAY_PORT: '443',
    PI_ENV_GATEWAY_BASE_URL: 'https://gateway.example.com/v1',
    PI_ENV_API: 'openai-completions',
    PI_ENV_ALLOW_INSECURE_HTTP: 'false',
    PI_ENV_PROVIDER_ID: 'gateway',
    PI_ENV_MODEL_ID: 'example/model-a',
    PI_ENV_DEFAULT_MODEL_ID: '',
    PI_ENV_API_KEY_ENV: 'PI_GATEWAY_API_KEY',
    PI_ENV_AUTH_HEADER: 'auto',
    PI_ENV_EXTRA_MODELS_JSON: '',
    PI_ENV_THINKING_LEVEL_MAP_JSON: '',
    PI_ENV_CONTEXT_WINDOW: '',
    PI_ENV_MAX_TOKENS: '',
    PI_ENV_REASONING: 'auto',
    PI_ENV_INPUT: 'text',
    PI_ENV_DEFAULT_THINKING_LEVEL: 'medium',
    PI_ENV_COMPACTION_RESERVE_TOKENS: '',
    PI_ENV_PACKAGE_PROFILE: 'baseline',
  };
  const parsed = parseArgsFromEnv(env);
  assert.equal(parsed.gatewayHost, 'gateway.example.com');
  assert.equal(parsed.api, 'openai-completions');
  assert.equal(parsed.modelId, 'example/model-a');
  assert.equal(parsed.apiKeyEnv, 'PI_GATEWAY_API_KEY');
  assert.equal(parsed.packageProfile, 'baseline');
  assert.equal(VALID_APIS.includes(parsed.api), true);
});

test('validateArgs rejects credentials embedded in gatewayBaseUrl', () => {
  const base = {
    gatewayHost: 'gateway.example.com',
    gatewayBaseUrl: 'https://user:secret@gateway.example.com/v1',
    modelId: 'model-x',
  };
  assert.throws(() => validateArgs(base), /must not contain credentials/);
});

test('parseProbeResponse handles __proto__ model ids as own properties', () => {
  const parsed = parseProbeResponse({ data: [{ id: '__proto__', context_length: 1234 }] }, ['__proto__']);
  assert.equal(Object.getPrototypeOf(parsed), Object.prototype);
  const descriptor = Object.getOwnPropertyDescriptor(parsed, '__proto__');
  assert.ok(descriptor);
  assert.deepEqual(descriptor.value, { contextWindow: 1234 });
  assert.deepEqual(resolveMetadata({ args: argsWith({ modelId: '__proto__' }), probe: parsed }).contextWindow, 1234);
});

test('mergeSettings preserves own __proto__ keys without prototype pollution', () => {
  const existing = JSON.parse('{"__proto__":{"a":1},"keep":true}');
  const patch = JSON.parse('{"__proto__":{"b":2}}');
  const merged = mergeSettings(existing, patch);
  assert.equal(Object.getPrototypeOf(merged), Object.prototype);
  const descriptor = Object.getOwnPropertyDescriptor(merged, '__proto__');
  assert.ok(descriptor);
  assert.deepEqual(descriptor.value, { a: 1, b: 2 });
  assert.equal(merged.keep, true);
  assert.equal(({}).a, undefined);
  assert.equal(({}).b, undefined);
});

test('buildPstackModelsSheet maps model aliases to the configured gateway model', () => {
  const args = argsWith({ providerId: 'gateway', modelId: 'example/model-a', defaultModelId: '' });
  const sheet = buildPstackModelsSheet(args);
  assert.match(sheet, /^# pstack model configuration/m);
  assert.match(sheet, /^feature, refactoring: sonnet$/m);
  assert.match(sheet, /^pi models: opus=gateway\/example\/model-a, fable=gateway\/example\/model-a, sonnet=gateway\/example\/model-a, haiku=gateway\/example\/model-a$/m);
  assert.match(sheet, /^default effort: session$/m);
  assert.match(sheet, /^session hook: on$/m);

  const withDefault = argsWith({ providerId: 'gw', modelId: 'example/model-a', defaultModelId: 'example/model-b' });
  const sheet2 = buildPstackModelsSheet(withDefault);
  assert.match(sheet2, /^pi models: opus=gw\/example\/model-b, fable=gw\/example\/model-b, sonnet=gw\/example\/model-b, haiku=gw\/example\/model-b$/m);
});
