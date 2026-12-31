# Kit config generation and refresh

The pi-env kit writes Pi configuration from kit arguments at install time, optionally probes the gateway for model metadata, and refreshes metadata on every boot without clobbering user settings.

## Sub-features

- `write-defaults` writes `models.json`, `settings.json`, `.pi-env.json`, and, for baseline, `pstack-models.md` with fallback metadata when no probe result exists.
- `probe-models` fetches `<gatewayBaseUrl>/models` and records context window, max tokens, and reasoning support for configured model IDs.
- `write-with-probe` uses probed metadata unless an explicit argument overrides it.
- `refresh-preserves-user` refreshes only compaction overrides and metadata while keeping user `packages` and other `settings.json` keys.
- `refresh-empty-probe` leaves the install-time configuration untouched when the probe returns nothing.
- `validation-errors` rejects bad arguments (HTTP without opt-in, bad hostname, missing model) with a non-zero exit and a `pi-env: ` message.

## How to get to it (user POV)

- Inside a sandbox the kit hooks run `node sbx/pi-env/hooks/refresh-config.mjs` on startup and `node sbx/pi-env/hooks/write-config.mjs` at install time, with kit arguments supplied as `PI_ENV_*` environment variables.
- From a terminal for verification: `node sbx/pi-env/hooks/write-config.mjs` and `node sbx/pi-env/hooks/refresh-config.mjs` with `PI_CODING_AGENT_DIR`, `PI_ENV_PROBE_FILE`, and the `PI_ENV_*` kit arguments.

## Driving it with verify helpers

Preconditions:

- `eval "$(.claude/skills/verify/helpers/preflight.sh)"` has run and `$WORK`/`$EVIDENCE`/`$ROOT` are set.
- `bash .claude/skills/verify/helpers/doctor.sh` passes.
- Use a fresh `PI_CODING_AGENT_DIR="$WORK/agent-<step>"` per scenario so files from one scenario do not leak into another.

