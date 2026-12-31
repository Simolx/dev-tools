#!/usr/bin/env bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
SCRIPT="$ROOT/scripts/sbx/pi-sbx.sh"
KIT="$ROOT/sbx/pi-env"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
WS="$TMP/workspace"
mkdir -p "$WS"
STUB="$TMP/bin/sbx"
HC_STUB="$TMP/bin/hc"
mkdir -p "$TMP/bin"

cat > "$STUB" <<'STUB'
#!/usr/bin/env bash
log="${SBX_STUB_LOG:-/dev/null}"
{
  printf 'ARGS:'
  for a in "$@"; do printf ' [%s]' "$a"; done
  printf '\n'
} >> "$log"

has_stdin=0
for a in "$@"; do
  if [ "$a" = "--value-stdin" ]; then has_stdin=1; fi
done
if [ "$has_stdin" = "1" ]; then
  cat > "${SBX_STUB_STDIN:-/dev/null}"
fi

case "${1:-}" in
  secret)
    case "${2:-}" in
      ls)
        if [ "${SBX_STUB_SECRET_ERROR:-0}" = "1" ]; then
          echo "error: secret store unavailable" >&2
          exit 2
        elif [ "${SBX_STUB_SECRET_MISSING:-0}" = "2" ]; then
          echo "No custom secrets found"
        elif [ "${SBX_STUB_SECRET_MISSING:-0}" = "1" ]; then
          echo "No secrets found"
        else
          echo "PLACEHOLDER  HOST  ENV"
          echo "sbx-cs-test  gateway.example.com  PI_GATEWAY_API_KEY"
        fi
        ;;
      set-custom)
        echo "sbx-cs-test"
        ;;
    esac
    ;;
  run)
    echo "sandbox created"
    ;;
  ls)
    if [ "${SBX_STUB_LS_EMPTY:-0}" = "1" ]; then
      echo "[]"
    else
      echo "[{\"name\":\"${SBX_STUB_SANDBOX_NAME:-pi-env-test}\"}]"
    fi
    ;;
  inspect)
    echo "sandbox inspect ok"
    ;;
  exec)
    is_cat=0
    is_lc=0
    for a in "$@"; do
      if [ "$a" = "cat" ]; then is_cat=1; fi
      if [ "$a" = "-lc" ]; then is_lc=1; fi
    done
    if [ "$is_cat" = "1" ]; then
      if [ -n "${SBX_STUB_ENV_JSON:-}" ]; then
        cat "$SBX_STUB_ENV_JSON"
      else
        cat <<'JSON'
{
  "providerId": "gateway",
  "modelId": "example/model-a",
  "defaultModelId": "example/model-a",
  "apiKeyEnv": "PI_GATEWAY_API_KEY",
  "gatewayHost": "gateway.example.com",
  "gatewayPort": 443,
  "packageProfile": "baseline",
  "models": ["example/model-a"]
}
JSON
      fi
    elif [ "$is_lc" = "1" ] && [ -n "${SBX_STUB_REMOTE_FILE:-}" ]; then
      last_arg=""
      for a in "$@"; do last_arg=$a; done
      printf '%s\n' "$last_arg" > "$SBX_STUB_REMOTE_FILE"
      echo "CHECK|pi|PASS|1.12.0"
    elif [ "${SBX_STUB_DOCTOR_FAIL:-0}" = "1" ]; then
      echo "CHECK|rustc|FAIL|expected 1.100.1"
    else
      echo "CHECK|pi|PASS|1.12.0"
    fi
    ;;
  policy)
    if [ "${2:-}" = "check" ]; then
      if [ "${SBX_STUB_POLICY_DENIED:-0}" = "1" ]; then
        echo '{"allowed": false, "reason": "No matching allow rule (default deny)"}'
      else
        echo '{"allowed": true}'
      fi
    else
      echo "allowed"
    fi
    ;;
  volume)
    if [ "${2:-}" = "ls" ] && [ "${3:-}" = "-q" ]; then
      if [ "${SBX_STUB_VOLUME_LS_FAIL:-0}" = "1" ]; then
        echo "error: volume list failed" >&2
        exit 2
      elif [ "${SBX_STUB_VOLUMES_EMPTY:-0}" = "1" ]; then
        :
      else
        echo "sandbox-volume-test"
      fi
    else
      echo "/home/agent/.pi/agent  2g"
    fi
    ;;
  rm)
    echo "removed"
    ;;
  setup)
    if [ "${2:-}" = "ssh" ] && [ "${3:-}" = "remove" ]; then
      echo "ssh config removed"
    else
      echo "ssh configured"
    fi
    ;;
  skills)
    echo "skills added"
    ;;
