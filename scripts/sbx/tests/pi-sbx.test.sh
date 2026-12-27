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
    echo "/home/agent/.pi/agent  2g"
    ;;
  rm)
    echo "removed"
    ;;
  setup)
    echo "ssh configured"
    ;;
  skills)
    echo "skills added"
    ;;
esac
STUB
chmod +x "$STUB"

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

if [ "$failures" -ne 0 ]; then
  printf '%d test(s) failed\n' "$failures" >&2
  exit 1
fi
echo "all pi-sbx tests passed"
