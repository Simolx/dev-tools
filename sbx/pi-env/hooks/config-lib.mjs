export const DEFAULTS = {
  contextWindow: 128000,
  maxTokens: 16384,
  reasoning: false,
  input: ['text'],
  compactionRatio: 0.25,
};

export const BASELINE_PACKAGES = [
  'npm:pi-subagents@0.91.0',
  'git:github.com/obra/superpowers@v7.1.0',
  'git:github.com/michael-denyer/pstack-claude@v1.0.4',
  'npm:@narumitw/pi-plan-mode@0.68.0',
  'npm:@juicesharp/rpiv-todo@2.16.0',
  'npm:pi-web-access@0.49.0',
  'npm:pi-lens@4.9.0',
  'npm:pi-memory@0.4.2',
  'npm:@erichll/pi-statusline@0.11.1',
];

export const VALID_APIS = [
  'openai-completions',
  'openai-responses',
  'anthropic-messages',
  'google-generative-ai',
  'mistral-conversations',
];

const THINKING_LEVELS = ['off', 'minimal', 'low', 'medium', 'high', 'xhigh', 'max'];
const HOST_RE = /^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$/;
const PROVIDER_RE = /^[a-z][a-z0-9_-]*$/;
const ENV_NAME_RE = /^[A-Z][A-Z0-9_]*$/;
const MODEL_ID_RE = /^[^\s"\\]+$/;

const ENV_MAP = {
  gatewayHost: 'PI_ENV_GATEWAY_HOST',
  gatewayPort: 'PI_ENV_GATEWAY_PORT',
  gatewayBaseUrl: 'PI_ENV_GATEWAY_BASE_URL',
  api: 'PI_ENV_API',
  allowInsecureHttp: 'PI_ENV_ALLOW_INSECURE_HTTP',
  providerId: 'PI_ENV_PROVIDER_ID',
  modelId: 'PI_ENV_MODEL_ID',
  defaultModelId: 'PI_ENV_DEFAULT_MODEL_ID',
  apiKeyEnv: 'PI_ENV_API_KEY_ENV',
  authHeader: 'PI_ENV_AUTH_HEADER',
  extraModelsJson: 'PI_ENV_EXTRA_MODELS_JSON',
  thinkingLevelMapJson: 'PI_ENV_THINKING_LEVEL_MAP_JSON',
  contextWindow: 'PI_ENV_CONTEXT_WINDOW',
  maxTokens: 'PI_ENV_MAX_TOKENS',
  reasoning: 'PI_ENV_REASONING',
  input: 'PI_ENV_INPUT',
  defaultThinkingLevel: 'PI_ENV_DEFAULT_THINKING_LEVEL',
  compactionReserveTokens: 'PI_ENV_COMPACTION_RESERVE_TOKENS',
  packageProfile: 'PI_ENV_PACKAGE_PROFILE',
};

function fail(message) {
  throw new Error(`pi-env: ${message}`);
}

function withDefault(value, fallback) {
  if (value === undefined || value === null || value === '') return fallback;
  return String(value);
}

export function parseArgsFromEnv(env = process.env) {
  const args = {};
  for (const [key, name] of Object.entries(ENV_MAP)) {
    const value = env[name];
    args[key] = value === undefined || value === null ? '' : String(value);
  }
  return args;
}

function parseJsonArg(name, raw, expected) {
  if (!raw) return expected === 'array' ? [] : null;
  let parsed;
  try {
    parsed = JSON.parse(raw);
  } catch (err) {
    fail(`${name} is not valid JSON: ${err.message}`);
  }
  if (expected === 'array') {
    if (!Array.isArray(parsed)) fail(`${name} must be a JSON array`);
    for (const [index, item] of parsed.entries()) {
      if (!item || typeof item !== 'object' || Array.isArray(item)) {
        fail(`${name}[${index}] must be an object`);
      }
      if (typeof item.id !== 'string' || !MODEL_ID_RE.test(item.id)) {
        fail(`${name}[${index}].id must be a non-empty model ID`);
      }
    }
    return parsed;
  }
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    fail(`${name} must be a JSON object`);
  }
  return parsed;
}