esac
STUB
chmod +x "$STUB"

cat > "$HC_STUB" <<'HCSTUB'
#!/usr/bin/env bash
log="${HC_STUB_LOG:-/dev/null}"
{
  printf 'HC:'
  for a in "$@"; do printf ' [%s]' "$a"; done
  printf '\n'
} >> "$log"

case "${1:-}" in
  machine)
    case "${2:-}" in
      ls)
        if [ "${HC_STUB_LS_FAIL:-0}" = "1" ]; then
          echo "error: machine list failed" >&2
          exit 2
        elif [ "${HC_STUB_MACHINE:-}" = "" ]; then
          echo '{"machines":[]}'
        else
          echo "{\"machines\":[{\"name\":\"${HC_STUB_MACHINE}\"}]}"
        fi
        ;;
      rm)
        echo "removed machine"
        ;;
    esac
    ;;
esac
HCSTUB
chmod +x "$HC_STUB"

failures=0
fail() {
  printf 'FAIL: %s\n' "$*" >&2
  failures=$((failures + 1))
}
assert_rc() {
  if [ "$1" -ne "$2" ]; then fail "$3: expected exit $2, got $1"; fi
}
assert_contains() {
  case "$1" in
    *"$2"*) ;;
    *) fail "$3: expected output to contain: $2" ;;
  esac
}
assert_not_contains() {
  case "$1" in
    *"$2"*) fail "$3: output must not contain: $2" ;;
    *) ;;
  esac
}
new_log() {
  local f="$TMP/log-$1"
  : > "$f"
  printf '%s' "$f"
}

# 1. create --dry-run prints the command and does not execute sbx.
log=$(new_log 1)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" bash "$SCRIPT" create \
  --name pi-env-test --workspace "$WS" \
  --gateway-host gateway.example.com \
  --gateway-url https://gateway.example.com/v1 \
  --model-id example/model-a --dry-run 2>&1)
rc=$?
assert_rc "$rc" 0 "create --dry-run"
assert_contains "$out" "+ $STUB run -d --name pi-env-test --kit $KIT" "create --dry-run command"
assert_contains "$out" "--kit-arg pi-env.gatewayHost=gateway.example.com" "create --dry-run gatewayHost arg"
assert_contains "$out" "sbx/pi:latest $WS" "create --dry-run workload and workspace"
if [ -s "$log" ]; then fail "create --dry-run invoked sbx"; fi

# 2. create without a stored secret fails before sbx run.
log=$(new_log 2)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" SBX_STUB_SECRET_MISSING=1 bash "$SCRIPT" create \
  --name pi-env-test --workspace "$WS" \
  --gateway-host gateway.example.com \
  --gateway-url https://gateway.example.com/v1 \
  --model-id example/model-a --yes 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then fail "create without secret should fail"; fi
assert_contains "$out" "set-secret" "create without secret hint"
if grep -q '\[run\]' "$log"; then fail "create without secret still invoked sbx run"; fi

# 2b. create treats "No custom secrets found" as a missing secret too.
log=$(new_log 2b)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" SBX_STUB_SECRET_MISSING=2 bash "$SCRIPT" create \
  --name pi-env-test --workspace "$WS" \
  --gateway-host gateway.example.com \
  --gateway-url https://gateway.example.com/v1 \
  --model-id example/model-a --yes 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then fail "create without custom secret should fail"; fi
assert_contains "$out" "set-secret" "create without custom secret hint"
if grep -q '\[run\]' "$log"; then fail "create without custom secret still invoked sbx run"; fi

