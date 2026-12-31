---
name: verify
description: Verify changes to the pi-sbx tooling in dev-tools - the scripts/sbx/pi-sbx.sh host CLI, the sbx/pi-env kit config hooks (probe-models, write-config, refresh-config), and the PowerShell mirror. Use when you changed scripts/sbx/ or sbx/pi-env/ or need evidence that those tools behave as a user sees them.
---

# Verify pi-sbx tooling

This repository is a collection of infrastructure tools. The runnable surface with a scripted driver is the Pi Agent Docker Sandboxes tooling:

- `scripts/sbx/pi-sbx.sh` - host-side CLI (`prepare`, `set-secret`, `create`, `doctor`, `allow-host`, `rm`, `cleanup`).
- `sbx/pi-env/hooks/{probe-models,write-config,refresh-config,config-lib}.mjs` - kit config generation and startup refresh inside a sandbox.
- `scripts/sbx/pi-sbx.ps1` - Windows PowerShell mirror (static-only on this host; see `features/windows-helper.md`).

The k8s playbooks, Helm chart, Dockerfiles, notebooks, and `opensslGenerateCerts/` have no scripted verification path in this skill. Do not claim them verified through this harness.

## Launch

There is no server or build step. From the repo root, prepare one isolated run:

```bash
cd /Users/lx/Projects/github/dev-tools
eval "$(.claude/skills/verify/helpers/preflight.sh)"
```

`preflight.sh` creates the run scratch directory at `/tmp/pi-sbx-verify/work/$RUN_ID` (`$WORK`) and the evidence directory at `/tmp/pi-sbx-verify/evidence/$RUN_ID` (`$EVIDENCE`), then prints `RUN_ID`, `ROOT`, `EVIDENCE`, and `WORK` assignments for `eval`.

Requirements: `bash` (macOS 3.2 works), `node` >= 20 on `PATH`. The default harness does not need the real `sbx` binary, Docker, or a gateway secret; it drives the CLI through the production `SBX_BIN` seam pointing at `helpers/sbx-stub` and drives the hooks through their real env-var interface.

Teardown for the run is `bash .claude/skills/verify/helpers/cleanup.sh "$RUN_ID"`.

Real-sandbox mode (creating an actual sandbox with the real `sbx` CLI) is not the default and must be an explicit user request: it needs `sbx login`, Docker running, a gateway secret, and the host steps in `docs/pi-sbx/setup.md`. Evidence from stub mode never proves a real sandbox was created.

## Doctor

Run this first, and again whenever a drive fails oddly:

```bash
bash .claude/skills/verify/helpers/doctor.sh
```

It is read-only. It prints `PASS:`/`FAIL:`/`WARN:` lines and exits non-zero on any FAIL. It checks the CLI and kit files exist, `bash` and `node` versions, `pi-sbx.sh --help` runs, the `sbx-stub` responds, and the scratch root is writable. It reports `pwsh` and the real `sbx` binary as info only.

## Drive

Two drivers, both shipped in `.claude/skills/verify/helpers/`:

- **Host CLI through the stub.** Set `SBX_BIN=$ROOT/.claude/skills/verify/helpers/sbx-stub` for every `pi-sbx.sh` invocation. The stub records each invocation as `ARGS: [cmd] [args...]` in `SBX_STUB_LOG` and captures `--value-stdin` input in `SBX_STUB_STDIN`. State-changing commands (`create`, `rm`, `cleanup`) require `--yes` when stdin is not a TTY. For `cleanup`, also set `HC_BIN=$ROOT/.claude/skills/verify/helpers/hc-stub` so no real Herdr machine command runs. Never point `SBX_BIN` or `HC_BIN` at real host binaries unless the user explicitly asked for real-sandbox mode.
- **Kit hooks directly.** Run `node sbx/pi-env/hooks/<script>.mjs` with `PI_CODING_AGENT_DIR=$WORK/agent` and `PI_ENV_PROBE_FILE=$WORK/probe.json` so nothing touches the real `~/.pi`. For network probe tests, start `node .claude/skills/verify/helpers/mock-gateway.mjs --pid-file "$WORK/mock-gateway.pid"`, read the printed `{"url":...}` line, and pass that URL as `PI_ENV_GATEWAY_BASE_URL`. Stop it in cleanup.