- **Write defaults.** Run `env -i PATH="$PATH" HOME="$HOME" PI_CODING_AGENT_DIR="$WORK/agent-defaults" PI_ENV_PROBE_FILE="$WORK/no-probe.json" PI_ENV_GATEWAY_HOST=gateway.example.com PI_ENV_GATEWAY_BASE_URL=https://gateway.example.com/v1 PI_ENV_MODEL_ID=example/model-a node sbx/pi-env/hooks/write-config.mjs`. Exit code is `0`, stdout contains `metadata contextWindow=128000(default) maxTokens=16384(default) reasoning=false(default) input=text(default)`, `$WORK/agent-defaults/.pi-env.json` lists `"modelId": "example/model-a"` and `"sources"` with `"default"` values, and `$WORK/agent-defaults/pstack-models.md` contains `pi models: opus=gateway/example/model-a, fable=gateway/example/model-a, sonnet=gateway/example/model-a, haiku=gateway/example/model-a`.
- **Probe the gateway.** Start the mock gateway: `node .claude/skills/verify/helpers/mock-gateway.mjs --pid-file "$WORK/mock-gateway.pid" > "$WORK/mock-gateway.json" &` (wait for the JSON line and read `.url`). Run `env -i PATH="$PATH" PI_ENV_PROBE_FILE="$WORK/probe.json" PI_ENV_GATEWAY_BASE_URL="<url from mock-gateway.json>" PI_ENV_MODEL_ID=example/model-a PI_GATEWAY_API_KEY=placeholder MOCK_GATEWAY_LOG="$WORK/mock-requests.jsonl" node sbx/pi-env/hooks/probe-models.mjs`. Exit code is `0`, `$WORK/probe.json` contains `"contextWindow": 1048576`, `"maxTokens": 393216`, and `"reasoning": true` under `"example/model-a"`, and `$WORK/mock-requests.jsonl` has a `GET /v1/models` entry with `"authMatches": true` and `"status": 200`.
- **Write with probe.** Re-run write-config with `PI_ENV_PROBE_FILE="$WORK/probe.json"` and `PI_CODING_AGENT_DIR="$WORK/agent-probe"`. Exit code is `0`, stdout shows `contextWindow=1048576(probe)`, and `$WORK/agent-probe/models.json` has the model with `contextWindow: 1048576`, `maxTokens: 393216`, `reasoning: true`, and provider `apiKey: "$PI_GATEWAY_API_KEY"`.
- **Explicit args override probe.** Re-run write-config with `PI_ENV_PROBE_FILE="$WORK/probe.json"` plus `PI_ENV_CONTEXT_WINDOW=200000` and `PI_ENV_REASONING=false`. Stdout shows `contextWindow=200000(arg) maxTokens=393216(probe) reasoning=false(arg)`.
- **Refresh preserves user settings.** In `$WORK/agent-refresh`, write a `settings.json` containing `{"userSetting":"keep","packages":["npm:user-pkg@1.0.0"]}` and copy `models.json` from `$WORK/agent-probe/models.json`. Run `refresh-config.mjs` with `PI_ENV_PROBE_FILE="$WORK/probe.json"`, `PI_CODING_AGENT_DIR="$WORK/agent-refresh"`, and `PI_ENV_GATEWAY_BASE_URL=<url>`, `PI_ENV_MODEL_ID=example/model-a`, `PI_GATEWAY_API_KEY=placeholder`. Exit code is `0`; `settings.json` still has `"userSetting":"keep"` and `"packages":["npm:user-pkg@1.0.0"]`, while `compaction.modelOverrides["gateway/example/model-a"]` exists.
- **Refresh with an empty probe keeps config.** Point `PI_ENV_GATEWAY_BASE_URL` at `http://127.0.0.1:1/v1` (unreachable) with the same `$WORK/agent-refresh`; run `refresh-config.mjs`. Exit code is `0` and `models.json` and `settings.json` are byte-identical to before the run.
- **Validation error.** Run `env -i PATH="$PATH" PI_CODING_AGENT_DIR="$WORK/agent-bad" PI_ENV_GATEWAY_HOST=gateway.example.com PI_ENV_GATEWAY_BASE_URL=http://gateway.example.com/v1 PI_ENV_MODEL_ID=example/model-a node sbx/pi-env/hooks/write-config.mjs`. Exit code is non-zero, stderr contains `pi-env: gatewayBaseUrl uses http://; set allowInsecureHttp=true`, and no files are created in `$WORK/agent-bad`.
- **Proof.** Save each step's stdout/stderr/exit and copy `models.json`, `settings.json`, `.pi-env.json`, `probe.json`, and `mock-requests.jsonl` into `$EVIDENCE/kit-config/<step>/`. Stop the mock gateway with `bash .claude/skills/verify/helpers/cleanup.sh "$RUN_ID"` after capturing artifacts.

## Gotchas

- Plain `http://` gateway URLs fail validation unless `PI_ENV_ALLOW_INSECURE_HTTP=true` is set. The mock gateway is HTTP, so set that flag whenever you feed its URL into `write-config.mjs` or `refresh-config.mjs`.
- `env -i` strips `PATH` and `HOME`; include `PATH="$PATH"` (and `HOME` when needed) or `node` will not be found.
- The probe script needs the runtime key env var (default `PI_GATEWAY_API_KEY`) to be set to the placeholder value; without it the probe writes `{}` and the refresh leaves config untouched.
- `refresh-config.mjs` exits 0 on an empty/failed probe by design; an exit 0 alone is not proof of a refresh. Compare file contents.
- `write-config.mjs` requires `gatewayHost`; `validateArgs` rejects schemes, ports, or paths in that value.
- `mergeSettings` is recursive, so existing nested keys are preserved; top-level keys from the patch still overwrite. Do not assert whole-file equality after a refresh.
- Do not run these scripts without `PI_CODING_AGENT_DIR` pointed at `$WORK` — the default is the host's real `~/.pi/agent`.
