#!/bin/sh
set -eu

export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.local/share/fnm/aliases/default/bin:$PATH"
export FNM_DIR="$HOME/.local/share/fnm"
export PIP_REQUIRE_VIRTUALENV=true
export UV_PYTHON=3.15.3

PERSIST=/etc/sandbox-persistent.sh
if [ ! -f "$PERSIST" ] || ! grep -q '# pi-env: env' "$PERSIST" 2>/dev/null; then
  SNIPPET='# pi-env: env
export FNM_DIR="$HOME/.local/share/fnm"
export FNM_MULTISHELL_PATH="$FNM_DIR/multishell"
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$FNM_MULTISHELL_PATH/bin:$FNM_DIR/aliases/default/bin:$PATH"
export PIP_REQUIRE_VIRTUALENV=true
export UV_PYTHON=3.15.3'
  if [ -w "$PERSIST" ] || { [ ! -e "$PERSIST" ] && [ -w "$(dirname "$PERSIST")" ]; }; then
    printf '\n%s\n' "$SNIPPET" >> "$PERSIST"
  else
    printf '\n%s\n' "$SNIPPET" | sudo tee -a "$PERSIST" >/dev/null
  fi
fi

# Persist the gateway secret placeholder (never the real key) so shells and
# tools started over SSH (Herdr, Orca) also see the configured apiKeyEnv.
API_KEY_ENV_NAME=${PI_ENV_API_KEY_ENV:-}
case "$API_KEY_ENV_NAME" in
  ''|[!A-Z]*|*[!A-Z0-9_]*) API_KEY_ENV_NAME='' ;;
esac
API_KEY_PLACEHOLDER=''
if [ -n "$API_KEY_ENV_NAME" ]; then
  eval "API_KEY_PLACEHOLDER=\${$API_KEY_ENV_NAME:-}"
  case "$API_KEY_PLACEHOLDER" in
    ''|*[!A-Za-z0-9._-]*) API_KEY_PLACEHOLDER='' ;;
  esac
fi
if [ -n "$API_KEY_ENV_NAME" ] && [ -n "$API_KEY_PLACEHOLDER" ] && ! grep -q "^export $API_KEY_ENV_NAME=" "$PERSIST" 2>/dev/null; then
  KEY_EXPORT="export $API_KEY_ENV_NAME=$API_KEY_PLACEHOLDER"
  if [ -w "$PERSIST" ] || { [ ! -e "$PERSIST" ] && [ -w "$(dirname "$PERSIST")" ]; }; then
    printf '%s\n' "$KEY_EXPORT" >> "$PERSIST"
  else
    printf '%s\n' "$KEY_EXPORT" | sudo tee -a "$PERSIST" >/dev/null
  fi
fi

# 1. Python: uv manages Python versions and project environments.
if ! command -v uv >/dev/null 2>&1 || ! uv --version 2>/dev/null | grep -q '^uv 0\.14\.0'; then
  pipx install --force uv==0.14.0
fi
if ! command -v ruff >/dev/null 2>&1; then
  pipx install ruff==0.17.8
fi
uv python install 3.15.3 || echo "pi-env: warning: uv python install 3.15.3 failed" >&2

# 2. Herdr core: fixed version matching the host hc; runtime network does not allow downloads.
mkdir -p "$HOME/.local/bin"
if ! command -v herdr-core >/dev/null 2>&1 || ! herdr-core --version 2>/dev/null | grep -q '^hc 0\.1\.23$'; then
  curl -fsSL --retry 3 https://releases.herdr.dev/core/install.sh | env HC_VERSION=0.1.23 HC_INSTALL_DIR="$HOME/.local/bin" sh
fi
ln -sfn herdr-core "$HOME/.local/bin/hc"
if [ ! -x "$HOME/.local/bin/herdr-core" ]; then
  echo "pi-env: error: herdr-core 0.1.23 was not installed" >&2
  exit 1
fi
if sudo -n true 2>/dev/null; then
  sudo ln -sfn "$HOME/.local/bin/herdr-core" /usr/local/bin/herdr-core
  sudo ln -sfn "$HOME/.local/bin/herdr-core" /usr/local/bin/hc
fi

# 3. Node.js: fnm manages Node versions; default to latest stable LTS.
if ! command -v fnm >/dev/null 2>&1; then
  arch=$(uname -m)
  case "$arch" in
    x86_64|amd64) fnm_asset=fnm-linux.zip ;;
    aarch64|arm64) fnm_asset=fnm-arm64.zip ;;
    *) fnm_asset=fnm-linux.zip ;;
  esac
  tmpdir=$(mktemp -d)
  curl -fsSL --retry 3 "https://github.com/Schniz/fnm/releases/download/v1.39.0/${fnm_asset}" -o "$tmpdir/fnm.zip"
  unzip -q -o "$tmpdir/fnm.zip" -d "$tmpdir/unpacked"
  fnm_bin=$(find "$tmpdir/unpacked" -type f -name fnm | head -n 1)
  if [ -z "$fnm_bin" ]; then
    echo "pi-env: error: fnm binary not found in ${fnm_asset}" >&2
    rm -rf "$tmpdir"
    exit 1
  fi
  mkdir -p "$HOME/.local/bin"
  cp "$fnm_bin" "$HOME/.local/bin/fnm"
  chmod +x "$HOME/.local/bin/fnm"
  rm -rf "$tmpdir"
