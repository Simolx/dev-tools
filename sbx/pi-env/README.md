# pi-env — Pi Agent environment kit for Docker Sandboxes

A v3 mixin kit for the official `sbx/pi:latest` workload. It configures Pi for a custom OpenAI-compatible gateway, installs baseline Pi packages (including pstack-claude), bundled skills (including the mattpocock stable set), prompt templates, a statusline, Bun, and the Python/Node/Rust toolchains.

## Usage

```bash
sbx run -d --name pi-demo \
  --kit ./sbx/pi-env \
  --kit-arg pi-env.gatewayHost=gateway.example.com \
  --kit-arg pi-env.gatewayBaseUrl=https://gateway.example.com/v1 \
  --kit-arg pi-env.modelId=example/model-a \
  --kit-arg pi-env.apiKeyEnv=PI_GATEWAY_API_KEY \
  --kit-arg pi-env.contextWindow=1048576 \
  --kit-arg pi-env.maxTokens=393216 \
  --kit-arg pi-env.reasoning=true \
  --kit-arg pi-env.input=text+image \
  --kit-arg pi-env.defaultThinkingLevel=high \
  sbx/pi:latest /path/to/workspace
```

Set the gateway secret on the host before or after creating the sandbox (the sandbox only ever sees a placeholder):

```bash
printf '%s' "$PI_GATEWAY_API_KEY" | \
  sbx secret set-custom --host gateway.example.com --env PI_GATEWAY_API_KEY --value-stdin
```

The helper script `scripts/sbx/pi-sbx.sh` (or `pi-sbx.ps1` on Windows) wraps these steps and supports `--dry-run`.

## Kit arguments

All arguments are non-secret; the API key is never passed as an argument.

| Argument | Default | Notes |
|---|---|---|
| `gatewayHost` | required | Bare hostname used for network allow and credential injection |
| `gatewayPort` | `443` | Gateway port |
| `gatewayBaseUrl` | required | Full base URL, usually `https://<host>/v1` |
| `api` | `openai-completions` | One of `openai-completions`, `openai-responses`, `anthropic-messages`, `google-generative-ai`, `mistral-conversations` |
| `allowInsecureHttp` | `false` | Allow `http://` (requires host `secret.allowPlaintextHTTP`) |
| `providerId` | `gateway` | Pi provider ID; Orca model ID is `providerId/modelId` |
| `modelId` | required | Exact model ID sent to the gateway |
| `defaultModelId` | `""` | Default model (empty uses `modelId`) |
| `apiKeyEnv` | `PI_GATEWAY_API_KEY` | Sandbox env var holding the proxy-managed placeholder; must match `sbx secret set-custom --env` |
| `authHeader` | `auto` | `true`/`false` writes provider `authHeader` |
| `extraModelsJson` | `""` | Single-line JSON array of extra model objects for the same provider |
| `thinkingLevelMapJson` | `""` | Single-line JSON object for the primary model's `thinkingLevelMap` |
| `contextWindow` | `""` (probe → 128000) | Context window override |
| `maxTokens` | `""` (probe → 16384) | Max output tokens override |
| `reasoning` | `auto` | `auto` probes the gateway, else `false` |
| `input` | `text` | `text` or `text+image` |
| `defaultThinkingLevel` | `medium` | Pi default thinking level |
| `compactionReserveTokens` | `""` (25% of context) | Compaction reserve tokens |
| `packageProfile` | `baseline` | `minimal` skips baseline Pi packages, bundled skills/prompts/statusline, and `pi update --extensions` |

## What the install hooks do

