#!/usr/bin/env node
// Bounded generated-input check for the pi-env settings merge contract.
// Verifies the real mergeSettings/buildSettingsPatch code in
// sbx/pi-env/hooks/config-lib.mjs against an independently written specification.
//
// Usage: node .claude/skills/kit-config-merge/check-merge.mjs
// Exit 0: property holds on every case in the bounded domain.
// Exit 1: at least one counterexample found.
import {
  mergeSettings,
  buildSettingsPatch,
  resolveMetadata,
  validateArgs,
} from '../../../sbx/pi-env/hooks/config-lib.mjs';

const MAX_EXAMPLES = 3;
const MAX_DEPTH = 3;
const RANDOM_CASES = 2000;
const REFRESH_CASES = 500;
const SEED = 0x5eed1234;

function isObj(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

// Define an own property safely, including the key "__proto__".
function def(obj, key, value) {
  Object.defineProperty(obj, key, {
    value,
    enumerable: true,
    writable: true,
    configurable: true,
  });
}

function ownHas(obj, key) {
  return Object.prototype.hasOwnProperty.call(obj, key);
}

function clone(value) {
  if (Array.isArray(value)) return value.map(clone);
  if (isObj(value)) {
    const out = {};
    for (const key of Object.keys(value)) def(out, key, clone(value[key]));
    return out;
  }
  return value;
}

// Canonical own-property encoding; independent of prototype and key order.
function canon(value) {
  if (Array.isArray(value)) return `[${value.map(canon).join(',')}]`;
  if (isObj(value)) {
    const keys = Object.keys(value).sort();
    return `{${keys.map((key) => `${JSON.stringify(key)}:${canon(value[key])}`).join(',')}}`;
  }
  return JSON.stringify(value);
}

// Independent specification of recursive merge:
// objects merge key-by-key; empty-object patch leaves existing keys intact;
// any non-object on the patch side replaces the existing value.
function specMerge(existing, patch) {
  if (isObj(existing) && isObj(patch)) {
    const out = {};
    const keys = new Set([...Object.keys(existing), ...Object.keys(patch)]);
    for (const key of keys) {
      const inExisting = ownHas(existing, key);
      const inPatch = ownHas(patch, key);
      let value;
      if (inExisting && inPatch) value = specMerge(existing[key], patch[key]);
      else if (inExisting) value = clone(existing[key]);
      else value = clone(patch[key]);
      def(out, key, value);
    }
    return out;
  }
  return clone(patch);
}

function mulberry32(seed) {
  let a = seed | 0;
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const rand = mulberry32(SEED);
function pick(list) {
  return list[Math.floor(rand() * list.length)];
}

const KEYS = ['packages', 'compaction', 'modelOverrides', 'userSetting', 'theme', 'nested', 'a', 'b', '__proto__', 'constructor'];
const STRINGS = ['x', 'keep', 'dark', 'npm:user-pkg@1.0.0', '', 'gateway/example/model-a'];
const NUMBERS = [0, 1, 2, -1];
const ARRAY_ITEMS = () => pick([...STRINGS, ...NUMBERS, true, false, null]);

function randomValue(depth) {
  const roll = rand();
  if (depth >= MAX_DEPTH || roll < 0.55) {
    const leaf = rand();
    if (leaf < 0.35) return pick(STRINGS);
    if (leaf < 0.6) return pick(NUMBERS);
    if (leaf < 0.8) return pick([true, false]);
    return null;
  }
  if (roll < 0.75) {
    const len = Math.floor(rand() * 3);
    return Array.from({ length: len }, () => randomValue(depth + 1));
  }
  return randomObject(depth + 1);
}

function randomObject(depth) {
  const out = {};
  const count = Math.floor(rand() * 4);
  for (let i = 0; i < count; i += 1) {
    const key = pick(KEYS);
    if (!ownHas(out, key)) def(out, key, randomValue(depth));
  }
  return out;
}

const failures = new Map();
let casesRun = 0;

function record(check, detail, example) {
  casesRun += 1;
  if (!failures.has(check)) failures.set(check, []);
  const list = failures.get(check);
  if (list.length < MAX_EXAMPLES && !list.some((entry) => entry.signature === detail.signature)) {
    list.push({ ...detail, example });
  }
}

function checkMergePair(existing, patch, label) {
  const existingBefore = canon(existing);
  const patchBefore = canon(patch);
  const result = mergeSettings(existing, patch);
  const expected = specMerge(existing, patch);

  const plainProto = Object.getPrototypeOf(result) === Object.prototype;
  const actualCanon = canon(result);
  const expectedCanon = canon(expected);
  if (!plainProto || actualCanon !== expectedCanon) {
    record(
      'P1 result equals recursive-merge specification',
      {
        signature: `${plainProto ? 'plain' : 'nonplain'}|${expectedCanon === actualCanon ? 'eq' : 'neq'}`,
        label,
        expected: expectedCanon,
        actual: actualCanon,
        plainProto,
      },
      { existing, patch },
    );
  } else {
    casesRun += 1;
  }

  if (canon(existing) !== existingBefore || canon(patch) !== patchBefore) {
    record('P2 inputs are not mutated', { signature: 'mutated', label }, { existing, patch });
  } else {
    casesRun += 1;
  }
}

// 1. Exhaustive small sweep over hand-written edge shapes.
const EDGE_EXISTING = [
  {},
  { packages: ['npm:user-pkg@1.0.0'], theme: 'dark' },
  { compaction: { keep: true, modelOverrides: { 'gateway/example/model-a': { reserveTokens: 1, extra: true } } }, packages: ['npm:x@1'] },
  { nested: { a: 1, b: { c: 2 } }, arr: [1, { d: 3 }] },
  JSON.parse('{"__proto__":{"x":1},"a":2}'),
  JSON.parse('{"__proto__":5,"a":2}'),
  { empty: {}, flag: false, num: 0, nil: null, str: '', zero: [] },
  { compaction: {}, packages: [] },
];
const EDGE_PATCH = [
  {},
  { compaction: { modelOverrides: { 'gateway/example/model-a': { reserveTokens: 9 } } } },
  { a: { b: 2 } },
  { packages: ['npm:replaced@2.0.0'] },
  JSON.parse('{"__proto__":{"y":2}}'),
  { nested: {} },
  { nil: null },
  { newKey: { deep: [1, 2] } },
];
for (const existing of EDGE_EXISTING) {
  for (const patch of EDGE_PATCH) checkMergePair(existing, patch, 'edge');
}

// 2. Deterministic generated pairs over the bounded JSON domain.
for (let i = 0; i < RANDOM_CASES; i += 1) {
  const existing = randomObject(0);
  const patch = randomObject(0);
  checkMergePair(existing, patch, `random#${i}`);
}

// 3. Refresh-shaped promise: startup refresh merges only compaction and must
//    preserve user packages and every other settings value.
const ARG_POOL = [
  { gatewayHost: 'gateway.example.com', gatewayBaseUrl: 'https://gateway.example.com/v1', modelId: 'example/model-a' },
  { gatewayHost: 'gw.example.com', gatewayBaseUrl: 'https://gw.example.com/v1', modelId: 'acme/model-b', providerId: 'custom', defaultModelId: 'acme/model-b', packageProfile: 'minimal' },
  { gatewayHost: 'gateway.example.com', gatewayBaseUrl: 'https://gateway.example.com/v1', modelId: 'example/model-a', defaultThinkingLevel: 'high', compactionReserveTokens: '4096' },
];
const builtPatches = ARG_POOL.map((input) => {
  const args = validateArgs(input);
  const metadata = resolveMetadata({ args, probe: {} });
  const full = buildSettingsPatch({ args, metadata });
  return { providerId: args.providerId, defaultModel: full.defaultModel, patch: { compaction: full.compaction } };
});

function checkRefresh(existing, built, label) {
  const result = mergeSettings(existing, built.patch);
  const problems = [];
  for (const key of Object.keys(existing)) {
    if (key === 'compaction') continue;
    if (!ownHas(result, key) || canon(result[key]) !== canon(existing[key])) {
      problems.push(`top-level key ${JSON.stringify(key)} changed`);
    }
  }
  const existingCompaction = existing.compaction;
  if (isObj(existingCompaction)) {
    if (!isObj(result.compaction)) {
      problems.push('compaction is no longer an object');
    } else {
      for (const key of Object.keys(existingCompaction)) {
        if (key === 'modelOverrides') continue;
        if (!ownHas(result.compaction, key) || canon(result.compaction[key]) !== canon(existingCompaction[key])) {
          problems.push(`compaction.${key} changed`);
        }
      }
      const existingOverrides = existingCompaction.modelOverrides;
      const resultOverrides = result.compaction.modelOverrides;
      if (isObj(existingOverrides) && isObj(resultOverrides)) {
        const target = `${built.providerId}/${built.defaultModel}`;
        for (const modelKey of Object.keys(existingOverrides)) {
          if (modelKey === target) continue;
          if (!ownHas(resultOverrides, modelKey) || canon(resultOverrides[modelKey]) !== canon(existingOverrides[modelKey])) {
            problems.push(`compaction.modelOverrides[${JSON.stringify(modelKey)}] changed`);
          }
        }
      }
    }
  }
  if (problems.length > 0) {
    record(
      'P3 refresh preserves user settings outside the refresh patch',
      {
        signature: problems.map((p) => p.split(' ').slice(0, 2).join(' ')).sort().join(';'),
        label,
        problems,
        result: canon(result),
      },
      { existing, patch: built.patch },
    );
  } else {
    casesRun += 1;
  }
}

for (let i = 0; i < REFRESH_CASES; i += 1) {
  const existing = randomObject(0);
  const built = pick(builtPatches);
  checkRefresh(existing, built, `refresh#${i}`);
}
// Refresh sweep also includes the realistic edge settings.
for (const existing of EDGE_EXISTING) {
  for (const built of builtPatches) checkRefresh(existing, built, 'refresh-edge');
}

const totalFailures = [...failures.values()].reduce((sum, list) => sum + list.length, 0);
console.log(`kit-config-merge: seed=${SEED} cases=${casesRun} maxDepth=${MAX_DEPTH}`);
if (totalFailures === 0) {
  console.log('kit-config-merge: property holds on every case in the bounded domain');
  process.exit(0);
}
for (const [check, examples] of failures.entries()) {
  console.log(`\nFAIL: ${check}`);
  for (const example of examples) {
    console.log(`  case: ${example.label}`);
    console.log(`  existing: ${JSON.stringify(example.example.existing)}`);
    console.log(`  patch:    ${JSON.stringify(example.example.patch)}`);
    if (example.expected !== undefined) console.log(`  expected: ${example.expected}`);
    if (example.actual !== undefined) console.log(`  actual:   ${example.actual}`);
    if (example.plainProto === false) console.log('  result prototype is not Object.prototype');
    if (example.problems) console.log(`  problems: ${example.problems.join('; ')}`);
  }
}
console.log(`\nkit-config-merge: ${totalFailures} failure(s) across ${failures.size} propert${failures.size === 1 ? 'y' : 'ies'}`);
process.exit(1);