export function validateArgs(input = {}) {
  const args = {
    gatewayHost: withDefault(input.gatewayHost, ''),
    gatewayPort: withDefault(input.gatewayPort, '443'),
    gatewayBaseUrl: withDefault(input.gatewayBaseUrl, ''),
    api: withDefault(input.api, 'openai-completions'),
    allowInsecureHttp: withDefault(input.allowInsecureHttp, 'false'),
    providerId: withDefault(input.providerId, 'gateway'),
    modelId: withDefault(input.modelId, ''),
    defaultModelId: withDefault(input.defaultModelId, ''),
    apiKeyEnv: withDefault(input.apiKeyEnv, 'PI_GATEWAY_API_KEY'),
    authHeader: withDefault(input.authHeader, 'auto'),
    extraModelsJson: withDefault(input.extraModelsJson, ''),
    thinkingLevelMapJson: withDefault(input.thinkingLevelMapJson, ''),
    contextWindow: withDefault(input.contextWindow, ''),
    maxTokens: withDefault(input.maxTokens, ''),
    reasoning: withDefault(input.reasoning, 'auto'),
    input: withDefault(input.input, 'text'),
    defaultThinkingLevel: withDefault(input.defaultThinkingLevel, 'medium'),
    compactionReserveTokens: withDefault(input.compactionReserveTokens, ''),
    packageProfile: withDefault(input.packageProfile, 'baseline'),
  };

  if (!HOST_RE.test(args.gatewayHost)) fail('gatewayHost must be a bare hostname (no scheme, port, or path)');
  if (!/^\d+$/.test(args.gatewayPort) || Number(args.gatewayPort) < 1 || Number(args.gatewayPort) > 65535) {
    fail('gatewayPort must be an integer between 1 and 65535');
  }
  let parsedUrl;
  try {
    parsedUrl = new URL(args.gatewayBaseUrl);
  } catch {
    fail('gatewayBaseUrl must be a valid URL');
  }
  if (!['http:', 'https:'].includes(parsedUrl.protocol)) fail('gatewayBaseUrl must use http or https');
  if (parsedUrl.username || parsedUrl.password) fail('gatewayBaseUrl must not contain credentials');
  if (parsedUrl.protocol === 'http:' && args.allowInsecureHttp !== 'true') {
    fail('gatewayBaseUrl uses http://; set allowInsecureHttp=true to allow plaintext HTTP');
  }
  if (/\s/.test(args.gatewayBaseUrl) || /["\\]/.test(args.gatewayBaseUrl)) {
    fail('gatewayBaseUrl contains invalid characters');
  }
  if (!VALID_APIS.includes(args.api)) fail(`api must be one of: ${VALID_APIS.join(', ')}`);
  if (!['false', 'true'].includes(args.allowInsecureHttp)) fail('allowInsecureHttp must be false or true');
  if (!PROVIDER_RE.test(args.providerId)) fail('providerId must match ^[a-z][a-z0-9_-]*$');
  if (!args.modelId || !MODEL_ID_RE.test(args.modelId)) fail('modelId is required and must not contain whitespace, quotes, or backslashes');
  if (args.defaultModelId && !MODEL_ID_RE.test(args.defaultModelId)) fail('defaultModelId contains invalid characters');
  if (!ENV_NAME_RE.test(args.apiKeyEnv)) fail('apiKeyEnv must match ^[A-Z][A-Z0-9_]*$');
  if (!['auto', 'true', 'false'].includes(args.authHeader)) fail('authHeader must be auto, true, or false');
  if (!['auto', 'true', 'false'].includes(args.reasoning)) fail('reasoning must be auto, true, or false');
  if (!['text', 'text+image'].includes(args.input)) fail('input must be text or text+image');
  if (!THINKING_LEVELS.includes(args.defaultThinkingLevel)) {
    fail(`defaultThinkingLevel must be one of: ${THINKING_LEVELS.join(', ')}`);
  }
  if (!['baseline', 'minimal'].includes(args.packageProfile)) fail('packageProfile must be baseline or minimal');
  for (const key of ['contextWindow', 'maxTokens']) {
    if (args[key] && (!/^\d+$/.test(args[key]) || Number(args[key]) <= 0)) fail(`${key} must be a positive integer`);
  }
  if (args.compactionReserveTokens && !/^\d+$/.test(args.compactionReserveTokens)) {
    fail('compactionReserveTokens must be a non-negative integer');
  }
  parseJsonArg('extraModelsJson', args.extraModelsJson, 'array');
  parseJsonArg('thinkingLevelMapJson', args.thinkingLevelMapJson, 'object');
  return args;
}

function getPath(obj, path) {
  let current = obj;
  for (const key of path) {
    if (!current || typeof current !== 'object') return undefined;
    current = current[key];
  }
  return current;
}

function firstNumber(obj, paths) {
  for (const path of paths) {
    const value = getPath(obj, path);
    if (typeof value === 'number' && Number.isFinite(value) && value > 0) return value;
    if (typeof value === 'string' && /^\d+$/.test(value.trim()) && Number(value) > 0) return Number(value);
  }
  return undefined;
}

function firstBoolean(obj, paths) {
  for (const path of paths) {
    const value = getPath(obj, path);
    if (typeof value === 'boolean') return value;
    if (value === 'true') return true;
    if (value === 'false') return false;
  }
  const caps = obj?.capabilities;
  if (Array.isArray(caps) && (caps.includes('reasoning') || caps.includes('thinking'))) return true;
  return undefined;
}

function getOwn(obj, key) {
  if (!obj || typeof obj !== 'object') return undefined;
  return Object.prototype.hasOwnProperty.call(obj, key) ? obj[key] : undefined;
}

export function parseProbeResponse(body, modelIds) {
  const result = {};
  let list = [];
  if (Array.isArray(body)) list = body;
  else if (Array.isArray(body?.data)) list = body.data;
  else if (Array.isArray(body?.models)) list = body.models;

  for (const modelId of modelIds || []) {
    if (!modelId) continue;
    const tail = String(modelId).split('/').pop();
    const entry = list.find((item) => {
      if (!item || typeof item !== 'object') return false;
      if (item.id === modelId || item.name === modelId) return true;
      if (typeof item.id === 'string' && item.id.split('/').pop() === tail) return true;
      return false;
    });
    if (!entry) continue;
    const meta = {};
    const contextWindow = firstNumber(entry, [
      ['context_length'],
      ['context_window'],
      ['max_context_length'],
      ['contextWindow'],
      ['max_input_tokens'],
      ['top_provider', 'context_length'],
    ]);
    const maxTokens = firstNumber(entry, [
      ['max_output_tokens'],
      ['max_completion_tokens'],
      ['maxTokens'],
      ['max_tokens'],
      ['top_provider', 'max_completion_tokens'],
    ]);
    const reasoning = firstBoolean(entry, [
      ['supports_reasoning'],
      ['reasoning'],
      ['capabilities', 'reasoning'],
    ]);
    if (contextWindow !== undefined) meta.contextWindow = contextWindow;
    if (maxTokens !== undefined) meta.maxTokens = maxTokens;
    if (reasoning !== undefined) meta.reasoning = reasoning;
    defineOwn(result, modelId, meta);
  }
  return result;
}

export function resolveMetadata({ args, probe = {} }) {
  const probeMeta = getOwn(probe, args.modelId) || {};
  const sources = {};

  let contextWindow;
  if (args.contextWindow !== '') {
    contextWindow = Number(args.contextWindow);
    sources.contextWindow = 'arg';
  } else if (probeMeta.contextWindow != null) {
    contextWindow = probeMeta.contextWindow;
    sources.contextWindow = 'probe';
  } else {
    contextWindow = DEFAULTS.contextWindow;
    sources.contextWindow = 'default';
  }

  let maxTokens;
  if (args.maxTokens !== '') {
    maxTokens = Number(args.maxTokens);
    sources.maxTokens = 'arg';
  } else if (probeMeta.maxTokens != null) {
    maxTokens = probeMeta.maxTokens;
    sources.maxTokens = 'probe';
  } else {
    maxTokens = DEFAULTS.maxTokens;
    sources.maxTokens = 'default';
  }

  let reasoning;
  if (args.reasoning === 'true' || args.reasoning === 'false') {
    reasoning = args.reasoning === 'true';
    sources.reasoning = 'arg';
  } else if (probeMeta.reasoning != null) {
    reasoning = probeMeta.reasoning;
    sources.reasoning = 'probe';
  } else {
    reasoning = DEFAULTS.reasoning;
    sources.reasoning = 'default';
  }

  let input;
  if (args.input === 'text+image') {
    input = ['text', 'image'];
    sources.input = 'arg';
  } else {
    input = [...DEFAULTS.input];
    sources.input = 'default';
  }

  return { contextWindow, maxTokens, reasoning, input, sources };
}

function zeroCost() {
  return { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 };
}

export function buildModelsConfig({ args, metadata, probe = {} }) {
  const extras = parseJsonArg('extraModelsJson', args.extraModelsJson, 'array');
  const primary = {
    id: args.modelId,
    name: args.modelId,
    contextWindow: metadata.contextWindow,
    maxTokens: metadata.maxTokens,
    reasoning: metadata.reasoning,
    input: [...metadata.input],
    cost: zeroCost(),
  };
  if (args.thinkingLevelMapJson) {
    primary.thinkingLevelMap = parseJsonArg('thinkingLevelMapJson', args.thinkingLevelMapJson, 'object');
  }

  const extraModels = extras.map((entry) => {
    const pm = getOwn(probe, entry.id) || {};
    const { id, name, ...rest } = entry;
    return {
      id,
      name: name ?? id,
      contextWindow: rest.contextWindow ?? pm.contextWindow ?? DEFAULTS.contextWindow,
      maxTokens: rest.maxTokens ?? pm.maxTokens ?? DEFAULTS.maxTokens,
      reasoning: rest.reasoning ?? pm.reasoning ?? DEFAULTS.reasoning,
      input: rest.input ?? [...DEFAULTS.input],
      cost: rest.cost ?? zeroCost(),
      ...rest,
    };
  });

  const models = [primary, ...extraModels];
  const defaultModel = args.defaultModelId || args.modelId;
  if (!models.some((model) => model.id === defaultModel)) {
    fail(`defaultModelId "${defaultModel}" is not in the configured models`);
  }

  const provider = {
    name: 'Custom Gateway',
    baseUrl: args.gatewayBaseUrl,
    api: args.api,
    apiKey: `$${args.apiKeyEnv}`,
    models,
  };
  if (args.authHeader !== 'auto') provider.authHeader = args.authHeader === 'true';

  return {
    $schema: 'https://pi.dev/schemas/models.schema.json',
    providers: { [args.providerId]: provider },
  };
}

export function buildSettingsPatch({ args, metadata }) {
  const defaultModel = args.defaultModelId || args.modelId;
  const reserveTokens = args.compactionReserveTokens !== ''
    ? Number(args.compactionReserveTokens)
    : Math.floor(metadata.contextWindow * DEFAULTS.compactionRatio);
  return {
    defaultProvider: args.providerId,
    defaultModel,
    defaultThinkingLevel: args.defaultThinkingLevel,
    defaultTools: ['read', 'bash', 'edit', 'write', 'grep', 'find', 'ls', '+codemode', '+tool_search'],
    compaction: {
      modelOverrides: {
        [`${args.providerId}/${defaultModel}`]: { reserveTokens },
      },
    },
    packages: args.packageProfile === 'baseline' ? [...BASELINE_PACKAGES] : [],
  };
}

function isPlainObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function defineOwn(obj, key, value) {
  Object.defineProperty(obj, key, {
    value,
    enumerable: true,
    writable: true,
    configurable: true,
  });
}

function cloneValue(value) {
  if (Array.isArray(value)) return value.map(cloneValue);
  if (isPlainObject(value)) {
    const out = {};
    for (const [key, val] of Object.entries(value)) defineOwn(out, key, cloneValue(val));
    return out;
  }
  return value;
}

export function mergeSettings(existing, patch) {
  const base = isPlainObject(existing) ? cloneValue(existing) : {};
  if (!isPlainObject(patch)) return base;
  for (const [key, value] of Object.entries(patch)) {
    const existingValue = Object.prototype.hasOwnProperty.call(base, key) ? base[key] : undefined;
    if (isPlainObject(value) && isPlainObject(existingValue)) {
      defineOwn(base, key, mergeSettings(existingValue, value));
    } else {
      defineOwn(base, key, cloneValue(value));
    }
  }
  return base;
}

export function buildPstackModelsSheet(args) {
  const model = args.defaultModelId || args.modelId;
  const target = `${args.providerId}/${model}`;
  return `# pstack model configuration (generated by pi-env)

Per-role model overrides for pstack skills. Each pstack SKILL.md names its defaults in a Models section; the values here override those defaults. This file is generated from the kit arguments on sandbox creation; a project .claude/pstack-models.md still takes precedence in that repository.

feature, refactoring: sonnet
bug-fix: opus
perf-issue: opus
hillclimb: opus
judgment and prose: opus
strongest judgment: fable
arena runners: opus, fable, sonnet, haiku
arena cross-judge pool: opus, fable, sonnet, haiku
swarm workers: opus
interrogate reviewers: opus, fable, sonnet, haiku
thermos reviewers: opus
no-comments reviewer: opus

pi models: opus=${target}, fable=${target}, sonnet=${target}, haiku=${target}

default effort: session
session hook: on
`;
}

export function buildEnvRecord({ args, metadata, models }) {
  return {
    version: '0.3.0',
    providerId: args.providerId,
    modelId: args.modelId,
    defaultModelId: args.defaultModelId || args.modelId,
    api: args.api,
    gatewayHost: args.gatewayHost,
    gatewayPort: Number(args.gatewayPort),
    gatewayBaseUrl: args.gatewayBaseUrl,
    apiKeyEnv: args.apiKeyEnv,
    packageProfile: args.packageProfile,
    metadata: {
      contextWindow: metadata.contextWindow,
      maxTokens: metadata.maxTokens,
      reasoning: metadata.reasoning,
      input: metadata.input,
      sources: metadata.sources,
    },
    models: [...models],
  };
}
