#!/usr/bin/env bash
# Prepare an isolated verification run for the pi-sbx tooling.
# Usage: eval "$(.claude/skills/verify/helpers/preflight.sh [RUN_ID])"
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)
RUN_ID=${1:-verify-$(date +%Y%m%d-%H%M%S)}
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

mkdir -p "$EVIDENCE" "$WORK/workspace" "$WORK/tmp" "$WORK/agent"

printf 'export RUN_ID=%q\n' "$RUN_ID"
printf 'export ROOT=%q\n' "$ROOT"
printf 'export EVIDENCE=%q\n' "$EVIDENCE"
printf 'export WORK=%q\n' "$WORK"
