# 全局配置与工具链

本页说明沙箱内全局 `AGENTS.md` 规则、Python/uv、Node/fnm、Rust、环境变量持久化、MCP 与常见开发配置。全局规则由 kit 的 `agent-context@2`（`delivery: inline`）注入，与官方 pi kit 的 `## Pi` 说明合并写入 `/home/agent/.pi/agent/AGENTS.md`（持久卷内）。

- **已验证（历史，2026-12-28，kit 0.1.0）**：`AGENTS.md` 同时含 `## Pi` 与 `## 全局规则（Pi 环境）`；pip 守卫、fnm/Node 26.15.1、Rust 1.100.1、`pi mcp list` 正常。
- **验证状态（kit 0.2.0，2026-12-31）**：macOS sbx 沙箱实机 `doctor` 全 PASS（uv 0.14.0、`uv python find 3.15.3`、herdr-core/hc 0.1.23、`AGENTS.md (Python 依赖与虚拟环境管理)`、`AGENTS.md-uv (uv sync)`、`persistent-env (true 3.15.3)`），沙箱内 uv 工作流与 Poetry 迁移通过；kit 0.3.0 新增的 pstack/mattpocock/Bun/commander/pstack-models 已于 2027-01-01 在 macOS sbx 沙箱实机通过（doctor 全 PASS，含 `pstack-models` 映射与 `mattpocock-skills (27 present)`）；详见 README「验证状态」。
- **修改全局规则**：编辑 `sbx/pi-env/pi-env.yaml` 中 `agent-context@2` 的 `content`，运行 `node --test sbx/pi-env/tests/`，然后重建沙箱（`sbx rm` + 同名创建）或新建沙箱。直接在沙箱内修改 `AGENTS.md` 不会跨重建保留（重建时由 kit 重新生成；项目级 `AGENTS.md` 由项目自行管理）。
- **步骤模板与审批门**：见 `README.md`「步骤模板与审批门」。

## 1. 全局 AGENTS.md 规则摘要

kit 注入的正文（与 `sbx/pi-env/pi-env.yaml` 保持一致）：

```markdown
## 全局规则（Pi 环境）

### Python 依赖与虚拟环境管理

任何项目需要执行 Python 命令、运行 Python 文件或管理 Python 依赖时，遵守以下规则：

- 禁止将依赖包安装到全局/系统 Python 环境：不使用裸 `pip install`、`pip3 install`、`python -m pip install`（不带虚拟环境的调用一律视为全局安装）。
- 禁止用 `pip install --user`、conda 装进 base 环境等方式绕过。
- 项目已有 `pyproject.toml`（uv 或 PEP 621 `[project]` 格式）：安装/同步依赖用 `uv sync`，添加依赖用 `uv add <package>`，运行用 `uv run <command>`（如 `uv run python <script.py>`、`uv run pytest`）；只需空虚拟环境时用 `uv venv`。
- 项目没有 uv 配置：先 `uv init`（非交互），再 `uv add <package>`；只需空虚拟环境时直接 `uv venv`。
- 项目内虚拟环境默认位于项目目录的 `.venv`（uv 默认行为）；长交互调试可用 `source .venv/bin/activate`。
- Poetry 格式（`[tool.poetry]`）项目：优先用 `uvx migrate-to-uv` 转换后执行 `uv sync`；不转换时用 `uv venv && uv pip install -e .`。
- 例外：确需全局可用的命令行工具（如 CLI 工具）用 `pipx install <tool>`，不要裸 `pip install`。
- 本环境事实：系统 `python3` 为 Debian 13 的 3.13；默认 Python 解释器由 uv 管理，`UV_PYTHON=3.15.3`；无 conda/anaconda；多包 monorepo 中各子项目依赖加到各自 `pyproject.toml`，不要互相污染。
- 缺失系统库可用 `sudo apt-get update && sudo apt-get install -y <pkg>`（常见：`libpq-dev`、`libxml2-dev`、`libxslt1-dev`、`libjpeg-dev`、`zlib1g-dev`、`cmake`）；测试服务可用沙箱内 Docker（若镜像提供）或 apt 安装 postgresql-client/redis-tools。

### Node.js / Rust / 其他语言

- Node.js 默认版本管理用 fnm：`fnm install <version>`、`fnm use <version>`、`fnm default <version>`、`fnm list`；项目可用 `.node-version`/`.nvmrc` + `fnm use` 切换；pnpm/yarn 用 `corepack enable` 或 `npm install -g`。
- Rust 工具链已安装（rustc/cargo/rustup、clippy、rustfmt、rust-analyzer）：用 `cargo build/test/clippy/fmt`；其他版本用 `rustup toolchain install <version>`。
- 其他语言（Go、Java、Ruby、PHP、.NET 等）按项目工具链在沙箱内动态安装（apt/DHI、npm、pipx、go install、rustup/cargo、gem、composer、dotnet）；语言服务器放入 PATH 供 pi-lens 发现。
- 被网络策略阻止时，请用户执行 `sbx policy allow network --sandbox <name> <host>`；系统级安装不跨 `sbx rm`，需要长期保留时写入 kit 钩子或 companion mixin。

### 通用约定

- 不打印、复制或提交密钥/令牌；网关密钥由宿主机代理注入，沙箱内只有占位符。
- 大改动先调研并给出方案/计划，再实现；实现后运行相关测试并如实报告结果。
- code review 按可用技能输出严重级别、证据与建议；优先使用 `/review`、`/skill:code-review`、`/skill:open-code-review`、`/skill:security-audit`。
- 提交前检查 `git diff`；不要修改挂载工作区之外的宿主文件。
- 首次在项目内使用 mattpocock 工程技能（如 `matt-code-review`、`matt-tdd`、`triage`、`to-spec`、`to-tickets`、`implement`、`implement-spec`）前，先在项目内运行 `/skill:setup-matt-pocock-skills` 完成该仓库的 issue tracker、triage 标签与 domain 文档配置；不要跳过或跨仓库复用配置。
- 若项目存在 `.remember/remember.md`，会话开始先读取作为上次会话交接。
```