# 3. create with a stored secret invokes sbx run with full arguments.
log=$(new_log 3)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" bash "$SCRIPT" create \
  --name pi-env-test --workspace "$WS" \
  --gateway-host gateway.example.com \
  --gateway-url https://gateway.example.com/v1 \
  --model-id example/model-a \
  --kit-arg contextWindow=1048576 --kit-arg reasoning=true --yes 2>&1)
rc=$?
assert_rc "$rc" 0 "create with secret"
assert_contains "$(cat "$log")" "[run] [-d] [--name] [pi-env-test] [--kit] [$KIT]" "create sbx run arguments"
assert_contains "$(cat "$log")" "pi-env.contextWindow=1048576" "create kit arg passthrough"
assert_contains "$(cat "$log")" "[sbx/pi:latest] [$WS]" "create workload and workspace"
assert_contains "$out" "pi-env-test.sbx" "create prints Orca SSH target"
assert_contains "$out" "_default_user_" "create prints Orca SSH user"

# 4. set-secret --dry-run does not read stdin or call sbx.
log=$(new_log 4)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" bash "$SCRIPT" set-secret \
  --gateway-host gateway.example.com --api-key-env PI_GATEWAY_API_KEY --dry-run < /dev/null 2>&1)
rc=$?
assert_rc "$rc" 0 "set-secret --dry-run"
assert_contains "$out" "sbx secret set-custom --host gateway.example.com --env PI_GATEWAY_API_KEY --value-stdin" "set-secret --dry-run command"
if [ -s "$log" ]; then fail "set-secret --dry-run invoked sbx"; fi

# 5. set-secret passes the key on stdin and never prints it.
log=$(new_log 5)
stdin_file="$TMP/stdin-5"
out_file="$TMP/out-5"
err_file="$TMP/err-5"
printf '%s' 'test-secret-value' | \
  SBX_BIN="$STUB" SBX_STUB_LOG="$log" SBX_STUB_STDIN="$stdin_file" \
  bash "$SCRIPT" set-secret --gateway-host gateway.example.com \
  --api-key-env PI_GATEWAY_API_KEY > "$out_file" 2> "$err_file"
rc=$?
assert_rc "$rc" 0 "set-secret stdin"
assert_contains "$(cat "$log")" "[secret] [set-custom] [--host] [gateway.example.com] [--env] [PI_GATEWAY_API_KEY] [--value-stdin]" "set-secret arguments"
if [ "$(cat "$stdin_file" 2>/dev/null)" != "test-secret-value" ]; then
  fail "set-secret did not pipe the secret to stdin"
fi
if grep -q 'test-secret-value' "$out_file" "$err_file"; then
  fail "set-secret leaked the secret to stdout/stderr"
fi

# 6. doctor reports FAIL and exits non-zero when a check fails; PASS when all pass.
log=$(new_log 6)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" SBX_STUB_DOCTOR_FAIL=1 bash "$SCRIPT" doctor --name pi-env-test 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then fail "doctor should exit non-zero on failure"; fi
assert_contains "$out" "FAIL" "doctor failure output"

log=$(new_log 6b)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" bash "$SCRIPT" doctor --name pi-env-test 2>&1)
rc=$?
assert_rc "$rc" 0 "doctor pass"
assert_contains "$out" "PASS" "doctor pass output"

# 7. rm --dry-run does not call sbx; rm --yes calls sbx rm --force.
log=$(new_log 7)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" bash "$SCRIPT" rm --name pi-env-test --dry-run 2>&1)
rc=$?
assert_rc "$rc" 0 "rm --dry-run"
assert_contains "$out" "+ $STUB rm --force pi-env-test" "rm --dry-run command"
if [ -s "$log" ]; then fail "rm --dry-run invoked sbx"; fi

log=$(new_log 7b)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" bash "$SCRIPT" rm --name pi-env-test --yes 2>&1)
rc=$?
assert_rc "$rc" 0 "rm --yes"
assert_contains "$(cat "$log")" "[rm] [--force] [pi-env-test]" "rm --yes arguments"
assert_contains "$out" "volume" "rm prints volume retention hint"

