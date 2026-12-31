#!/usr/bin/env bash
# Host-side helper for the pi-env Docker Sandboxes kit.
# Compatible with bash 3.2 (macOS default) and newer.
set -uo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
KIT_DIR="$REPO_ROOT/sbx/pi-env"
SBX_BIN=${SBX_BIN:-sbx}
HC_BIN=${HC_BIN:-hc}
DRY_RUN=0
YES=0

die() {
  printf 'pi-sbx: %s\n' "$*" >&2
  exit 1
}

note() {
  printf '# %s\n' "$*"
}

print_cmd() {
  local line="+" a
  for a in "$@"; do
    line="$line $(printf '%q' "$a")"
  done
  printf '%s\n' "$line"
}

run_cmd() {
  print_cmd "$@"
  if [ "$DRY_RUN" = "1" ]; then
    return 0
  fi
  "$@"
}

confirm_or_die() {
  local prompt=$1 answer
  if [ "$YES" = "1" ]; then
    return 0
  fi
  if [ -t 0 ]; then
    printf '%s [y/N] ' "$prompt" >&2
    IFS= read -r answer || true
    case "$answer" in
      y|Y|yes|YES) return 0 ;;
      *) die "cancelled" ;;
    esac
  fi
  die "confirmation required; re-run with --yes"
}

need_value() {
  if [ "$2" -lt 2 ]; then
    die "$1 requires a value"
  fi
}

validate_no_newline() {
  local name=$1 value=$2
  case "$value" in
    *$'\n'*|*$'\r'*) die "$name must not contain newlines" ;;
  esac
}

usage() {
  cat <<'EOF'
Usage: pi-sbx.sh <command> [options]

Commands:
  prepare [--install] [--skip-skills] [--gateway-host HOST] [--api-key-env ENV] [--dry-run] [--yes]
  set-secret --gateway-host HOST [--api-key-env ENV] [--sandbox NAME] [--from-env VAR] [--dry-run]
  create --name NAME --workspace PATH --gateway-host HOST --gateway-url URL --model-id ID
         [--gateway-port 443] [--api openai-completions] [--api-key-env PI_GATEWAY_API_KEY]
         [--provider-id gateway] [--kit-arg KEY=VALUE]... [--dry-run] [--yes]
  doctor --name NAME [--dry-run]
  allow-host --name NAME HOST [--dry-run] [--yes]
  rm --name NAME [--dry-run] [--yes]
  cleanup --name NAME [--machine MACHINE] [--volume] [--ssh-config] [--dry-run] [--yes]  (default machine: NAME)

Environment:
  SBX_BIN   path to the sbx executable (default: sbx)
  HC_BIN    path to the hc (herdr-core) executable (default: hc)
EOF
}

cmd_prepare() {
  local install=0 skip_skills=0 gateway_host="" api_key_env="PI_GATEWAY_API_KEY"
  while [ $# -gt 0 ]; do
    case "$1" in
      --install) install=1; shift ;;
      --skip-skills) skip_skills=1; shift ;;
      --gateway-host) need_value "$1" "$#"; gateway_host=$2; shift 2 ;;
      --gateway-host=*) gateway_host=${1#*=}; shift ;;
      --api-key-env) need_value "$1" "$#"; api_key_env=$2; shift 2 ;;
      --api-key-env=*) api_key_env=${1#*=}; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      --yes) YES=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "prepare: unknown argument: $1" ;;
    esac
  done
  validate_no_newline "--gateway-host" "$gateway_host"
  validate_no_newline "--api-key-env" "$api_key_env"

  if ! command -v "$SBX_BIN" >/dev/null 2>&1; then
    case "$(uname -s)" in
      Darwin)
        if [ "$install" = "1" ]; then
          run_cmd brew trust docker/tap || die "brew trust docker/tap failed"
          run_cmd brew install docker/tap/sbx || die "brew install docker/tap/sbx failed"
        else
          printf 'pi-sbx: sbx is not installed. Install it with:\n  brew trust docker/tap\n  brew install docker/tap/sbx\n' >&2
          exit 1
        fi
        ;;
      Linux)
        if [ "$install" = "1" ]; then
          run_cmd sh -c 'curl -fsSL https://get.docker.com | SBX=1 sh' || die "sbx install failed"
        else
          printf 'pi-sbx: sbx is not installed. Install Docker Engine with the sbx component:\n  curl -fsSL https://get.docker.com | SBX=1 sh\n' >&2
          exit 1
        fi
        ;;
      MINGW*|MSYS*|CYGWIN*)
        if [ "$install" = "1" ]; then
          run_cmd winget.exe install -h Docker.sbx || die "winget install failed"
        else
          printf 'pi-sbx: sbx is not installed. Install it in PowerShell with:\n  winget install -h Docker.sbx\n' >&2
          exit 1
        fi
        ;;
      *)
        die "unsupported host OS; install sbx manually"
        ;;
    esac
  fi

  if [ "$DRY_RUN" = "1" ]; then
    print_cmd "$SBX_BIN" ls --json
    print_cmd "$SBX_BIN" setup ssh
    if [ "$skip_skills" = "0" ]; then
      print_cmd "$SBX_BIN" skills add cloudflare/security-audit-skill --force
    fi
    if [ -n "$gateway_host" ]; then
      print_cmd "$SBX_BIN" secret ls --host "$gateway_host" --env-name "$api_key_env"
      note "if the secret is missing, set it with: pi-sbx.sh set-secret --gateway-host $gateway_host --api-key-env $api_key_env"
    fi
    note "setup ssh updates ~/.ssh/config (undo: sbx setup ssh remove)"
    exit 0
  fi

  confirm_or_die "Run host setup (sbx setup ssh, shared skills)?"

  if ! "$SBX_BIN" ls --json >/dev/null 2>&1; then
    die "sbx is not ready or not signed in; run: sbx login"
  fi

  run_cmd "$SBX_BIN" setup ssh || die "sbx setup ssh failed"

  if [ "$skip_skills" = "0" ]; then
    if ! "$SBX_BIN" skills add cloudflare/security-audit-skill --force; then
      printf 'pi-sbx: warning: sbx skills add failed; continue without the shared security-audit skill\n' >&2
    fi
  fi

  if [ -n "$gateway_host" ]; then
    local sec_out sec_rc=0
    sec_out=$("$SBX_BIN" secret ls --host "$gateway_host" --env-name "$api_key_env" 2>/dev/null) || sec_rc=$?
    if [ "$sec_rc" -ne 0 ] || [ -z "$sec_out" ] || printf '%s' "$sec_out" | grep -qiE 'no (custom )?secrets'; then
      if [ -t 0 ]; then
        local secret
        printf 'API key for %s (%s): ' "$gateway_host" "$api_key_env" >&2
        IFS= read -rs secret || true
        printf '\n' >&2
        if [ -z "$secret" ]; then
          die "empty secret; not stored"
        fi
        print_cmd "$SBX_BIN" secret set-custom --host "$gateway_host" --env "$api_key_env" --value-stdin
        if ! printf '%s' "$secret" | "$SBX_BIN" secret set-custom --host "$gateway_host" --env "$api_key_env" --value-stdin; then
          die "sbx secret set-custom failed"
        fi
        printf 'pi-sbx: stored secret for %s (%s)\n' "$gateway_host" "$api_key_env"
      else
        printf 'pi-sbx: no secret for %s (%s). Run:\n  pi-sbx.sh set-secret --gateway-host %s --api-key-env %s\n' \
          "$gateway_host" "$api_key_env" "$gateway_host" "$api_key_env" >&2
      fi
    fi
  fi
}

