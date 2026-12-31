# Sandbox lifecycle

The host helper creates a Pi Agent sandbox from the `sbx/pi-env` kit, checks an existing sandbox with `doctor`, and removes it while keeping the persistent agent volume. Every command echoes the `sbx` calls it makes and supports `--dry-run`.

## Sub-features

- `create-dry-run` prints the full `sbx run` command and touches nothing.
- `create-secret-guard` refuses to create when the gateway secret is missing.
- `create-run` creates the sandbox with the expected `--kit` and `--kit-arg` arguments and prints the Orca SSH target.
- `doctor-pass` reports PASS lines and exits 0 when every check succeeds.
- `doctor-fail` reports FAIL and exits non-zero when a remote check or the gateway policy fails.
- `rm` removes the sandbox after confirmation and reports volume retention.
- `cleanup` removes the sandbox and Herdr machine registration, optionally removes the retained volume and SSH config, and skips an unregistered machine.

## How to get to it (user POV)

- Run `bash scripts/sbx/pi-sbx.sh create --name <name> --workspace <dir> --gateway-host <host> --gateway-url <url> --model-id <id> [--yes] [--dry-run]`.
- Run `bash scripts/sbx/pi-sbx.sh doctor --name <name>`.
- Run `bash scripts/sbx/pi-sbx.sh rm --name <name> [--yes] [--dry-run]`.
- Run `bash scripts/sbx/pi-sbx.sh cleanup --name <name> [--machine MACHINE] [--volume] [--ssh-config] [--dry-run] [--yes]`.

## Driving it with verify helpers

Preconditions:

- `eval "$(.claude/skills/verify/helpers/preflight.sh)"` has run and `$WORK`/`$EVIDENCE`/`$ROOT` are set.
- `bash .claude/skills/verify/helpers/doctor.sh` passes.
- Use `STUB="$ROOT/.claude/skills/verify/helpers/sbx-stub"`.

