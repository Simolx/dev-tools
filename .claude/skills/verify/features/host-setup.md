# Host setup, secrets, and network allowlist

The host helper prepares the local `sbx` installation, stores the gateway API key in the host secret store without putting it in argv or output, and can add a sandbox-scoped network allow rule for one hostname.

## Sub-features

- `prepare-dry-run` prints the host setup commands without executing them.
- `prepare-confirm` refuses host writes on non-TTY stdin without `--yes`, and proceeds with `--yes`.
- `set-secret-dry-run` prints the `sbx secret set-custom` command without reading stdin or calling `sbx`.
- `set-secret-stdin` pipes the key on stdin and never prints it.
- `allow-host` adds a sandbox network rule for a single hostname and refuses wildcard patterns.

## How to get to it (user POV)

- Run `bash scripts/sbx/pi-sbx.sh prepare [--install] [--skip-skills] [--gateway-host <host>] [--api-key-env <ENV>] [--dry-run] [--yes]`.
- Run `bash scripts/sbx/pi-sbx.sh set-secret --gateway-host <host> [--api-key-env <ENV>] [--sandbox <name>] [--from-env <VAR>] [--dry-run]` (key from hidden prompt or stdin).
- Run `bash scripts/sbx/pi-sbx.sh allow-host --name <name> <host> [--yes] [--dry-run]`.

## Driving it with verify helpers

Preconditions:

- `eval "$(.claude/skills/verify/helpers/preflight.sh)"` has run and `$WORK`/`$EVIDENCE`/`$ROOT` are set.
- `bash .claude/skills/verify/helpers/doctor.sh` passes.
- Use `STUB="$ROOT/.claude/skills/verify/helpers/sbx-stub"`.

- **Prepare dry-run.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/prepare-dry.log" bash scripts/sbx/pi-sbx.sh prepare --skip-skills --dry-run`. Exit code is `0`, stdout contains `+ $STUB ls --json` and `+ $STUB setup ssh`, and the stub log is empty.
- **Prepare requires confirmation.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/prepare-noyes.log" bash scripts/sbx/pi-sbx.sh prepare --skip-skills < /dev/null`. Exit code is non-zero, stderr mentions `confirmation required`, and the log is empty.
- **Prepare with --yes.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/prepare-yes.log" bash scripts/sbx/pi-sbx.sh prepare --skip-skills --yes < /dev/null`. Exit code is `0` and the log contains `[setup] [ssh]`.
- **Set-secret dry-run.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/secret-dry.log" bash scripts/sbx/pi-sbx.sh set-secret --gateway-host gateway.example.com --api-key-env PI_GATEWAY_API_KEY --dry-run < /dev/null`. Exit code is `0`, stdout contains `sbx secret set-custom --host gateway.example.com --env PI_GATEWAY_API_KEY --value-stdin`, and the stub log is empty.
- **Set-secret via stdin.** Run `printf '%s' 'test-secret-value' | SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/secret.log" SBX_STUB_STDIN="$WORK/secret.stdin" bash scripts/sbx/pi-sbx.sh set-secret --gateway-host gateway.example.com --api-key-env PI_GATEWAY_API_KEY > "$WORK/secret.out" 2> "$WORK/secret.err"`. Exit code is `0`, `$WORK/secret.stdin` equals `test-secret-value`, the log contains `[secret] [set-custom] [--host] [gateway.example.com] [--env] [PI_GATEWAY_API_KEY] [--value-stdin]`, and neither stdout nor stderr contains `test-secret-value`.
- **Empty secret refused.** Run `printf '' | SBX_BIN="$STUB" bash scripts/sbx/pi-sbx.sh set-secret --gateway-host gateway.example.com --api-key-env PI_GATEWAY_API_KEY`. Exit code is non-zero and stderr says the secret is empty.
- **Allow a host.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/allow.log" bash scripts/sbx/pi-sbx.sh allow-host --name pi-env-test repo1.maven.org --yes`. Exit code is `0` and the log contains `[policy] [allow] [network] [--sandbox] [pi-env-test] [repo1.maven.org]`.
- **Refuse wildcard.** Run `SBX_BIN="$STUB" SBX_STUB_LOG="$WORK/allow-wild.log" bash scripts/sbx/pi-sbx.sh allow-host --name pi-env-test '**:443' --yes`. Exit code is non-zero, stderr mentions wildcard, and the log is empty.
- **Proof.** Save stdout, stderr, exit code, and stub log per step under `$EVIDENCE/host-setup/`; copy `$WORK/secret.stdin` into that directory as proof of the stdin value. Grep the stdout/stderr artifacts for the literal test key and record that the search returned no matches.

## Gotchas

- The secret test value must be a throwaway literal like `test-secret-value`; never run this feature with a real gateway key.
- `set-secret` reads stdin when stdin is not a TTY; an interactive terminal prompts with hidden input instead. Use the pipe form for scripted proof.
- `set-secret --from-env VAR` fails when the named environment variable is empty or unset.
- `allow-host` rejects `*` and any host containing `**`; it does not validate that the host resolves.
- `prepare --dry-run` does not check for the `sbx` binary first when the stub is `SBX_BIN` (the stub exists, so the install check passes); on a host without `sbx` and without `--install`, `prepare` exits with install instructions before any stub call.
- `prepare` with `--gateway-host` and no stored secret prompts only on a TTY; on non-TTY it prints the `set-secret` hint and still exits 0.
- `prepare` writes `~/.ssh/config` in real mode; stub mode never touches it.