1. Root hook: installs `python3`, `python3-dev`, `pkg-config`, `libffi-dev`, `libssl-dev`, `pipx`, `xz-utils`, `build-essential`, `curl`, `unzip`; fixes ownership of `/home/agent/.pi/agent`.
2. Agent hook:
   - `uv==0.14.0` (pipx) + `uv python install 3.15.3`; `ruff==0.17.8` (pipx); `PIP_REQUIRE_VIRTUALENV=true`, `UV_PYTHON=3.15.3`; project environments default to project-local `.venv`.
   - `herdr-core 0.1.23` (official release installer, sha256 verified) in `~/.local/bin/herdr-core` with `hc` symlink; also symlinked into `/usr/local/bin` when passwordless sudo is available. Only `releases.herdr.dev:443` is allowed during install, not at runtime.
   - fnm 1.39.0 + `fnm install 26.15.1` + `fnm default 26.15.1`.
   - rustup 1.100.1 (`--profile minimal`) + `rust-analyzer`, `clippy`, `rustfmt`.
   - npm global tools: `@alibaba-group/open-code-review@1.15.3` (`ocr`), `typescript@7.1.2`, `typescript-language-server@6.1.0`, `pyright@1.1.414`.
   - Copies bundled skills/prompts and the default statusline config into `~/.pi/agent/` (volume-persisted). Bundled skills include the 27 stable mattpocock skills (pinned upstream commit 558baad; `code-review`/`tdd`/`teach` renamed to `matt-code-review`/`matt-tdd`/`matt-teach`; MIT license and attribution in `skills/mattpocock-skills-LICENSE.txt`).
   - Installs Bun `1.5.0` globally via npm for pstack tooling and warms pstack's `commander@14.0.0` cache under `~/.cache/pstack/poteto-mode-tools/`.
   - Writes baseline `models.json`, merges `settings.json`, writes `.pi-env.json` (explicit args take priority; fallbacks are 128000/16384/false/text), and writes `~/.pi/agent/pstack-models.md` mapping pstack model aliases to the configured gateway model.
   - Runs `pi update --extensions` to install the baseline Pi packages (failure is a warning; Pi retries at startup).
3. Startup hook (every boot): runs `refresh-config.mjs`, which probes `<gatewayBaseUrl>/models` (OpenAI-compatible APIs only; best effort) using the runtime credential placeholder and updates `models.json`/`.pi-env.json` and only `compaction.modelOverrides` when metadata is returned. It preserves user `packages` and other `settings.json` values. If the probe fails (missing secret, network blocked, non-OpenAI API), the install-time configuration is left untouched.

Baseline Pi packages (in `settings.json` `packages`): `pi-subagents@0.91.0`, `git:github.com/obra/superpowers@v7.1.0`, `git:github.com/michael-denyer/pstack-claude@v1.0.4`, `@narumitw/pi-plan-mode@0.68.0`, `@juicesharp/rpiv-todo@2.16.0`, `pi-web-access@0.49.0`, `pi-lens@4.9.0`, `pi-memory@0.4.2`, `@erichll/pi-statusline@0.11.1`.

## Statusline

`@erichll/pi-statusline` replaces the Pi TUI footer with model, thinking, context bar, cwd, git branch/changes, session time, tool/token counts, and runtime `avg N tok/s`. The default config uses ASCII icons and pipe separators so it works without a Nerd Font. Configure interactively with `/statusline`; the config lives at `~/.pi/agent/extensions/pi-statusline/config.json` (inside the persistent volume). The statusline is TUI-only and does not appear in Orca chat. Fallback if the package is incompatible: remove it and use Pi's built-in footer or `pi-ccstatusline`.

## Persistence and limitations

- `~/.pi/agent` is a kit volume (`volume@1`, 2g) that survives `sbx rm` and reattaches when a sandbox is recreated with the same name. Other home directories (`~/.local`, `~/.local/share/fnm`, `~/.cargo`, `~/.rustup`) are reinstalled by the hook on every create.
- The kit is not combined with `sbx/pi-sessions` (its symlink setup conflicts with bundled skills/extensions).
- `fnm use` works in non-interactive shells because the persistent env sets `FNM_MULTISHELL_PATH=$FNM_DIR/multishell` (a symlink to the default alias that `fnm use` updates).
- If Pi fails to start under Node 26, the hook falls back to `fnm default 24.24.0` and exposes Node 26 as `node26`.
- `UV_PYTHON=3.15.3` makes uv default to the hook-installed interpreter; `uv python install 3.15.3` is best-effort during install and the `doctor` check reports a missing interpreter.
- `herdr-core` is pinned to 0.1.23 to match the host `hc`. Upgrading Herdr requires bumping `HC_VERSION` in `hooks/install-agent.sh`, the `doctor` check, and the docs, then rebuilding the sandbox.
- `pstack-claude` is pinned to `v1.0.4`, and the vendored mattpocock skills to upstream commit `558baad` (version 1.3.2). `pstack-models.md` is regenerated from the current kit args on each create; a project `.claude/pstack-models.md` overrides it. Bun is reinstalled by the hook, and the pstack commander cache is re-warmed on each create.
- Full documentation: `docs/pi-sbx/README.md`.
