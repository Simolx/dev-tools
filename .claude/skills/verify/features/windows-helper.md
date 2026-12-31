# Windows PowerShell helper

`scripts/sbx/pi-sbx.ps1` mirrors the host helper (`prepare`, `set-secret`, `create`, `doctor`, `allow-host`, `rm`, `cleanup`) for Windows with PowerShell 7.3+, using `-DryRun`, `-Yes`, and `-FromEnv` in place of the bash flags.

## Sub-features

- `ps-usage` prints usage and exits 0.
- `ps-dry-run` prints the `sbx` command line without invoking it.
- `ps-secret` passes the key on stdin and never prints it.
- `ps-parity` keeps command names and flag semantics aligned with `scripts/sbx/pi-sbx.sh`.

## How to get to it (user POV)

- On Windows: `pwsh ./scripts/sbx/pi-sbx.ps1 create -Name <name> -Workspace <dir> -GatewayHost <host> -GatewayUrl <url> -ModelId <id> -DryRun`.
- On this host: run the same commands only if `pwsh` is installed; otherwise static review of the script text is the only available check.

## Driving it with verify helpers

Preconditions:

- `eval "$(.claude/skills/verify/helpers/preflight.sh)"` has run and `$WORK`/`$EVIDENCE`/`$ROOT` are set.
- `bash .claude/skills/verify/helpers/doctor.sh` passes; note whether it printed a PASS or WARN line for `pwsh`.
- `pwsh` (PowerShell 7.3+) is on `PATH`. On this host `command -v pwsh` fails, so the runtime steps below are unreachable.

- **Check reachability.** Run `command -v pwsh`. If it prints a path, continue; if not, record the feature as unreachable with the reason `pwsh not installed` and stop.
- **Usage.** Run `pwsh -NoLogo ./scripts/sbx/pi-sbx.ps1 help` and save stdout/exit. Exit code is `0` and output contains `Usage: pi-sbx.ps1`. Running the script with no arguments also prints usage but exits `1`.
- **Create dry-run with stub.** Run `env SBX_BIN="$ROOT/.claude/skills/verify/helpers/sbx-stub" SBX_STUB_LOG="$WORK/ps-create.log" pwsh -NoLogo ./scripts/sbx/pi-sbx.ps1 create -Name pi-env-test -Workspace "$WORK/workspace" -GatewayHost gateway.example.com -GatewayUrl https://gateway.example.com/v1 -ModelId example/model-a -DryRun`. Exit code is `0`, stdout contains `+ ... run -d --name pi-env-test --kit $ROOT/sbx/pi-env`, and the stub log is empty.
- **Secret via env.** Run `env SBX_BIN="$ROOT/.claude/skills/verify/helpers/sbx-stub" SBX_STUB_STDIN="$WORK/ps-secret.stdin" PS_TEST_SECRET=throwaway-test-key pwsh -NoLogo ./scripts/sbx/pi-sbx.ps1 set-secret -GatewayHost gateway.example.com -FromEnv PS_TEST_SECRET`. Exit code is `0`, `$WORK/ps-secret.stdin` equals `throwaway-test-key`, and stdout/stderr do not contain the key.
- **Static parity check.** Run `grep -n "'prepare'\\|'set-secret'\\|'create'\\|'doctor'\\|'allow-host'\\|'rm'\\|'cleanup'" scripts/sbx/pi-sbx.ps1` and compare the subcommand names against `bash scripts/sbx/pi-sbx.sh --help`. The same seven subcommands appear with equivalent flag names (`-DryRun`, `-Yes`, `-FromEnv`, `-Machine`, `-Volume`, `-SshConfig`), and the script accepts both `-Flag value` and `--flag value` forms.
- **Proof.** Save command output, exit codes, and the static parity dump under `$EVIDENCE/windows-helper/`. If `pwsh` was absent, save the failed `command -v pwsh` output as the unreachable reason.

## Gotchas

- This host has no `pwsh`; the repo docs state the Windows helper was reviewed statically only and never dynamically verified. Do not report it as verified without a real `pwsh` run.
- The script requires PowerShell 7.3+; older PowerShell exits with `pi-sbx: PowerShell 7.3+ (pwsh) is required`.
- Parameter names differ from bash flags: `-DryRun`, `-Yes`, `-FromEnv`, and PascalCase command options (`-Name`, `-Workspace`, `-GatewayHost`, `-GatewayUrl`, `-ModelId`, `-GatewayPort`, `-Api`, `-ApiKeyEnv`, `-ProviderId`, `-KitArg`). Both `-Flag value` and `--flag value` are accepted.
- Use a throwaway literal for the secret test value and never a real key.
- Stub-mode PowerShell runs still do not create a real sandbox.