# 8. allow-host calls sbx policy allow network.
log=$(new_log 8)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" bash "$SCRIPT" allow-host \
  --name pi-env-test repo1.maven.org --yes 2>&1)
rc=$?
assert_rc "$rc" 0 "allow-host"
assert_contains "$(cat "$log")" "[policy] [allow] [network] [--sandbox] [pi-env-test] [repo1.maven.org]" "allow-host arguments"

# 9. prepare --dry-run prints setup commands without calling sbx.
log=$(new_log 9)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" bash "$SCRIPT" prepare --skip-skills --dry-run 2>&1)
rc=$?
assert_rc "$rc" 0 "prepare --dry-run"
assert_contains "$out" "+ $STUB setup ssh" "prepare --dry-run setup ssh"
assert_contains "$out" "+ $STUB ls --json" "prepare --dry-run login check"
if [ -s "$log" ]; then fail "prepare --dry-run invoked sbx"; fi


# 10. doctor fails when the gateway policy is denied even if the reason contains "allow".
log=$(new_log 10)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" SBX_STUB_POLICY_DENIED=1 bash "$SCRIPT" doctor --name pi-env-test 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then fail "doctor should fail when policy is denied"; fi
assert_contains "$out" "FAIL: policy-gateway" "doctor denied policy output"

# 11. doctor remote script treats a missing command as FAIL, not PASS with "not found".
remote=$(PI_SBX_LIB_ONLY=1 bash -c 'source "$1"; doctor_remote_script gateway example/model-a PI_GATEWAY_API_KEY "example/model-a"' _ "$SCRIPT")
out=$(PATH=/nonexistent /bin/sh -c "$remote" 2>&1 || true)
assert_contains "$out" "CHECK|pi|FAIL|" "doctor missing command should fail"

# 11b. doctor remote script checks uv/herdr/persistent env and no longer requires Poetry.
remote=$(PI_SBX_LIB_ONLY=1 bash -c 'source "$1"; doctor_remote_script gateway example/model-a PI_GATEWAY_API_KEY "example/model-a"' _ "$SCRIPT")
assert_contains "$remote" "check_contains uv 0.14.0 uv --version" "doctor uv version check"
assert_contains "$remote" "check_contains \"uv python\" 3.15.3 uv python find 3.15.3" "doctor uv python check"
assert_contains "$remote" "check_contains herdr-core 0.1.23 herdr-core --version" "doctor herdr-core check"
assert_contains "$remote" "check_contains hc 0.1.23 hc --version" "doctor hc check"
assert_contains "$remote" "check_file_contains AGENTS.md-uv /home/agent/.pi/agent/AGENTS.md 'uv sync'" "doctor AGENTS uv rule check"
assert_contains "$remote" "check_file_contains AGENTS.md /home/agent/.pi/agent/AGENTS.md 'Python 依赖与虚拟环境管理'" "doctor AGENTS heading check"
assert_contains "$remote" "check_nonempty python3-config python3-config --prefix" "doctor python3-config check"
assert_contains "$remote" 'UV_PYTHON' "doctor persistent UV_PYTHON check"
assert_contains "$remote" 'expected '\''true 3.15.3'\''' "doctor persistent-env expected value"
assert_not_contains "$remote" "poetry" "doctor remote script must not reference poetry"
assert_contains "$remote" "check_nonempty git git --version" "doctor git check"
assert_contains "$remote" "check_nonempty gh gh --version" "doctor gh check"
assert_contains "$remote" "check_nonempty jq jq --version" "doctor jq check"
assert_contains "$remote" "check_nonempty rg rg --version" "doctor rg check"
assert_contains "$remote" "check_contains bun 1.5.0 bun --version" "doctor bun check"
assert_contains "$remote" "for token in pi-subagents superpowers pstack-claude pi-plan-mode" "doctor pstack package check"
assert_contains "$remote" "check_file_contains pstack-settings /home/agent/.pi/agent/settings.json 'git:github.com/michael-denyer/pstack-claude@v1.0.4'" "doctor pstack settings check"
assert_contains "$remote" "check_file_contains pstack-skill /home/agent/.pi/agent/git/github.com/michael-denyer/pstack-claude/plugins/pstack/skills/poteto-mode/SKILL.md 'name: poteto-mode'" "doctor pstack skill file check"
assert_contains "$remote" "matt-code-review" "doctor mattpocock renamed skill check"
assert_contains "$remote" "matt-tdd" "doctor mattpocock tdd rename check"
assert_contains "$remote" "matt-teach" "doctor mattpocock teach rename check"
assert_contains "$remote" "mattpocock-skills" "doctor mattpocock skill set check"
assert_contains "$remote" "commander_cache" "doctor commander cache check"
assert_contains "$remote" "check_file_contains pstack-models /home/agent/.pi/agent/pstack-models.md" "doctor pstack models check"
assert_contains "$remote" "DEFAULT_MODEL='example/model-a'" "doctor default model variable"