> 说明：实际文件还包含 pi kit 注入的 `Environment Persistence`、`Network access`、`Git Authentication`、`Pi`、`Installing Packages` 等段落；修改规则后请用 `grep -n "^## " /home/agent/.pi/agent/AGENTS.md` 核对。

## 2. Python（uv 默认版本/环境管理）

### 环境事实

- 系统：`/usr/bin/python3` = 3.13（Debian 13，保留，不往其中安装项目依赖）。
- 全局工具：`uv 0.14.0`（`pipx install --force uv==0.14.0` 到 `~/.local/bin/uv`；`install-system.sh` 不再通过 apt 安装 uv）、`ruff 0.17.8`（pipx）。
- 解释器：install hook 执行 `uv python install 3.15.3`；持久化环境变量 `UV_PYTHON=3.15.3` 使 `uv run`/`uv venv`/`uv sync` 默认使用该版本。
- 项目环境：uv 默认在项目内创建 `.venv`（不需要额外配置环境变量）。
- `PIP_REQUIRE_VIRTUALENV=true`：裸 `pip install` 失败（`ERROR: Could not find an activated virtualenv (required)`）；venv 内 pip 或 `uv run` 正常。
- 其他工具：`pyright` 1.1.414 / `pyright-langserver`（npm 全局）、`python3-dev`、`pkg-config`、`libffi-dev`、`libssl-dev`。

### 工作流

**已有 `pyproject.toml`（uv 或 PEP 621 `[project]` 格式）**：

```bash
uv sync                               # 创建/同步项目 .venv
uv add <package>                      # 添加依赖（修改 pyproject.toml/uv.lock）
uv run python script.py               # 运行
uv run pytest                         # 测试
```

**没有 uv 配置的新项目**：

```bash
uv init                               # 非交互生成 pyproject.toml
uv add <package>                      # 添加依赖
uv run python script.py
```

只需要空虚拟环境：`uv venv`（随后 `source .venv/bin/activate` 或 `uv run ...`）。

**Poetry 格式项目（`[tool.poetry]`）**：

```bash
uvx migrate-to-uv                     # 优先：转换为 uv/PEP 621 项目
uv sync
# 不转换时：
uv venv && uv pip install -e .
```

**只读检查**：

```bash
uv --version                          # 期望 uv 0.14.0
uv python find 3.15.3                 # 期望输出 3.15.3 解释器路径
bash -lc 'echo "$UV_PYTHON $PIP_REQUIRE_VIRTUALENV"'   # 期望 3.15.3 true
```

### 常见系统库（按需 apt，沙箱内）

```bash
sudo apt-get update
sudo apt-get install -y libpq-dev libxml2-dev libxslt1-dev libjpeg-dev zlib1g-dev cmake sqlite3
```