Stable handles: subcommand names and flags, exit codes, `PASS:`/`FAIL:`/`CHECK|<name>|<status>|<detail>` lines, `+ <cmd>` dry-run command echoes, the stub argv log, `--value-stdin` stdin capture, and the JSON files `models.json` / `settings.json` / `.pi-env.json` under `PI_CODING_AGENT_DIR`.

## Evidence

Write every proof artifact under `$EVIDENCE` (`/tmp/pi-sbx-verify/evidence/$RUN_ID/`), one subdirectory per feature (e.g. `$EVIDENCE/sandbox-lifecycle/`). Capture the action and its result, not only the final line:

- For each command, save stdout, stderr, and the exit code separately: `<step>.out`, `<step>.err`, `<step>.exit`.
- For stub-mode CLI proofs, save the stub log (`SBX_STUB_LOG`) and any stdin capture (`SBX_STUB_STDIN`) alongside the command outputs. A dry-run proof is only valid when the stub log is empty.
- For hook proofs, copy the generated `models.json`, `settings.json`, `.pi-env.json`, probe JSON, and the mock-gateway request log (`MOCK_GATEWAY_LOG`) into the feature evidence directory.
- Proof standards: exercise the real user-facing command, not an internal helper; show both the invocation and the resulting state; verify side effects (files written, arguments passed to `sbx`, secret never printed) rather than trusting a success message. The `SBX_BIN` stub and the local HTTP gateway substitute only at the external process/network boundary; state that substitution in the report and never describe it as a real sandbox run.

## Cleanup

```bash
bash .claude/skills/verify/helpers/cleanup.sh "$RUN_ID"
```

Cleanup kills only the mock-gateway PID recorded in `$WORK/mock-gateway.pid` and removes `$WORK`. It never removes `$EVIDENCE`. After cleanup, confirm the evidence directory still holds the proof files. If a real sandbox was created in real-sandbox mode (not the default), remove it separately with `bash scripts/sbx/pi-sbx.sh rm --name <name> --yes`; the `/home/agent/.pi/agent` volume is retained.

## Helpers

All helpers live in `.claude/skills/verify/helpers/` and are executable.

- `preflight.sh [RUN_ID]` - `bash .claude/skills/verify/helpers/preflight.sh`; creates `$WORK` and `$EVIDENCE`, prints `eval`-able assignments. Pass an explicit `RUN_ID` to reuse or script a run.
- `doctor.sh` - `bash .claude/skills/verify/helpers/doctor.sh`; read-only readiness and version check.
- `sbx-stub` - `SBX_BIN=$PWD/.claude/skills/verify/helpers/sbx-stub bash scripts/sbx/pi-sbx.sh ...`; fake `sbx` CLI. Knobs: `SBX_STUB_LOG`, `SBX_STUB_STDIN`, `SBX_STUB_SECRET_MISSING=1|2`, `SBX_STUB_SECRET_ERROR=1`, `SBX_STUB_LS_EMPTY=1`, `SBX_STUB_SANDBOX_NAME`, `SBX_STUB_ENV_JSON`, `SBX_STUB_REMOTE_FILE`, `SBX_STUB_DOCTOR_FAIL=1`, `SBX_STUB_POLICY_DENIED=1`, `SBX_STUB_VOLUMES_EMPTY=1`, `SBX_STUB_VOLUME_LS_FAIL=1`.
- `hc-stub` - `HC_BIN=$PWD/.claude/skills/verify/helpers/hc-stub bash scripts/sbx/pi-sbx.sh cleanup ...`; fake `hc` CLI for `machine ls --json` and `machine rm`. Knobs: `HC_STUB_LOG`, `HC_STUB_MACHINE`, `HC_STUB_LS_FAIL=1`.
- `mock-gateway.mjs` - `node .claude/skills/verify/helpers/mock-gateway.mjs --pid-file "$WORK/mock-gateway.pid"`; local OpenAI-compatible `/v1/models` server on `127.0.0.1:0`. Env: `MOCK_MODEL_ID` (default `example/model-a`), `MOCK_API_KEY` (default `placeholder`), `MOCK_GATEWAY_LOG` (JSONL request log path).
- `cleanup.sh RUN_ID` - `bash .claude/skills/verify/helpers/cleanup.sh "$RUN_ID"`; tears down the run's scratch state and mock gateway, keeps evidence.