cmd_set_secret() {
  local gateway_host="" api_key_env="PI_GATEWAY_API_KEY" sandbox="" from_env=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --gateway-host) need_value "$1" "$#"; gateway_host=$2; shift 2 ;;
      --gateway-host=*) gateway_host=${1#*=}; shift ;;
      --api-key-env) need_value "$1" "$#"; api_key_env=$2; shift 2 ;;
      --api-key-env=*) api_key_env=${1#*=}; shift ;;
      --sandbox) need_value "$1" "$#"; sandbox=$2; shift 2 ;;
      --sandbox=*) sandbox=${1#*=}; shift ;;
      --from-env) need_value "$1" "$#"; from_env=$2; shift 2 ;;
      --from-env=*) from_env=${1#*=}; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "set-secret: unknown argument: $1" ;;
    esac
  done
  [ -n "$gateway_host" ] || die "set-secret: --gateway-host is required"
  [ -n "$api_key_env" ] || die "set-secret: --api-key-env must not be empty"
  validate_no_newline "--gateway-host" "$gateway_host"
  validate_no_newline "--api-key-env" "$api_key_env"
  validate_no_newline "--sandbox" "$sandbox"

  local -a cmd
  cmd=("$SBX_BIN" secret set-custom --host "$gateway_host" --env "$api_key_env" --value-stdin)
  if [ -n "$sandbox" ]; then
    cmd[${#cmd[@]}]=--sandbox
    cmd[${#cmd[@]}]=$sandbox
  fi

  if [ "$DRY_RUN" = "1" ]; then
    print_cmd "${cmd[@]}"
    note "stores the key in the host secret store; the sandbox only receives a placeholder"
    note "undo: sbx secret ls --host $gateway_host --env-name $api_key_env, then sbx secret rm --placeholder <PLACEHOLDER>"
    exit 0
  fi

  local secret=""
  if [ -n "$from_env" ]; then
    secret="${!from_env:-}"
    if [ -z "$secret" ]; then
      die "environment variable $from_env is empty or not set"
    fi
  elif [ ! -t 0 ]; then
    IFS= read -r secret || true
    secret=${secret%$'\r'}
    if [ -z "$secret" ]; then
      die "empty secret on stdin; not stored"
    fi
  else
    printf 'API key for %s (%s): ' "$gateway_host" "$api_key_env" >&2
    IFS= read -rs secret || true
    printf '\n' >&2
    if [ -z "$secret" ]; then
      die "empty secret; not stored"
    fi
  fi

  print_cmd "${cmd[@]}"
  if ! printf '%s' "$secret" | "${cmd[@]}"; then
    die "sbx secret set-custom failed"
  fi
  printf 'pi-sbx: stored secret for %s (%s)\n' "$gateway_host" "$api_key_env"
}

cmd_create() {
  local name="" workspace="" gateway_host="" gateway_url="" model_id=""
  local gateway_port="443" api="openai-completions" api_key_env="PI_GATEWAY_API_KEY" provider_id="gateway"
  local extra_n=0
  local -a extra_keys extra_vals
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) need_value "$1" "$#"; name=$2; shift 2 ;;
      --name=*) name=${1#*=}; shift ;;
      --workspace) need_value "$1" "$#"; workspace=$2; shift 2 ;;
      --workspace=*) workspace=${1#*=}; shift ;;
      --gateway-host) need_value "$1" "$#"; gateway_host=$2; shift 2 ;;
      --gateway-host=*) gateway_host=${1#*=}; shift ;;
      --gateway-url) need_value "$1" "$#"; gateway_url=$2; shift 2 ;;
      --gateway-url=*) gateway_url=${1#*=}; shift ;;
      --model-id) need_value "$1" "$#"; model_id=$2; shift 2 ;;
      --model-id=*) model_id=${1#*=}; shift ;;
      --gateway-port) need_value "$1" "$#"; gateway_port=$2; shift 2 ;;
      --gateway-port=*) gateway_port=${1#*=}; shift ;;
      --api) need_value "$1" "$#"; api=$2; shift 2 ;;
      --api=*) api=${1#*=}; shift ;;
      --api-key-env) need_value "$1" "$#"; api_key_env=$2; shift 2 ;;
      --api-key-env=*) api_key_env=${1#*=}; shift ;;
      --provider-id) need_value "$1" "$#"; provider_id=$2; shift 2 ;;
      --provider-id=*) provider_id=${1#*=}; shift ;;
      --kit-arg)
        need_value "$1" "$#"
        local kv=$2 key val
        case "$kv" in
          *=*) ;;
          *) die "create: --kit-arg must be KEY=VALUE: $kv" ;;
        esac
        key=${kv%%=*}
        val=${kv#*=}
        case "$key" in
          pi-env.*) key=${key#pi-env.} ;;
        esac
        case "$key" in
          gatewayHost) gateway_host=$val ;;
          gatewayPort) gateway_port=$val ;;
          gatewayBaseUrl) gateway_url=$val ;;
          api) api=$val ;;
          providerId) provider_id=$val ;;
          modelId) model_id=$val ;;
          apiKeyEnv) api_key_env=$val ;;
          *)
            local i=0 found=0
            while [ $i -lt $extra_n ]; do
              if [ "${extra_keys[$i]}" = "$key" ]; then
                extra_vals[$i]=$val
                found=1
                break
              fi
              i=$((i + 1))
            done
            if [ "$found" = "0" ]; then
              extra_keys[$extra_n]=$key
              extra_vals[$extra_n]=$val
              extra_n=$((extra_n + 1))
            fi
            ;;
        esac
        shift 2
        ;;
      --kit-arg=*)
        local kv=${1#*=} key val
        case "$kv" in
          *=*) ;;
          *) die "create: --kit-arg must be KEY=VALUE: $kv" ;;
        esac
        key=${kv%%=*}
        val=${kv#*=}
        case "$key" in
          pi-env.*) key=${key#pi-env.} ;;
        esac
        case "$key" in
          gatewayHost) gateway_host=$val ;;
          gatewayPort) gateway_port=$val ;;
          gatewayBaseUrl) gateway_url=$val ;;
          api) api=$val ;;
          providerId) provider_id=$val ;;
          modelId) model_id=$val ;;
          apiKeyEnv) api_key_env=$val ;;
          *)
            local i=0 found=0
            while [ $i -lt $extra_n ]; do
              if [ "${extra_keys[$i]}" = "$key" ]; then
                extra_vals[$i]=$val
                found=1
                break
              fi
              i=$((i + 1))
            done
            if [ "$found" = "0" ]; then
              extra_keys[$extra_n]=$key
              extra_vals[$extra_n]=$val
              extra_n=$((extra_n + 1))
            fi
            ;;
        esac
        shift
        ;;
      --dry-run) DRY_RUN=1; shift ;;
      --yes) YES=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "create: unknown argument: $1" ;;
    esac
  done

  [ -n "$name" ] || die "create: --name is required"
  [ -n "$workspace" ] || die "create: --workspace is required"
  [ -n "$gateway_host" ] || die "create: --gateway-host is required"
  [ -n "$gateway_url" ] || die "create: --gateway-url is required"
  [ -n "$model_id" ] || die "create: --model-id is required"
  [ -d "$workspace" ] || die "create: workspace directory does not exist: $workspace"
  [ -d "$KIT_DIR" ] || die "create: kit directory does not exist: $KIT_DIR"
  validate_no_newline "--name" "$name"
  validate_no_newline "--gateway-host" "$gateway_host"
  validate_no_newline "--gateway-url" "$gateway_url"
  validate_no_newline "--model-id" "$model_id"
  validate_no_newline "--api-key-env" "$api_key_env"
  validate_no_newline "--provider-id" "$provider_id"

  local workspace_abs
  workspace_abs=$(cd "$workspace" && pwd) || die "create: cannot resolve workspace: $workspace"

  local -a cmd
  cmd=("$SBX_BIN" run -d --name "$name" --kit "$KIT_DIR")
  local k v
  k=gatewayHost; v=$gateway_host
  cmd[${#cmd[@]}]=--kit-arg; cmd[${#cmd[@]}]="pi-env.$k=$v"
  k=gatewayPort; v=$gateway_port
  cmd[${#cmd[@]}]=--kit-arg; cmd[${#cmd[@]}]="pi-env.$k=$v"
  k=gatewayBaseUrl; v=$gateway_url
  cmd[${#cmd[@]}]=--kit-arg; cmd[${#cmd[@]}]="pi-env.$k=$v"
  k=api; v=$api
  cmd[${#cmd[@]}]=--kit-arg; cmd[${#cmd[@]}]="pi-env.$k=$v"
  k=providerId; v=$provider_id
  cmd[${#cmd[@]}]=--kit-arg; cmd[${#cmd[@]}]="pi-env.$k=$v"
  k=modelId; v=$model_id
  cmd[${#cmd[@]}]=--kit-arg; cmd[${#cmd[@]}]="pi-env.$k=$v"
  k=apiKeyEnv; v=$api_key_env
  cmd[${#cmd[@]}]=--kit-arg; cmd[${#cmd[@]}]="pi-env.$k=$v"
  local i=0
  while [ $i -lt $extra_n ]; do
    cmd[${#cmd[@]}]=--kit-arg
    cmd[${#cmd[@]}]="pi-env.${extra_keys[$i]}=${extra_vals[$i]}"
    i=$((i + 1))
  done
  cmd[${#cmd[@]}]=sbx/pi:latest
  cmd[${#cmd[@]}]=$workspace_abs

  if [ "$DRY_RUN" = "1" ]; then
    print_cmd "$SBX_BIN" secret ls --host "$gateway_host" --env-name "$api_key_env"
    print_cmd "${cmd[@]}"
    note "creates sandbox '$name', builds/uses the pi-env kit cache, mounts $workspace_abs read-write"
    note "creates or reattaches the persistent volume /home/agent/.pi/agent"
    note "undo: pi-sbx.sh rm --name $name --yes (volume is retained; remove it with sbx volume rm)"
    exit 0
  fi

  local sec_out sec_rc=0
  sec_out=$("$SBX_BIN" secret ls --host "$gateway_host" --env-name "$api_key_env" 2>/dev/null) || sec_rc=$?
  if [ "$sec_rc" -ne 0 ] || [ -z "$sec_out" ] || printf '%s' "$sec_out" | grep -qiE 'no (custom )?secrets'; then
    die "no secret found for host $gateway_host env $api_key_env; run: pi-sbx.sh set-secret --gateway-host $gateway_host --api-key-env $api_key_env"
  fi

  confirm_or_die "Create sandbox '$name' from sbx/pi:latest with kit $KIT_DIR?"

  if ! run_cmd "${cmd[@]}"; then
    die "sbx run failed; inspect the output above and retry"
  fi
  printf 'pi-sbx: sandbox %s created.\n' "$name"
  printf 'pi-sbx: Orca SSH target: %s.sbx (user _default_user_; run "sbx setup ssh" once on the host)\n' "$name"
}

doctor_remote_script() {
  local provider=$1 model=$2 api_key_env=$3 models=$4 package_profile=${5:-baseline} default_model=${6:-$2}
  local sq_provider sq_model sq_env sq_models sq_profile sq_default
  sq_provider=$(printf '%s' "$provider" | sed "s/'/'\\\\''/g")
  sq_model=$(printf '%s' "$model" | sed "s/'/'\\\\''/g")
  sq_env=$(printf '%s' "$api_key_env" | sed "s/'/'\\\\''/g")
  sq_models=$(printf '%s' "$models" | sed "s/'/'\\\\''/g")
  sq_profile=$(printf '%s' "$package_profile" | sed "s/'/'\\\\''/g")
  sq_default=$(printf '%s' "$default_model" | sed "s/'/'\\\\''/g")
  cat <<EOF
set -f
PROVIDER='$sq_provider'
MODEL='$sq_model'
API_KEY_ENV='$sq_env'
MODELS='$sq_models'
PACKAGE_PROFILE='$sq_profile'
DEFAULT_MODEL='$sq_default'
pass() { printf 'CHECK|%s|PASS|%s\n' "\$1" "\$2"; }
fail() { printf 'CHECK|%s|FAIL|%s\n' "\$1" "\$2"; }
warn() { printf 'CHECK|%s|WARN|%s\n' "\$1" "\$2"; }
run_out() { "\$@" 2>&1 || true; }
check_nonempty() {
  name=\$1; shift
  if val=\$("\$@" 2>&1) && [ -n "\$val" ]; then pass "\$name" "\$(printf '%s' "\$val" | head -n 1)"; else fail "\$name" "command failed: \$*"; fi
}
check_contains() {
  name=\$1; needle=\$2; shift 2
  val=\$(run_out "\$@")
  if printf '%s' "\$val" | grep -qF -- "\$needle"; then pass "\$name" "\$needle"; else fail "\$name" "missing: \$needle"; fi
}
check_file_contains() {
  name=\$1; file=\$2; needle=\$3
  if [ -f "\$file" ] && grep -qF -- "\$needle" "\$file" 2>/dev/null; then pass "\$name" "\$needle"; else fail "\$name" "missing \$needle in \$file"; fi
}
check_nonempty pi pi --version
nodev=\$(run_out node --version)
if [ "\$nodev" = "v26.15.1" ]; then
  pass node "\$nodev"
elif [ "\$nodev" = "v24.24.0" ] && [ "\$(run_out node26 --version)" = "v26.15.1" ]; then
  pass node "\$nodev (fallback; node26=v26.15.1)"
else
  fail node "expected v26.15.1, got \$nodev"
fi
check_nonempty npm npm --version
check_contains fnm 1.39.0 fnm --version
check_nonempty g++ g++ --version
pyv=\$(run_out python3 --version)
case "\$pyv" in
  *3.13*) pass python3 "\$pyv" ;;
  *) warn python3 "expected system 3.13, got \$pyv" ;;
esac
check_nonempty python3-config python3-config --prefix
check_contains uv 0.14.0 uv --version
check_contains ruff 0.17.8 ruff --version
check_contains "uv python" 3.15.3 uv python find 3.15.3
check_contains herdr-core 0.1.23 herdr-core --version
check_contains hc 0.1.23 hc --version
check_contains rustc 1.100.1 rustc --version
check_nonempty cargo cargo --version
check_nonempty rust-analyzer rust-analyzer --version
check_nonempty clippy cargo clippy --version
check_nonempty rustfmt rustfmt --version
check_nonempty ocr ocr --version
check_nonempty typescript-language-server typescript-language-server --version
check_nonempty pyright pyright --version
if [ "\$PACKAGE_PROFILE" != "minimal" ]; then
  check_nonempty git git --version
  check_nonempty gh gh --version
  check_nonempty jq jq --version
  check_nonempty rg rg --version
  check_contains bun 1.5.0 bun --version
  pilist=\$(run_out pi list)
  for token in pi-subagents superpowers pstack-claude pi-plan-mode rpiv-todo pi-web-access pi-lens pi-memory pi-statusline; do
    if printf '%s' "\$pilist" | grep -qF -- "\$token"; then pass "package:\$token" present; else fail "package:\$token" missing; fi
  done
  check_file_contains pstack-settings /home/agent/.pi/agent/settings.json 'git:github.com/michael-denyer/pstack-claude@v1.0.4'
  check_file_contains pstack-skill /home/agent/.pi/agent/git/github.com/michael-denyer/pstack-claude/plugins/pstack/skills/poteto-mode/SKILL.md 'name: poteto-mode'
  matt_missing=""
  for skill in ask-matt matt-code-review codebase-design diagnosing-bugs domain-modeling grill-with-docs implement implement-spec improve-codebase-architecture pr prototype research retro setup-matt-pocock-skills matt-tdd to-spec to-tickets triage wayfinder wizard grill-me grilling handoff matt-teach to-questionnaire wait-what writing-for-agents; do
    if [ ! -f "/home/agent/.pi/agent/skills/\$skill/SKILL.md" ]; then matt_missing="\$matt_missing \$skill"; fi
  done
  if [ -z "\$matt_missing" ]; then pass mattpocock-skills "27 present"; else fail mattpocock-skills "missing:\$matt_missing"; fi
  commander_cache=\$(run_out sh -lc 'ls "\$HOME"/.cache/pstack/poteto-mode-tools/*/ready-*/node_modules/commander/package.json 2>/dev/null | head -n 1')
  if [ -n "\$commander_cache" ]; then pass commander-cache "\$commander_cache"; else fail commander-cache "missing commander cache"; fi
  check_file_contains pstack-models /home/agent/.pi/agent/pstack-models.md "pi models: opus=\$PROVIDER/\$DEFAULT_MODEL"
fi
check_contains "mcp-gateway" mcp-gateway pi mcp list
modellist=\$(run_out pi --list-models)
for m in \$MODELS; do
  if printf '%s\n' "\$modellist" | awk -v p="\$PROVIDER" -v m="\$m" '\$1==p && \$2==m {f=1} END{exit f?0:1}'; then pass "model:\$m" present; else fail "model:\$m" missing; fi
done
SETTINGS=/home/agent/.pi/agent/settings.json
check_file_contains defaultProjectTrust "\$SETTINGS" '"defaultProjectTrust": "always"'
check_file_contains defaultProvider "\$SETTINGS" "\"defaultProvider\": \"\$PROVIDER\""
check_file_contains defaultModel "\$SETTINGS" "\"defaultModel\": \"\$MODEL\""
check_file_contains modelOverrides "\$SETTINGS" '"modelOverrides"'
check_file_contains reserveTokens "\$SETTINGS" '"reserveTokens"'
check_file_contains AGENTS.md /home/agent/.pi/agent/AGENTS.md 'Python 依赖与虚拟环境管理'
check_file_contains AGENTS.md-uv /home/agent/.pi/agent/AGENTS.md 'uv sync'
if [ "\$PACKAGE_PROFILE" != "minimal" ]; then
  if [ -f /home/agent/.pi/agent/extensions/pi-statusline/config.json ]; then
    pass statusline-config present
  else
    fail statusline-config missing
  fi
fi
envout=\$(run_out bash -lc 'printf "%s %s" "\$PIP_REQUIRE_VIRTUALENV" "\$UV_PYTHON"')
if [ "\$envout" = "true 3.15.3" ]; then pass persistent-env "\$envout"; else fail persistent-env "expected 'true 3.15.3', got '\$envout'"; fi
check_file_contains models.json /home/agent/.pi/agent/models.json "\"\$PROVIDER\""
check_file_contains apiKey /home/agent/.pi/agent/models.json "\\\$\$API_KEY_ENV"
EOF
}

cmd_doctor() {
  local name=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) need_value "$1" "$#"; name=$2; shift 2 ;;
      --name=*) name=${1#*=}; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "doctor: unknown argument: $1" ;;
    esac
  done
  [ -n "$name" ] || die "doctor: --name is required"
  validate_no_newline "--name" "$name"

  if [ "$DRY_RUN" = "1" ]; then
    print_cmd "$SBX_BIN" ls --json
    print_cmd "$SBX_BIN" inspect "$name"
    print_cmd "$SBX_BIN" exec "$name" -- cat /home/agent/.pi/agent/.pi-env.json
    print_cmd "$SBX_BIN" exec "$name" -- sh -lc '<doctor checks>'
    print_cmd "$SBX_BIN" policy check network --sandbox "$name" '<gatewayHost>:<gatewayPort>'
    print_cmd "$SBX_BIN" secret ls --host '<gatewayHost>' --env-name '<apiKeyEnv>'
    print_cmd "$SBX_BIN" volume ls --sandbox "$name"
    exit 0
  fi

  local failures=0
  local env_json
  if ! env_json=$("$SBX_BIN" exec "$name" -- cat /home/agent/.pi/agent/.pi-env.json 2>/dev/null); then
    printf 'FAIL: read /home/agent/.pi/agent/.pi-env.json\n' >&2
    exit 1
  fi

  local provider model default_model gateway_host gateway_port api_key_env package_profile
  provider=$(printf '%s\n' "$env_json" | sed -n 's/^[[:space:]]*"providerId":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
  model=$(printf '%s\n' "$env_json" | sed -n 's/^[[:space:]]*"modelId":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
  default_model=$(printf '%s\n' "$env_json" | sed -n 's/^[[:space:]]*"defaultModelId":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
  gateway_host=$(printf '%s\n' "$env_json" | sed -n 's/^[[:space:]]*"gatewayHost":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
  gateway_port=$(printf '%s\n' "$env_json" | sed -n 's/^[[:space:]]*"gatewayPort":[[:space:]]*\([0-9][0-9]*\).*/\1/p' | head -n 1)
  api_key_env=$(printf '%s\n' "$env_json" | sed -n 's/^[[:space:]]*"apiKeyEnv":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
  package_profile=$(printf '%s\n' "$env_json" | sed -n 's/^[[:space:]]*"packageProfile":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
  [ -n "$gateway_port" ] || gateway_port=443
  [ -n "$package_profile" ] || package_profile=baseline
  [ -n "$default_model" ] || default_model=$model

  local models
  models=$(printf '%s\n' "$env_json" | awk '
    /"models"[[:space:]]*:[[:space:]]*\[/ {
      line = $0
      sub(/^.*"models"[[:space:]]*:[[:space:]]*\[/, "", line)
      while (match(line, /"[^"]+"/)) {
        print substr(line, RSTART + 1, RLENGTH - 2)
        line = substr(line, RSTART + RLENGTH)
      }
      if ($0 ~ /\]/) { in_models = 0 } else { in_models = 1 }
      next
    }
    in_models {
      line = $0
      while (match(line, /"[^"]+"/)) {
        print substr(line, RSTART + 1, RLENGTH - 2)
        line = substr(line, RSTART + RLENGTH)
      }
      if ($0 ~ /^[[:space:]]*\]/) { in_models = 0 }
    }
  ')

  if [ -z "$provider" ] || [ -z "$model" ] || [ -z "$gateway_host" ] || [ -z "$api_key_env" ]; then
    printf 'FAIL: .pi-env.json is missing providerId/modelId/gatewayHost/apiKeyEnv\n' >&2
    exit 1
  fi
  if [ -z "$models" ]; then
    models=$model
  fi

  # Host-side checks.
  local ls_out
  ls_out=$("$SBX_BIN" ls --json 2>&1 || true)
  if printf '%s' "$ls_out" | grep -qF -- "\"$name\""; then
    echo "PASS: sandbox-exists ($name)"
  else
    echo "FAIL: sandbox-exists ($name)"
    failures=$((failures + 1))
  fi

  if "$SBX_BIN" inspect "$name" >/dev/null 2>&1; then
    echo "PASS: inspect ($name)"
  else
    echo "FAIL: inspect ($name)"
    failures=$((failures + 1))
  fi

  local remote tmp checks rc
  remote=$(doctor_remote_script "$provider" "$model" "$api_key_env" "$models" "$package_profile" "$default_model")
  tmp=$(mktemp)
  rc=0
  "$SBX_BIN" exec "$name" -- sh -lc "$remote" > "$tmp" 2>&1 || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "FAIL: exec doctor checks (exit $rc)"
    sed 's/^/  /' "$tmp" >&2
    failures=$((failures + 1))
  else
    checks=0
    local tag cname status detail
    while IFS='|' read -r tag cname status detail; do
      [ "$tag" = "CHECK" ] || continue
      checks=$((checks + 1))
      case "$status" in
        PASS) echo "PASS: $cname ($detail)" ;;
        WARN) echo "WARN: $cname ($detail)" ;;
        FAIL) echo "FAIL: $cname ($detail)"; failures=$((failures + 1)) ;;
        *) echo "FAIL: $cname (unknown status $status)"; failures=$((failures + 1)) ;;
      esac
    done < "$tmp"
    if [ "$checks" -eq 0 ]; then
      echo "FAIL: exec doctor checks (no CHECK lines)"
      failures=$((failures + 1))
    fi
  fi
  rm -f "$tmp"

  local pol_out pol_rc=0 sec_out sec_rc=0 vol_out
  pol_out=$("$SBX_BIN" policy check network --json --sandbox "$name" "$gateway_host:$gateway_port" 2>/dev/null) || pol_rc=$?
  if [ "$pol_rc" -eq 0 ] && printf '%s' "$pol_out" | grep -qE '"allowed"[[:space:]]*:[[:space:]]*true'; then
    echo "PASS: policy-gateway ($gateway_host:$gateway_port)"
  else
    echo "FAIL: policy-gateway ($gateway_host:$gateway_port)"
    failures=$((failures + 1))
  fi

  sec_out=$("$SBX_BIN" secret ls --host "$gateway_host" --env-name "$api_key_env" 2>/dev/null) || sec_rc=$?
  if [ "$sec_rc" -ne 0 ] || [ -z "$sec_out" ] || printf '%s' "$sec_out" | grep -qiE 'no (custom )?secrets'; then
    echo "FAIL: secret ($gateway_host / $api_key_env)"
    failures=$((failures + 1))
  else
    echo "PASS: secret ($gateway_host / $api_key_env)"
  fi

  vol_out=$("$SBX_BIN" volume ls --sandbox "$name" 2>&1 || true)
  if printf '%s' "$vol_out" | grep -qF '/home/agent/.pi/agent'; then
    echo "PASS: volume (/home/agent/.pi/agent)"
  else
    echo "FAIL: volume (/home/agent/.pi/agent)"
    failures=$((failures + 1))
  fi

  if [ "$failures" -ne 0 ]; then
    printf 'pi-sbx: doctor found %d failure(s)\n' "$failures" >&2
    exit 1
  fi
  printf 'pi-sbx: doctor checks passed\n'
}

cmd_allow_host() {
  local name="" host=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) need_value "$1" "$#"; name=$2; shift 2 ;;
      --name=*) name=${1#*=}; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      --yes) YES=1; shift ;;
      -h|--help) usage; exit 0 ;;
      --*) die "allow-host: unknown option: $1" ;;
      *)
        if [ -n "$host" ]; then die "allow-host: unexpected argument: $1"; fi
        host=$1; shift ;;
    esac
  done
  [ -n "$name" ] || die "allow-host: --name is required"
  [ -n "$host" ] || die "allow-host: HOST is required"
  validate_no_newline "--name" "$name"
  validate_no_newline "HOST" "$host"
  if [ "$host" = "*" ] || printf '%s' "$host" | grep -qF '**'; then
    die "allow-host: refusing wildcard host; specify a hostname"
  fi

  if [ "$DRY_RUN" = "1" ]; then
    print_cmd "$SBX_BIN" policy allow network --sandbox "$name" "$host"
    note "adds a sandbox-scoped network allow rule for $host"
    note "undo: sbx policy ls --wide $name; sbx policy rm network --id <RULE_ID> --sandbox $name"
    exit 0
  fi
  confirm_or_die "Allow sandbox '$name' to reach $host?"
  if ! run_cmd "$SBX_BIN" policy allow network --sandbox "$name" "$host"; then
    die "sbx policy allow network failed"
  fi
}

cmd_rm() {
  local name=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) need_value "$1" "$#"; name=$2; shift 2 ;;
      --name=*) name=${1#*=}; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      --yes) YES=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "rm: unknown argument: $1" ;;
    esac
  done
  [ -n "$name" ] || die "rm: --name is required"
  validate_no_newline "--name" "$name"

  if [ "$DRY_RUN" = "1" ]; then
    print_cmd "$SBX_BIN" rm --force "$name"
    note "removes sandbox '$name'; the /home/agent/.pi/agent volume is retained"
    note "list retained volumes: sbx volume ls --sandbox $name"
    exit 0
  fi
  confirm_or_die "Remove sandbox '$name'?"
  if ! run_cmd "$SBX_BIN" rm --force "$name"; then
    die "sbx rm failed"
  fi
  printf 'pi-sbx: sandbox %s removed; the /home/agent/.pi/agent volume is retained.\n' "$name"
  printf 'pi-sbx: list it with: sbx volume ls --sandbox %s\n' "$name"
}

cmd_cleanup() {
  local name="" machine="" remove_volume=0 remove_ssh=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) need_value "$1" "$#"; name=$2; shift 2 ;;
      --name=*) name=${1#*=}; shift ;;
      --machine) need_value "$1" "$#"; machine=$2; shift 2 ;;
      --machine=*) machine=${1#*=}; shift ;;
      --volume) remove_volume=1; shift ;;
      --ssh-config) remove_ssh=1; shift ;;
      --dry-run) DRY_RUN=1; shift ;;
      --yes) YES=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "cleanup: unknown argument: $1" ;;
    esac
  done
  [ -n "$name" ] || die "cleanup: --name is required"
  validate_no_newline "--name" "$name"
  if [ -z "$machine" ]; then
    machine="$name"
  fi
  validate_no_newline "--machine" "$machine"

  if [ "$DRY_RUN" = "1" ]; then
    print_cmd "$SBX_BIN" rm --force "$name"
    print_cmd "$HC_BIN" machine rm "$machine"
    note "removes sandbox '$name' (non-volume files, including sandbox herdr-core) and the Herdr machine registration '$machine'"
    note "the /home/agent/.pi/agent volume is retained unless --volume is given; a missing Herdr machine is skipped with a hint"
    if [ "$remove_volume" = "1" ]; then
      print_cmd "$SBX_BIN" volume ls -q --sandbox "$name"
      print_cmd "$SBX_BIN" volume rm --force '<volume>'
      note "PERMANENTLY deletes the retained /home/agent/.pi/agent volume (sessions, configuration, Pi packages); cannot be undone"
    fi
    if [ "$remove_ssh" = "1" ]; then
      print_cmd "$SBX_BIN" setup ssh remove
      note "removes the ~/.ssh/config managed *.sbx block (undo: sbx setup ssh)"
    fi
    note "still manual (GUI): close the Herdr App validation space(s); remove the Orca SSH target and worktree"
    exit 0
  fi

  local prompt="Remove sandbox '$name' and Herdr machine '$machine'?"
  if [ "$remove_volume" = "1" ]; then
    prompt="Remove sandbox '$name', Herdr machine '$machine', and PERMANENTLY DELETE the /home/agent/.pi/agent volume?"
  fi
  if [ "$remove_ssh" = "1" ]; then
    prompt="$prompt Also remove the sbx SSH config block?"
  fi
  confirm_or_die "$prompt"

  local failures=0
  if ! run_cmd "$SBX_BIN" rm --force "$name"; then
    die "sbx rm failed"
  fi

  if ! command -v "$HC_BIN" >/dev/null 2>&1; then
    note "hc not found; skipping Herdr machine removal (run manually: hc machine rm $machine)"
  else
    local machines ls_rc=0
    machines=$("$HC_BIN" machine ls --json 2>/dev/null) || ls_rc=$?
    if [ "$ls_rc" -ne 0 ]; then
      printf 'pi-sbx: warning: hc machine ls failed; skipping Herdr machine removal (run manually: hc machine rm %s)\n' "$machine" >&2
      failures=$((failures + 1))
    else
      machines=$(printf '%s' "$machines" | tr -d '[:space:]')
      if printf '%s' "$machines" | grep -qF -- "\"name\":\"$machine\""; then
        if ! run_cmd "$HC_BIN" machine rm "$machine"; then
          printf 'pi-sbx: warning: hc machine rm %s failed; remove it manually\n' "$machine" >&2
          failures=$((failures + 1))
        fi
      else
        note "Herdr machine '$machine' is not registered; skipping hc machine rm"
      fi
    fi
  fi

  if [ "$remove_volume" = "1" ]; then
    print_cmd "$SBX_BIN" volume ls -q --sandbox "$name"
    local vols v vol_rc=0
    vols=$("$SBX_BIN" volume ls -q --sandbox "$name" 2>/dev/null) || vol_rc=$?
    if [ "$vol_rc" -ne 0 ]; then
      printf 'pi-sbx: warning: sbx volume ls failed; volume removal skipped\n' >&2
      failures=$((failures + 1))
    elif [ -z "$vols" ]; then
      note "no retained volumes found for sandbox '$name'; skipping volume removal"
    else
      while IFS= read -r v; do
        [ -n "$v" ] || continue
        if ! run_cmd "$SBX_BIN" volume rm --force "$v"; then
          printf 'pi-sbx: warning: sbx volume rm %s failed\n' "$v" >&2
          failures=$((failures + 1))
        fi
      done <<EOF
$vols
EOF
    fi
  fi

  if [ "$remove_ssh" = "1" ]; then
    if ! run_cmd "$SBX_BIN" setup ssh remove; then
      printf 'pi-sbx: warning: sbx setup ssh remove failed\n' >&2
      failures=$((failures + 1))
    fi
  fi

  printf 'pi-sbx: cleanup finished for %s.\n' "$name"
  if [ "$remove_volume" != "1" ]; then
    printf 'pi-sbx: retained volume /home/agent/.pi/agent was kept; remove with: pi-sbx.sh cleanup --name %s --volume --yes\n' "$name"
  fi
  printf 'pi-sbx: still manual (GUI): close the Herdr App validation space(s); remove the Orca SSH target and worktree.\n'
  if [ "$failures" -ne 0 ]; then
    printf 'pi-sbx: cleanup finished with %d warning(s)\n' "$failures" >&2
    exit 1
  fi
}

if [ "${PI_SBX_LIB_ONLY:-0}" = "1" ]; then
  return 0 2>/dev/null || exit 0
fi
if [ $# -eq 0 ]; then
  usage >&2
  exit 1
fi
subcommand=$1
shift
case "$subcommand" in
  prepare) cmd_prepare "$@" ;;
  set-secret) cmd_set_secret "$@" ;;
  create) cmd_create "$@" ;;
  doctor) cmd_doctor "$@" ;;
  allow-host) cmd_allow_host "$@" ;;
  rm) cmd_rm "$@" ;;
  cleanup) cmd_cleanup "$@" ;;
  -h|--help|help) usage ;;
  *) die "unknown command: $subcommand" ;;
esac
