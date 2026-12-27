#!/bin/sh
set -eu

export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.local/share/fnm/aliases/default/bin:$PATH"
export FNM_DIR="$HOME/.local/share/fnm"
export PIP_REQUIRE_VIRTUALENV=true
export POETRY_VIRTUALENVS_IN_PROJECT=true

PERSIST=/etc/sandbox-persistent.sh
if [ ! -f "$PERSIST" ] || ! grep -q '# pi-env: env' "$PERSIST" 2>/dev/null; then
  SNIPPET='# pi-env: env
export FNM_DIR="$HOME/.local/share/fnm"
export FNM_MULTISHELL_PATH="$FNM_DIR/multishell"
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$FNM_MULTISHELL_PATH/bin:$FNM_DIR/aliases/default/bin:$PATH"
export PIP_REQUIRE_VIRTUALENV=true
export POETRY_VIRTUALENVS_IN_PROJECT=true'
  if [ -w "$PERSIST" ] || { [ ! -e "$PERSIST" ] && [ -w "$(dirname "$PERSIST")" ]; }; then
    printf '\n%s\n' "$SNIPPET" >> "$PERSIST"
  else
    printf '\n%s\n' "$SNIPPET" | sudo tee -a "$PERSIST" >/dev/null
  fi
fi

# 1. Python: Poetry manages Python versions and project environments.
if ! command -v poetry >/dev/null 2>&1; then
  pipx install poetry==2.5.3
fi
if ! command -v ruff >/dev/null 2>&1; then
  pipx install ruff==0.17.8
fi
poetry config virtualenvs.in-project true
if ! poetry python install 3.15.3; then
  echo "pi-env: warning: poetry python install 3.15.3 failed; falling back to uv" >&2
  uv python install 3.15.3 || echo "pi-env: warning: uv python install 3.15.3 failed" >&2
fi

# 2. Node.js: fnm manages Node versions; default to latest stable LTS.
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

# 3. Rust: latest stable toolchain plus rust-analyzer, clippy, rustfmt.
if ! command -v rustc >/dev/null 2>&1; then
  rustup_init=$(mktemp)
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs -o "$rustup_init"
  sh "$rustup_init" -s -- -y --profile minimal --default-toolchain 1.100.1
  rm -f "$rustup_init"
fi
export PATH="$HOME/.cargo/bin:$PATH"
rustup component add rust-analyzer clippy rustfmt --toolchain 1.100.1
rustup default 1.100.1
rustc --version | grep -q '^rustc 1\.100\.1' || echo "pi-env: warning: expected rustc 1.100.1" >&2

# 4. Global npm tools and language servers.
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

# 5. Copy bundled skills, prompts, and default statusline config (baseline only).
if [ "${PI_ENV_PACKAGE_PROFILE:-baseline}" != "minimal" ]; then
  mkdir -p "$HOME/.pi/agent/skills" "$HOME/.pi/agent/prompts" "$HOME/.pi/agent/extensions/pi-statusline"
  cp -a /opt/pi-env/skills/. "$HOME/.pi/agent/skills/"
  cp -a /opt/pi-env/prompts/. "$HOME/.pi/agent/prompts/"
  if [ ! -f "$HOME/.pi/agent/extensions/pi-statusline/config.json" ]; then
    cp /opt/pi-env/statusline/config.json "$HOME/.pi/agent/extensions/pi-statusline/config.json"
  fi
fi

# 6. Generate baseline Pi config; the startup hook refreshes metadata from the gateway.
node /opt/pi-env/hooks/write-config.mjs
if [ "${PI_ENV_PACKAGE_PROFILE:-baseline}" != "minimal" ]; then
  pi update --extensions || echo "pi-env: warning: pi update --extensions failed; Pi will retry at startup" >&2
fi