# 12. doctor keeps models with bracket/glob characters intact in the remote script.
env_json="$TMP/env-12.json"
cat > "$env_json" <<'JSON'
{
  "providerId": "gateway",
  "modelId": "example/model-a[1m]",
  "defaultModelId": "example/model-a[1m]",
  "apiKeyEnv": "PI_GATEWAY_API_KEY",
  "gatewayHost": "gateway.example.com",
  "gatewayPort": 443,
  "packageProfile": "baseline",
  "models": ["example/model-a[1m]", "example/model-b"]
}
JSON
remote_file="$TMP/remote-12.sh"
log=$(new_log 12)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" SBX_STUB_ENV_JSON="$env_json" SBX_STUB_REMOTE_FILE="$remote_file" bash "$SCRIPT" doctor --name pi-env-test 2>&1)
rc=$?
assert_rc "$rc" 0 "doctor bracket model run"
assert_contains "$(cat "$remote_file")" "example/model-a[1m]" "remote script contains bracket model"
assert_contains "$(cat "$remote_file")" "example/model-b" "remote script contains second model"
assert_contains "$(cat "$remote_file")" "set -f" "remote script disables globbing"

# 12b. doctor passes a distinct defaultModelId into the pstack-models check.
env_json="$TMP/env-12b.json"
cat > "$env_json" <<'JSON'
{
  "providerId": "gateway",
  "modelId": "example/model-a",
  "defaultModelId": "example/default-b",
  "apiKeyEnv": "PI_GATEWAY_API_KEY",
  "gatewayHost": "gateway.example.com",
  "gatewayPort": 443,
  "packageProfile": "baseline",
  "models": ["example/model-a", "example/default-b"]
}
JSON
remote_file="$TMP/remote-12b.sh"
log=$(new_log 12b)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" SBX_STUB_ENV_JSON="$env_json" SBX_STUB_REMOTE_FILE="$remote_file" bash "$SCRIPT" doctor --name pi-env-test 2>&1)
rc=$?
assert_rc "$rc" 0 "doctor distinct default model run"
assert_contains "$(cat "$remote_file")" "DEFAULT_MODEL='example/default-b'" "remote script uses defaultModelId for pstack models"
assert_contains "$(cat "$remote_file")" 'pi models: opus=$PROVIDER/$DEFAULT_MODEL' "remote script checks pstack models mapping"

# 13. prepare refuses non-TTY host writes without --yes; --yes proceeds.
log=$(new_log 13)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" bash "$SCRIPT" prepare --skip-skills < /dev/null 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then fail "prepare without --yes on non-TTY should fail"; fi
if [ -s "$log" ]; then fail "prepare without --yes still invoked sbx"; fi

log=$(new_log 13b)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" bash "$SCRIPT" prepare --skip-skills --yes < /dev/null 2>&1)
rc=$?
assert_rc "$rc" 0 "prepare --yes"
assert_contains "$(cat "$log")" "[setup] [ssh]" "prepare --yes runs setup ssh"

# 14. allow-host rejects wildcard patterns containing **.
log=$(new_log 14)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" bash "$SCRIPT" allow-host --name pi-env-test '**:443' --yes 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then fail "allow-host should reject ** wildcard"; fi
if [ -s "$log" ]; then fail "allow-host wildcard still invoked sbx"; fi