- 前置条件：沙箱运行中，且网络策略允许 `deb.debian.org:80`（pi kit 已放行）。
- 预期输出：apt 安装成功，无未满足依赖。
- 作用：安装 Python C 扩展/源码构建所需系统库（`psycopg2`、`lxml`、`Pillow` 等）。
- 影响：写入沙箱根文件系统（不跨 `sbx rm`）。
- 撤销：`sudo apt-get remove --purge <pkg>` 或重建沙箱。
- 审批门：`需人工确认`（写入沙箱根文件系统；若仅验证环境可直接在专用沙箱操作）。

### 测试服务

- 官方镜像预期提供沙箱内 Docker（Docker Hub 已放行），但未实机执行容器测试；如可用：`docker run --rm -d -p 5432:5432 -e POSTGRES_PASSWORD=... postgres`、`docker run --rm -d -p 6379:6379 redis`。若不可用，改用 apt 安装 `postgresql-client`/`redis-tools` 或宿主服务。
- 或 apt 安装 `postgresql-client` / `redis-tools`。

### 可选镜像源

在 `/etc/sandbox-persistent.sh` 或项目配置中设置 `PIP_INDEX_URL` / `UV_INDEX_URL`；使用镜像主机需 `sbx policy allow network --sandbox <name> <mirror-host>`（审批门：`需人工确认`）。不要把镜像源凭据写进仓库。

### pipx / 全局 CLI

- 全局 CLI 工具用 `pipx install <tool>`（`uv`、`ruff` 即此方式）；不要裸 `pip install`。
- `pipx` 安装在 `~/.local`，不跨 `sbx rm`（install hook 每次创建会重装 `uv`/`ruff`/Python/Node/herdr-core；用户自装工具需重建后重装）。

## 3. Node.js（fnm 默认版本管理）

- 默认 Node 26.15.1（fnm 1.39.0 安装于 `~/.local/share/fnm`）；镜像自带 Node 24.24.0 作为回退。
- install hook 持久化：
  - `FNM_DIR=$HOME/.local/share/fnm`
  - `FNM_MULTISHELL_PATH=$FNM_DIR/multishell`（指向默认 alias 的稳定符号链接；`fnm use` 更新它）
  - `PATH` 前置 `$FNM_MULTISHELL_PATH/bin` 与 `$FNM_DIR/aliases/default/bin`
- 使用：

```bash
fnm list
fnm install <version>
fnm use <version>            # 支持 .node-version/.nvmrc；持久化 env 已设置 FNM_MULTISHELL_PATH
fnm default <version>
node --version
```

- 若 Pi 1.12.0 在 Node 26 下异常：install hook 回退 `fnm default 24.24.0`，Node 26 通过 `fnm use 26.15.1` 或 `node26` 暴露；历史实测 Node 26.15.1 下 Pi 1.12.0 正常。
- 全局 npm 工具：`npm install -g <pkg>`（Node 26 的 npm 前缀在 fnm 安装目录；`pi` 本体在 `/usr/local/share/npm-global/bin/pi`，不要覆盖）。
- pnpm/yarn：`corepack enable` 或 `npm install -g`（npm/yarnpkg 已放行）。

## 4. Rust（rustup 1.100.1）

- 工具链：rustc/cargo/rustup 1.100.1、rust-analyzer、clippy、rustfmt；`~/.cargo/bin` 在持久化 PATH 中。
- 常用：`cargo build/test/clippy/fmt`、`rustup toolchain install <version>`、`rustup default <version>`。
- crates.io / index.crates.io / static.crates.io 已被全局策略放行；`libssl-dev`、`pkg-config`、`build-essential` 已装，常见 `*-sys` crate 可链接。
- `cargo install` 的工具在 `~/.cargo/bin`，不跨 `sbx rm`；长期保留写入 kit 钩子或 companion mixin。

## 5. 环境变量持久化与 PATH

- `/etc/sandbox-persistent.sh` 由 install hook 幂等追加 `# pi-env: env` 片段：

```sh
export FNM_DIR="$HOME/.local/share/fnm"
export FNM_MULTISHELL_PATH="$FNM_DIR/multishell"
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$FNM_MULTISHELL_PATH/bin:$FNM_DIR/aliases/default/bin:$PATH"
export PIP_REQUIRE_VIRTUALENV=true
export UV_PYTHON=3.15.3
# install hook 追加当前 apiKeyEnv 的占位符（非真实密钥），例如：
export PI_GATEWAY_API_KEY=<sandbox-placeholder>
```