- **Create dry-run.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/lifecycle-builtin-dry.log" bash scripts/sbx/pi-sbx.sh create --name pi-env-test --workspace "$WORK/workspace" --gateway-host gateway.example.com --gateway-url https://gateway.example.com/v1 --model-id example/model-a --dry-run`. Exit code is `0`, stdout contains `+ $STUB run -d --name pi-env-test --kit $ROOT/sbx/pi-env`, `--kit-arg pi-env.gatewayHost=gateway.example.com`, and `sbx/pi:latest $WORK/workspace`; the stub log file does not exist or is empty.
- **Missing secret refused.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/secret-guard.log" SBX_STUB_SECRET_MISSING=1 bash scripts/sbx/pi-sbx.sh create --name pi-env-test --workspace "$WORK/workspace" --gateway-host gateway.example.com --gateway-url https://gateway.example.com/v1 --model-id example/model-a --yes`. Exit code is non-zero, stderr mentions `set-secret`, and the log has no `[run]` entry.
- **Create succeeds.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/create.log" bash scripts/sbx/pi-sbx.sh create --name pi-env-test --workspace "$WORK/workspace" --gateway-host gateway.example.com --gateway-url https://gateway.example.com/v1 --model-id example/model-a --kit-arg contextWindow=1048576 --kit-arg reasoning=true --yes`. Exit code is `0`, stdout contains `pi-env-test.sbx` and `_default_user_`, and the log contains `[run] [-d] [--name] [pi-env-test] [--kit] [$ROOT/sbx/pi-env]`, `pi-env.contextWindow=1048576`, and `[sbx/pi:latest] [$WORK/workspace]`.
- **Doctor passes.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/doctor-pass.log" bash scripts/sbx/pi-sbx.sh doctor --name pi-env-test`. Exit code is `0`, stdout begins with `PASS: sandbox-exists (pi-env-test)` and includes `PASS: policy-gateway (gateway.example.com:443)`, `PASS: secret (gateway.example.com / PI_GATEWAY_API_KEY)`, `PASS: volume (/home/agent/.pi/agent)`, and the final line is `pi-sbx: doctor checks passed`.
- **Doctor fails on remote check.** Run `SBX_BIN="$STUB" SBX_STUB_DOCTOR_FAIL=1 bash scripts/sbx/pi-sbx.sh doctor --name pi-env-test`. Exit code is non-zero and stdout contains `FAIL: rustc`.
- **Doctor fails on denied policy.** Run `SBX_BIN="$STUB" SBX_STUB_POLICY_DENIED=1 bash scripts/sbx/pi-sbx.sh doctor --name pi-env-test`. Exit code is non-zero and stdout contains `FAIL: policy-gateway`.
- **Remove dry-run.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/rm-dry.log" bash scripts/sbx/pi-sbx.sh rm --name pi-env-test --dry-run`. Exit code is `0`, stdout contains `+ $STUB rm --force pi-env-test`, and the stub log is empty.
- **Remove succeeds.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/rm.log" bash scripts/sbx/pi-sbx.sh rm --name pi-env-test --yes`. Exit code is `0`, the log contains `[rm] [--force] [pi-env-test]`, and stdout mentions the retained `volume`.
- **Cleanup dry-run.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/cleanup-dry.log" HC_BIN="$ROOT/.claude/skills/verify/helpers/hc-stub" HC_STUB_LOG="$WORK/cleanup-dry.hc.log" bash scripts/sbx/pi-sbx.sh cleanup --name pi-env-test --volume --ssh-config --dry-run`. Exit code is `0`, stdout contains `+ $STUB rm --force pi-env-test`, `+ $HC_STUB machine rm pi-env-test`, `volume rm --force`, and `+ $STUB setup ssh remove`; both stub logs are empty.
- **Cleanup succeeds.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/cleanup.log" HC_BIN="$ROOT/.claude/skills/verify/helpers/hc-stub" HC_STUB_LOG="$WORK/cleanup.hc.log" HC_STUB_MACHINE=pi-env-test bash scripts/sbx/pi-sbx.sh cleanup --name pi-env-test --volume --ssh-config --yes`. Exit code is `0`, stdout mentions `cleanup finished`, the sbx log contains `[rm] [--force] [pi-env-test]`, `[volume] [ls] [-q] [--sandbox] [pi-env-test]`, `[volume] [rm] [--force] [sandbox-volume-test]`, and `[setup] [ssh] [remove]`, and the hc log contains `[machine] [rm] [pi-env-test]`.
- **Proof.** Save each step's stdout (`$EVIDENCE/sandbox-lifecycle/<step>.out`), stderr (`.err`), exit code (`.exit`), and the stub logs (`$EVIDENCE/sandbox-lifecycle/<step>.log`). The stub log plus `--yes`/`--dry-run` contrast shows which `sbx` calls actually ran. For cleanup proof, also save the hc stub log.

## Gotchas

- `--workspace` must be an existing directory; `create` fails early otherwise. Use `$WORK/workspace` created by `preflight.sh`.
- Both `No secrets found` and `No custom secrets found` from `sbx secret ls` are treated as a missing secret; a non-zero `secret ls` exit is also treated as missing.
- Without `--yes`, `create`/`rm` fail on non-TTY stdin. Drive from a scripted shell with `--yes` or `< /dev/null` so the failure mode is explicit.
- `--kit-arg` accepts both `pi-env.key=value` and `key=value`; keys the helper recognizes are placed in their canonical flag position, while others pass through in the given order.
- `doctor` builds a remote shell script out of `.pi-env.json` (calls `sbx exec <name> -- cat /home/agent/.pi/agent/.pi-env.json` first). If your stub log needs the remote script, set `SBX_STUB_REMOTE_FILE`.
- A dry-run that leaves a stale `SBX_STUB_LOG` from an earlier step looks like an execution. Use a fresh log file per step.
- Stub mode never creates a real sandbox; state that in reports.
- For `cleanup`, always set `HC_BIN="$ROOT/.claude/skills/verify/helpers/hc-stub"` so a real Herdr machine is never listed or removed in stub mode; test the failure path with `HC_STUB_LS_FAIL=1` or `SBX_STUB_VOLUME_LS_FAIL=1`.