# 15. create fails when sbx secret ls itself errors.
log=$(new_log 15)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" SBX_STUB_SECRET_ERROR=1 bash "$SCRIPT" create \
  --name pi-env-test --workspace "$WS" \
  --gateway-host gateway.example.com \
  --gateway-url https://gateway.example.com/v1 \
  --model-id example/model-a --yes 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then fail "create should fail when secret ls errors"; fi
if grep -q '\[run\]' "$log"; then fail "create with secret ls error still invoked sbx run"; fi

# 16. cleanup --dry-run previews sandbox and Herdr machine removal without calling sbx/hc.
log=$(new_log 16)
hclog="$TMP/hclog-16"; : > "$hclog"
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" HC_BIN="$HC_STUB" HC_STUB_LOG="$hclog" bash "$SCRIPT" cleanup --name pi-env-test --dry-run 2>&1)
rc=$?
assert_rc "$rc" 0 "cleanup --dry-run"
assert_contains "$out" "+ $STUB rm --force pi-env-test" "cleanup dry-run sbx rm"
assert_contains "$out" "+ $HC_STUB machine rm pi-env-test" "cleanup dry-run hc machine rm"
assert_contains "$out" "Herdr App" "cleanup dry-run manual Herdr item"
assert_contains "$out" "Orca" "cleanup dry-run manual Orca item"
assert_not_contains "$out" "PERMANENTLY" "cleanup dry-run without --volume has no volume warning"
if [ -s "$log" ] || [ -s "$hclog" ]; then fail "cleanup --dry-run invoked sbx/hc"; fi

# 17. cleanup --dry-run with --volume --ssh-config previews optional destructive steps.
log=$(new_log 17)
hclog="$TMP/hclog-17"; : > "$hclog"
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" HC_BIN="$HC_STUB" HC_STUB_LOG="$hclog" bash "$SCRIPT" cleanup --name pi-env-test --machine custom.sbx --volume --ssh-config --dry-run 2>&1)
rc=$?
assert_rc "$rc" 0 "cleanup --dry-run optional flags"
assert_contains "$out" "+ $HC_STUB machine rm custom.sbx" "cleanup --machine override"
assert_contains "$out" "volume rm --force" "cleanup dry-run volume rm"
assert_contains "$out" "+ $STUB setup ssh remove" "cleanup dry-run setup ssh remove"
assert_contains "$out" "PERMANENTLY deletes" "cleanup dry-run volume warning"
if [ -s "$log" ] || [ -s "$hclog" ]; then fail "cleanup --dry-run optional flags invoked sbx/hc"; fi

# 18. cleanup refuses non-TTY writes without --yes.
log=$(new_log 18)
hclog="$TMP/hclog-18"; : > "$hclog"
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" HC_BIN="$HC_STUB" HC_STUB_LOG="$hclog" bash "$SCRIPT" cleanup --name pi-env-test < /dev/null 2>&1)
rc=$?
if [ "$rc" -eq 0 ]; then fail "cleanup without --yes on non-TTY should fail"; fi
if [ -s "$log" ] || [ -s "$hclog" ]; then fail "cleanup without --yes still invoked sbx/hc"; fi

# 19. cleanup --yes removes sandbox and a registered Herdr machine, keeping the volume by default.
log=$(new_log 19)
hclog="$TMP/hclog-19"; : > "$hclog"
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" HC_BIN="$HC_STUB" HC_STUB_LOG="$hclog" HC_STUB_MACHINE="pi-env-test" bash "$SCRIPT" cleanup --name pi-env-test --yes 2>&1)
rc=$?
assert_rc "$rc" 0 "cleanup --yes with machine"
assert_contains "$(cat "$log")" "[rm] [--force] [pi-env-test]" "cleanup sbx rm args"
assert_contains "$(cat "$hclog")" "[machine] [ls] [--json]" "cleanup hc machine ls"
assert_contains "$(cat "$hclog")" "[machine] [rm] [pi-env-test]" "cleanup hc machine rm"
assert_not_contains "$(cat "$log")" "[volume] [rm]" "cleanup keeps volume by default"
assert_contains "$out" "retained volume /home/agent/.pi/agent was kept" "cleanup prints retained volume hint"