- `bash`（含 `bash -c`，通过 `BASH_ENV`）与登录 shell 会加载该文件；`sh -c`/dash 不加载（非登录 `sh` 可能使用镜像的 `/usr/bin/node` 24）。实测断言（`doctor`）：`bash -lc 'printf "%s %s" "$PIP_REQUIRE_VIRTUALENV" "$UV_PYTHON"'` 输出 `true 3.15.3`。
- 为什么持久化占位符：经 SSH 启动的 `herdr-core serve` 不继承沙箱初始环境，Herdr/Orca 启动的 Pi 曾因此报 `No API key found for the selected model`。install hook 在 `/etc/sandbox-persistent.sh` 写入 `export <apiKeyEnv>=<placeholder>`（值来自 kit 参数/secret 占位符，绝不写入真实密钥）；实测 `hc exec --on <name> bash -lc 'echo ${#<apiKeyEnv>}'` 返回 23。
- `herdr-core 0.1.23` 安装于 `~/.local/bin/herdr-core`，`hc` 为同目录软链（`ln -sfn herdr-core ~/.local/bin/hc`）；passwordless sudo 可用时同时软链到 `/usr/local/bin/herdr-core` 与 `/usr/local/bin/hc`，保证非登录 SSH 会话也能找到 `hc`。仅 install 阶段放行 `releases.herdr.dev:443`。
- 新增持久变量：`echo 'export VAR=value' | sudo tee -a /etc/sandbox-persistent.sh >/dev/null`（该文件可能为 root 所有，hook 也会在不可写时用 sudo；不要写 shell completion；不要写密钥）。审批门：`需人工确认`。
- 持久化边界：`/etc/sandbox-persistent.sh` 在 `sbx stop/start` 后保留，但 `sbx rm` 后随容器重建；install hook 会重新写入上述片段。`/home/agent/.pi/agent` 卷内容跨 `sbx rm` 保留。

### 5.1 Bun、pstack 与 mattpocock 默认配置

- **Bun**：baseline 下由 install hook 通过 `npm install -g bun@1.5.0` 安装，`bun --version` 期望 `1.5.0`；pstack 脚本（`watch-pr`/`ship-pr` 等）依赖 Bun，`statechart` 可使用 Node 26.15.1 或 Bun。`git`、`gh`、`jq`、`rg` 由基线镜像提供并在 doctor 中检查；`glab`（GitLab tracker）与 `origin` CLI（Origin forge）默认不安装，按需安装前遵循审批门。
- **pstack commander 缓存**：install hook 以与 `plugins/pstack/skills/poteto-mode/scripts/bootstrap.ts` 相同的安装键与布局预热 `commander@14.0.0` 到 `~/.cache/pstack/poteto-mode-tools/<installKey>/ready-*/node_modules/commander`，避免运行时首次联网下载。该缓存位于沙箱根文件系统，不跨 `sbx rm`，重建时由 install hook 重新预热。
- **pstack 模型表**：`write-config.mjs` 在 baseline 下生成并覆盖 `~/.pi/agent/pstack-models.md`，内容包含默认角色表、`pi models: opus=<providerId>/<defaultModelId>, fable=..., sonnet=..., haiku=...`、`default effort: session` 与 `session hook: on`；项目内 `.claude/pstack-models.md` 按 pstack 规则优先覆盖。`minimal` profile 不生成该文件。
- **mattpocock 配置**：稳定 27 个技能随 kit 内置到 `~/.pi/agent/skills/`（三个重命名 `matt-code-review`/`matt-tdd`/`matt-teach`）；每个仓库首次使用前运行 `/skill:setup-matt-pocock-skills` 写入该仓库的 `docs/agents/*` 与 `AGENTS.md`/`CLAUDE.md` 指引，沙箱不预写项目文件。
- **持久化边界**：Bun、`~/.local`、commander 缓存不跨 `sbx rm`；pstack 包位于卷 `~/.pi/agent/git/`，`pstack-models.md` 位于卷 `~/.pi/agent/`（每次重建由 install hook 覆盖）。

## 6. MCP

- pi kit 在创建期注册 `mcp-gateway`（`http://mcp-gateway.docker.internal/mcp`）；实测（2026-12-28）`pi mcp list` 显示 `mcp-gateway: connected, 5 tools (codemode, global)`，工具：`code-mode`、`mcp-add`、`mcp-config-set`、`mcp-exec`、`mcp-find`。
- 配置位于 `/home/agent/.pi/agent/mcp.json`（持久卷）。
- 新增 MCP server：
  - Pi 原生：`pi mcp add <name> --url <url>` / `pi mcp add ...`（按 `pi mcp --help`）；
  - 或宿主 `sbx mcp add ...` 并加载到沙箱（按 `sbx mcp --help`）。
