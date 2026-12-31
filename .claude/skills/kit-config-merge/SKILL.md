---
name: kit-config-merge
description: Check the pi-env settings merge contract with generated inputs over a bounded JSON domain. Use when changing sbx/pi-env/hooks/config-lib.mjs (mergeSettings, cloneValue, isPlainObject, buildSettingsPatch) or the refresh path in hooks/write-config.mjs, or when asked whether a startup refresh preserves user settings/packages.
---

# Kit config merge invariants

## What is verified

Promise: on startup the pi-env refresh hook merges only refreshed compaction settings into the user's `settings.json`; every top-level key, nested user value, and `packages` entry the user stored survives unchanged.

Harm if broken: a bad merge silently drops the user's Pi packages or settings during sandbox boot, or replaces nested settings the user customized.

The property checked is:

1. **P1 - merge specification.** For any JSON objects `existing` and `patch`, `mergeSettings(existing, patch)` returns a plain JSON object equal to the recursive merge where objects merge key-by-key (an empty-object patch keeps the existing object's keys) and any non-object on the patch side replaces the existing value.
2. **P2 - no input mutation.** `mergeSettings` leaves both arguments unchanged.
3. **P3 - refresh preservation.** For any settings object used with a real `buildSettingsPatch(...).compaction` refresh patch, every top-level key other than `compaction`, every nested `compaction` key other than `modelOverrides`, and every `modelOverrides` entry for a model other than the refreshed default model is preserved unchanged.

## Coverage record

Verified code (working tree on top of sync commit `5ba734d1ea08d8a47fb8e6615e4c00b268583569`; review fixes changed `mergeSettings`/`cloneValue` after that commit):

- `sbx/pi-env/hooks/config-lib.mjs` - `mergeSettings`, `cloneValue`, `isPlainObject`, `buildSettingsPatch`, `resolveMetadata`, `validateArgs`.
- `sbx/pi-env/hooks/write-config.mjs` - refresh branch that calls `mergeSettings(existingSettings, { compaction: settingsPatch.compaction })`.

Move the sync commit forward only after you confirm this check still describes the code at the new commit.

## How to run

```bash
node .claude/skills/kit-config-merge/check-merge.mjs
```

Requires Node 20+ and no dependencies. Deterministic: fixed seed `0x5eed1234` (1592594996), so reruns produce identical output. Runs in under a second.

- Exit `0`: no counterexamples in the bounded domain.
- Exit `1`: counterexamples found; each prints the check name, case label, `existing`, `patch`, `expected`, `actual`, and any prototype note.
- Exit `2` or a thrown stack: harness or import error, not a finding.

## Tool and bounds

No formal verifier runs on JavaScript, so this checks the real code with generated inputs instead of modeling the function. Two generators run against the real exported functions: an exhaustive hand-written edge sweep (8 existing shapes x 8 patch shapes plus refresh variants) and a deterministic pseudo-random generator over JSON objects up to depth 3, at most 3 keys per object drawn from `packages`, `compaction`, `modelOverrides`, `userSetting`, `theme`, `nested`, `a`, `b`, `__proto__`, `constructor`, arrays up to length 2, and a small set of strings/numbers/booleans/null. 2,000 random pair cases and 500 refresh-shaped cases run per invocation.

This is not a proof for all inputs: it covers the bounded domain above. The specification in `specMerge` is written independently of the implementation. Failures on the key `__proto__` or on a changed result prototype share one root cause (own-property handling; see the closed finding below).

## Known findings at the sync commit

- **F1 - own `__proto__` keys are dropped or reparent the result (fixed in working tree).** `cloneValue` and `mergeSettings` previously wrote properties as `out[key] = value` / `base[key] = value`, so a JSON key literally named `__proto__` invoked the prototype setter instead of creating an own property. The working tree now uses `Object.defineProperty` via `defineOwn` and checks own properties with `hasOwnProperty`; `check-merge.mjs` exits 0 on all bounded cases. This remains a valid property, not a checker bug.

## What is not covered

- File I/O, atomic writes, and JSON parse errors in `write-config.mjs` / `refresh-config.mjs`.
- Argument validation and probe parsing (`validateArgs`, `parseProbeResponse`) beyond the valid argument set used to build refresh patches.
- Ordering or concurrency of hook invocations.
- Inputs outside the bounded JSON domain (deep nesting, huge objects, non-JSON values).

## Telling a real bug from a modeling error

If a failure names `__proto__` or reports a non-plain result prototype, it belongs to F1. For any other counterexample, rerun the printed `existing`/`patch` through `mergeSettings` and compare with `specMerge` by hand: if the result differs from the stated recursive merge rule, it is a real bug in `config-lib.mjs`; if the stated rule itself is wrong for intended behavior, update `specMerge` and the property text together.

## Updating the verification

When the covered code changes intentionally, rerun the check, confirm the result matches the new intended behavior, then update the coverage record and sync commit in this file in the same change. When a new edge case should be in scope, add it to `EDGE_EXISTING`/`EDGE_PATCH` or the refresh pools in `check-merge.mjs`. After changes that did not recheck this property, use `/maintain-formal-verification-skill`.
