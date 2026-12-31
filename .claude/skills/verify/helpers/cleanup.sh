#!/usr/bin/env bash
# Tear down one verification run: kill the mock gateway started for it and remove scratch.
# Usage: bash .claude/skills/verify/helpers/cleanup.sh RUN_ID
# Evidence under /tmp/pi-sbx-verify/evidence/RUN_ID is never removed.
set -euo pipefail

RUN_ID=${1:?usage: cleanup.sh RUN_ID}
case "$RUN_ID" in
  ''|.|..|*[!A-Za-z0-9._-]*)
    printf 'invalid RUN_ID: %s\n' "$RUN_ID" >&2
    exit 2
    ;;
esac
EVIDENCE_ROOT=${VERIFY_EVIDENCE_ROOT:-/tmp/pi-sbx-verify/evidence}
WORK_ROOT=${VERIFY_WORK_ROOT:-/tmp/pi-sbx-verify/work}
EVIDENCE="$EVIDENCE_ROOT/$RUN_ID"
WORK="$WORK_ROOT/$RUN_ID"

if [ -f "$WORK/mock-gateway.pid" ]; then
  pid=$(cat "$WORK/mock-gateway.pid" 2>/dev/null || true)
  if printf '%s' "$pid" | grep -qE '^[1-9][0-9]*$' && kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true
  fi
  rm -f "$WORK/mock-gateway.pid"
fi

rm -rf "$WORK"
printf 'cleaned scratch: %s (evidence kept: %s)\n' "$WORK" "$EVIDENCE"
