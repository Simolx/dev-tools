# pi-sbx verification map

This directory is the maintained source for verifying the user-facing behavior of the pi-sbx tooling in this repository. Read this index before driving anything, then use the matching feature file as the recipe. The harness and proof conventions live in [../SKILL.md](../SKILL.md).

## Baseline preconditions

- Work from the repo root, `/Users/lx/Projects/github/dev-tools`.
- Run `bash .claude/skills/verify/helpers/doctor.sh` and require every check to pass (the `pwsh` warning is expected on this host).
- Create one isolated run: `eval "$(.claude/skills/verify/helpers/preflight.sh)"`. Use the resulting `$WORK` for scratch state and `$EVIDENCE` for proof artifacts.
- Never point `SBX_BIN` at the real `sbx` binary unless the user explicitly asked for real-sandbox mode.
- Point hook scripts at `PI_CODING_AGENT_DIR="$WORK/agent"` and `PI_ENV_PROBE_FILE="$WORK/probe.json"` so the host's real `~/.pi` is never touched.

## Driving conventions

- Start every recipe from the baseline state unless its preconditions say otherwise.
- Treat every command as literal. Keep quoted values and flags unchanged.
- Run host CLI actions through `bash scripts/sbx/pi-sbx.sh <command>` with `SBX_BIN="$ROOT/.claude/skills/verify/helpers/sbx-stub"` and, for `cleanup`, `HC_BIN="$ROOT/.claude/skills/verify/helpers/hc-stub"`.
- Use a fresh `SBX_STUB_LOG` file per step so a dry-run proof cannot be polluted by an earlier invocation.
- Run hook actions with `node sbx/pi-env/hooks/<script>.mjs` and isolated env vars; use the local mock gateway for network probes.
- Capture stdout, stderr, and exit code separately for every step, plus the stub log or generated JSON files for side-effect proofs.

## Proof and skip reporting

- Capture the user action and the resulting state, not only the final message.
- CLI proof includes the command, stdout, stderr, exit code, and stub argv log.
- Dry-run proof requires an empty stub log.
- Mutation proof includes a read-only second view of the resulting file or captured stdin.
- Record the feature ID and entry point used with every artifact.
- Report an unreachable path with the attempted command and the unmet precondition (for example `pwsh` missing for the Windows helper).
- Do not report a skipped entry point as verified through a different path, and never describe stub-mode evidence as a real sandbox run.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior. It then uses exactly four H2 sections in this order.

1. `Sub-features` lists short IDs with one line for each behavior.
2. `How to get to it (user POV)` lists every user entry point.
3. `Driving it with verify helpers` starts with `Preconditions:` and uses labeled bullets that pair each user action with an exact command and observable result.
4. `Gotchas` lists traps that can waste or invalidate a verification run.

## Features

- [Sandbox lifecycle](./sandbox-lifecycle.md) covers `create`, `doctor`, `rm`, and `cleanup` on the host helper, including the secret guard and dry-run safety.
- [Host setup, secrets, and network allowlist](./host-setup.md) covers `prepare`, `set-secret`, and `allow-host`.
- [Kit config generation and refresh](./kit-config.md) covers `write-config.mjs`, `probe-models.mjs`, and `refresh-config.mjs` as invoked by the kit hooks.
- [Windows PowerShell helper](./windows-helper.md) covers `scripts/sbx/pi-sbx.ps1` parity; unreachable on hosts without `pwsh`.
