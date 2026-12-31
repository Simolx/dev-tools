#!/usr/bin/env bash
# Read-only readiness check for the pi-sbx verification harness.
# Prints PASS:/FAIL:/WARN: lines; exits 1 if any check fails.
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)
HELPERS="$ROOT/.claude/skills/verify/helpers"
failures=0
pass() { printf 'PASS: %s\n' "$*"; }
fail() { printf 'FAIL: %s\n' "$*"; failures=$((failures + 1)); }
warn() { printf 'WARN: %s\n' "$*"; }

for rel in \
  scripts/sbx/pi-sbx.sh \
  scripts/sbx/pi-sbx.ps1 \
  sbx/pi-env/pi-env.yaml \
  sbx/pi-env/hooks/config-lib.mjs \
  sbx/pi-env/hooks/probe-models.mjs \
  sbx/pi-env/hooks/write-config.mjs \
  sbx/pi-env/hooks/refresh-config.mjs \
  .claude/skills/verify/helpers/sbx-stub \
  .claude/skills/verify/helpers/hc-stub \
  .claude/skills/verify/helpers/mock-gateway.mjs; do
  if [ -f "$ROOT/$rel" ]; then pass "file:$rel"; else fail "file:$rel missing"; fi
done

for stub in sbx-stub hc-stub; do
  if [ -x "$HELPERS/$stub" ]; then
    pass "executable:$stub"
  else
    fail "executable:$stub is not executable"
  fi
done

bash_version=$(bash --version 2>/dev/null | head -n 1)
if [ -n "$bash_version" ]; then pass "bash ($bash_version)"; else fail "bash not runnable"; fi

if command -v node >/dev/null 2>&1; then
  node_version=$(node --version)
  if node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 20 ? 0 : 1)'; then
    pass "node ($node_version)"
  else
    fail "node ($node_version) is older than 20"
  fi
else
  fail "node not found on PATH"
fi

help_out=$(bash "$ROOT/scripts/sbx/pi-sbx.sh" --help 2>&1)
help_rc=$?
if [ "$help_rc" -eq 0 ] && printf '%s' "$help_out" | grep -qF 'Usage: pi-sbx.sh'; then
  pass "cli:pi-sbx.sh --help"
else
  fail "cli:pi-sbx.sh --help exited $help_rc without usage"
fi

stub_out=$("$HELPERS/sbx-stub" secret ls 2>&1)
stub_rc=$?
if [ "$stub_rc" -eq 0 ] && printf '%s' "$stub_out" | grep -qF 'PLACEHOLDER'; then
  pass "stub:sbx-stub secret ls"
else
  fail "stub:sbx-stub secret ls exited $stub_rc"
fi

hc_out=$("$HELPERS/hc-stub" machine ls --json 2>&1)
hc_rc=$?
if [ "$hc_rc" -eq 0 ] && printf '%s' "$hc_out" | grep -qF '"machines"'; then
  pass "stub:hc-stub machine ls"
else
  fail "stub:hc-stub machine ls exited $hc_rc"
fi

tmp_probe=$(mktemp -d "${TMPDIR:-/tmp}/pi-sbx-verify-doctor-XXXXXX" 2>/dev/null) && {
  pass "scratch-writable:$tmp_probe"
  rmdir "$tmp_probe"
} || fail "scratch root is not writable"

if command -v pwsh >/dev/null 2>&1; then
  pass "pwsh ($(pwsh -NoLogo -Command '$PSVersionTable.PSVersion.ToString()' 2>/dev/null || echo unknown))"
else
  warn "pwsh not installed; features/windows-helper.md is unreachable on this host (static review only)"
fi

if command -v sbx >/dev/null 2>&1; then
  warn "real sbx is on PATH ($(command -v sbx)); default harness uses helpers/sbx-stub via SBX_BIN"
else
  pass "real sbx not on PATH (stub mode only)"
fi

if [ "$failures" -ne 0 ]; then
  printf 'doctor found %d failure(s)\n' "$failures" >&2
  exit 1
fi
printf 'doctor checks passed\n'