- `defaultTools` 含 `+codemode` 与 `+tool_search`，便于调用 MCP gateway 工具与延迟加载工具。
- Playwright MCP 可选：`npx -y @playwright/mcp@latest`，需放行对应主机并安装 Chromium。

## 7. 其他约定与可选项

- `.remember/remember.md`：若项目存在，会话开始先读取作为上次交接（兼容 Claude Code remember 插件）。
- `PI_SKIP_VERSION_CHECK=1`：可选写入 `/etc/sandbox-persistent.sh`，减少 Pi 对 `pi.dev` 的版本检查（对应 Claude Code 的 `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`）。
- Git/gh：沿用镜像自带的 git/gh 与代理注入的 GitHub 认证；不复制宿主密钥。GitCode CLI 可选安装，不默认。
- 设置项：`defaultProjectTrust: "always"` 保留（沙箱内可接受；不要在不受信仓库的宿主场景照搬）；`enableAnalytics` 保持默认 false；网关慢时可调 `httpIdleTimeoutMs`。
- 语言服务器由 `pi-lens` 自动发现；安装后确保在 PATH 中（`rust-analyzer`、`pyright-langserver`、`typescript-language-server` 已就位）。

## 8. 全局配置相关命令影响表

| 命令（沙箱内或宿主） | 作用 | 影响 | 撤销/清理 | 审批门 |
|---|---|---|---|---|
| `uv sync` / `uv add <pkg>`（项目目录） | 同步/添加 Python 依赖 | 修改 `pyproject.toml`/`uv.lock` 并安装到项目 `.venv`（workspace 内） | `uv remove <pkg>` / git 恢复 / 删除 `.venv` | `Agent 可直接执行`（仅写工作区；改动运行测试即可） |
| `uv init`（项目目录） | 初始化 uv 项目 | 在项目目录创建 `pyproject.toml` 等文件 | 删除生成文件或 git 恢复 | `Agent 可直接执行` |
| `uv venv`（项目目录） | 创建空 `.venv` | 在项目目录创建 `.venv` | 删除 `.venv` | `Agent 可直接执行` |
| `uvx migrate-to-uv`（Poetry 项目） | 转换 Poetry 配置为 uv/PEP 621 | 修改 `pyproject.toml`、生成 `uv.lock` | git 恢复文件 | `Agent 可直接执行`（先确认工作区干净） |
| `pipx install <tool>`（沙箱内） | 安装全局 CLI | 写入 `~/.local`（不跨 `sbx rm`） | `pipx uninstall <tool>` | `需人工确认` |
| `echo 'export VAR=value' | sudo tee -a /etc/sandbox-persistent.sh >/dev/null`（沙箱内） | 增加持久环境变量 | 修改沙箱根文件系统；`sbx rm` 后丢失 | 编辑删除该行或重建沙箱 | `需人工确认` |
| `fnm install/use/default <ver>`（沙箱内） | 管理 Node 版本 | 写入 `~/.local/share/fnm`；`use` 更新 multishell 符号链接 | `fnm uninstall <ver>` / `fnm default 26.15.1` | `需人工确认` |
| `rustup toolchain install <ver>`（沙箱内） | 安装 Rust 工具链 | 写入 `~/.rustup`（不跨 `sbx rm`） | `rustup toolchain uninstall <ver>` | `需人工确认` |
| `sudo apt-get install -y <pkg>`（沙箱内） | 安装系统包 | 写入沙箱根文件系统（不跨 `sbx rm`） | `sudo apt-get remove <pkg>` / 重建 | `需人工确认` |
| `pi mcp add ...`（沙箱内） | 添加 MCP server | 修改 `/home/agent/.pi/agent/mcp.json`（卷内） | `pi mcp remove <server>` 或编辑文件 | `需人工确认` |
| `npm install -g bun@1.5.0`（沙箱内） | 安装 pstack 脚本所需 Bun | 写 npm 全局目录（不跨 `sbx rm`） | 重建沙箱或 `npm uninstall -g bun` | `需人工确认` |
| 查看/编辑 `~/.pi/agent/pstack-models.md`（沙箱内） | 修改 pstack 模型别名映射 | 仅当前沙箱卷内生效；重建时被 kit 覆盖；项目 `.claude/pstack-models.md` 优先 | 恢复 kit 生成的默认内容或重建 | `需人工确认` |
| `/skill:setup-matt-pocock-skills`（项目内） | 配置当前仓库的 issue tracker/triage 标签/domain 文档 | 写入项目 `docs/agents/*` 与 `AGENTS.md`/`CLAUDE.md` | git 恢复项目文件 | `需人工确认`（写入项目文件） |