# 20. cleanup skips hc machine rm when the machine is not registered.
log=$(new_log 20)
hclog="$TMP/hclog-20"; : > "$hclog"
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" HC_BIN="$HC_STUB" HC_STUB_LOG="$hclog" bash "$SCRIPT" cleanup --name pi-env-test --machine custom.sbx --yes 2>&1)
rc=$?
assert_rc "$rc" 0 "cleanup missing machine"
assert_contains "$out" "Herdr machine 'custom.sbx' is not registered; skipping hc machine rm" "cleanup skip message"
assert_not_contains "$(cat "$hclog")" "[machine] [rm]" "cleanup must not call hc machine rm when absent"

# 21. cleanup --volume --ssh-config deletes retained volume and removes SSH config.
log=$(new_log 21)
hclog="$TMP/hclog-21"; : > "$hclog"
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" HC_BIN="$HC_STUB" HC_STUB_LOG="$hclog" HC_STUB_MACHINE="pi-env-test" bash "$SCRIPT" cleanup --name pi-env-test --volume --ssh-config --yes 2>&1)
rc=$?
assert_rc "$rc" 0 "cleanup --volume --ssh-config"
assert_contains "$(cat "$log")" "[volume] [ls] [-q] [--sandbox] [pi-env-test]" "cleanup volume ls"
assert_contains "$(cat "$log")" "[volume] [rm] [--force] [sandbox-volume-test]" "cleanup volume rm"
assert_contains "$(cat "$log")" "[setup] [ssh] [remove]" "cleanup ssh config remove"
assert_contains "$out" "cleanup finished for pi-env-test" "cleanup summary"

# 22. cleanup still removes the sandbox when hc is not installed.
log=$(new_log 22)
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" HC_BIN="$TMP/no-such-hc" bash "$SCRIPT" cleanup --name pi-env-test --yes 2>&1)
rc=$?
assert_rc "$rc" 0 "cleanup without hc"
assert_contains "$out" "hc not found; skipping Herdr machine removal" "cleanup hc missing hint"
assert_contains "$(cat "$log")" "[rm] [--force] [pi-env-test]" "cleanup without hc still removes sandbox"

# 23. cleanup warns and fails when hc machine ls fails instead of claiming the machine is absent.
log=$(new_log 23)
hclog="$TMP/hclog-23"; : > "$hclog"
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" HC_BIN="$HC_STUB" HC_STUB_LOG="$hclog" HC_STUB_LS_FAIL=1 bash "$SCRIPT" cleanup --name pi-env-test --yes 2>&1)
rc=$?
assert_rc "$rc" 1 "cleanup hc machine ls failure"
assert_contains "$out" "hc machine ls failed" "cleanup hc machine ls failure warning"
assert_not_contains "$out" "is not registered" "cleanup must not claim unregistered when hc ls fails"
assert_not_contains "$(cat "$hclog")" "[machine] [rm]" "cleanup must not call hc rm after ls failure"

# 24. cleanup warns and fails when sbx volume ls fails instead of claiming no volumes exist.
log=$(new_log 24)
hclog="$TMP/hclog-24"; : > "$hclog"
out=$(SBX_BIN="$STUB" SBX_STUB_LOG="$log" HC_BIN="$HC_STUB" HC_STUB_LOG="$hclog" SBX_STUB_VOLUME_LS_FAIL=1 bash "$SCRIPT" cleanup --name pi-env-test --volume --ssh-config --yes 2>&1)
rc=$?
assert_rc "$rc" 1 "cleanup volume ls failure"
assert_contains "$out" "sbx volume ls failed; volume removal skipped" "cleanup volume ls failure warning"
assert_not_contains "$out" "no retained volumes found" "cleanup must not claim no volumes when ls fails"
assert_not_contains "$(cat "$log")" "[volume] [rm]" "cleanup must not call volume rm after ls failure"
assert_contains "$(cat "$log")" "[setup] [ssh] [remove]" "cleanup continues ssh removal after volume ls failure"

if [ "$failures" -ne 0 ]; then
  printf '%d test(s) failed\n' "$failures" >&2
  exit 1
fi
echo "all pi-sbx tests passed"