fi
fnm install 26.15.1
fnm default 26.15.1
ln -sfn "$FNM_DIR/aliases/default" "$FNM_DIR/multishell"
if ! node --version | grep -q '^v26\.15\.1$'; then
  echo "pi-env: error: expected node v26.15.1 after fnm default" >&2
  exit 1
fi
if ! pi --version >/dev/null 2>&1; then
  echo "pi-env: warning: pi failed under Node 26.15.1; falling back to Node 24.24.0" >&2
  fnm install 24.24.0
  fnm default 24.24.0
  ln -sf "$FNM_DIR/node-versions/v26.15.1/installation/bin/node" "$HOME/.local/bin/node26" 2>/dev/null || true
fi

# 4. Rust: latest stable toolchain plus rust-analyzer, clippy, rustfmt.
if ! command -v rustc >/dev/null 2>&1; then
  rustup_init=$(mktemp)
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs -o "$rustup_init"
  sh "$rustup_init" -y --profile minimal --default-toolchain 1.100.1
  rm -f "$rustup_init"
fi
export PATH="$HOME/.cargo/bin:$PATH"
rustup component add rust-analyzer clippy rustfmt --toolchain 1.100.1
rustup default 1.100.1
rustc --version | grep -q '^rustc 1\.100\.1' || echo "pi-env: warning: expected rustc 1.100.1" >&2

# 5. Global npm tools and language servers.
need_npm=0
for bin in ocr tsc typescript-language-server pyright; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    need_npm=1
  fi
done
if [ "$need_npm" = "1" ]; then
  npm install -g --no-audit --no-fund \
    @alibaba-group/open-code-review@1.15.3 \
    typescript@7.1.2 \
    typescript-language-server@6.1.0 \
    pyright@1.1.414
fi

# 5b. Bun for pstack tooling (baseline only; pinned via npm registry).
if [ "${PI_ENV_PACKAGE_PROFILE:-baseline}" != "minimal" ]; then
  if ! command -v bun >/dev/null 2>&1 || ! bun --version 2>/dev/null | grep -q '^1\.5\.0$'; then
    npm install -g --no-audit --no-fund bun@1.5.0
  fi
  bun --version | grep -q '^1\.5\.0$' || { echo "pi-env: error: expected bun 1.5.0" >&2; exit 1; }
fi

# 6. Copy bundled skills, prompts, and default statusline config (baseline only).
if [ "${PI_ENV_PACKAGE_PROFILE:-baseline}" != "minimal" ]; then
  mkdir -p "$HOME/.pi/agent/skills" "$HOME/.pi/agent/prompts" "$HOME/.pi/agent/extensions/pi-statusline"
  cp -a /opt/pi-env/skills/. "$HOME/.pi/agent/skills/"
  cp -a /opt/pi-env/prompts/. "$HOME/.pi/agent/prompts/"
  if [ ! -f "$HOME/.pi/agent/extensions/pi-statusline/config.json" ]; then
    cp /opt/pi-env/statusline/config.json "$HOME/.pi/agent/extensions/pi-statusline/config.json"
  fi
fi

# 7. Generate baseline Pi config; the startup hook refreshes metadata from the gateway.
node /opt/pi-env/hooks/write-config.mjs
if [ "${PI_ENV_PACKAGE_PROFILE:-baseline}" != "minimal" ]; then
  pi update --extensions || echo "pi-env: warning: pi update --extensions failed; Pi will retry at startup" >&2

  # Prewarm pstack's commander dependency in the same cache layout as its bootstrap.ts.
  pstack_scripts=$(find "$HOME/.pi/agent/git" -type f -path '*pstack-claude*/plugins/pstack/skills/poteto-mode/scripts/package.json' 2>/dev/null | head -n 1 || true)
  if [ -n "$pstack_scripts" ]; then
    scripts_dir=$(dirname "$pstack_scripts")
    cache_root="${XDG_CACHE_HOME:-$HOME/.cache}/pstack/poteto-mode-tools"
    install_key=$( (cat "$scripts_dir/package.json"; printf '\0'; cat "$scripts_dir/bun.lock") | sha256sum | cut -d' ' -f1 )
    cache_dir="$cache_root/$install_key"
    mkdir -p "$cache_dir"
    if ! ls "$cache_dir"/ready-*/node_modules/commander/package.json >/dev/null 2>&1; then
      staging=$(mktemp -d "$cache_dir/install-XXXXXX")
      cp "$scripts_dir/package.json" "$scripts_dir/bun.lock" "$staging/"
      if ! (cd "$staging" && bun install --frozen-lockfile --production >/dev/null 2>&1); then
        rm -rf "$staging"
        echo "pi-env: error: failed to prewarm pstack commander cache" >&2
        exit 1
      fi
      ready="$cache_dir/ready-$(basename "$staging" | sed 's/^install-//')"
      mv "$staging" "$ready"
    fi
  else
    echo "pi-env: warning: pstack scripts not found; commander cache not prewarmed" >&2
  fi
fi
