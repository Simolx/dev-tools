# 全局配置与工具链

本页说明沙箱内全局 `AGENTS.md` 规则、Python/Poetry、Node/fnm、Rust、环境变量持久化、MCP 与常见开发配置。全局规则由 kit 的 `agent-context@2`（`delivery: inline`）注入，与官方 pi kit 的 `## Pi` 说明合并写入 `/home/agent/.pi/agent/AGENTS.md`（持久卷内）。

- 已验证：`AGENTS.md` 同时含 `## Pi`（pi kit）与 `## 全局规则（Pi 环境）`；Poetry/Python 3.15.3、pip 守卫、fnm/Node 26.15.1、Rust 1.100.1、`pi mcp list` 正常。
- 修改全局规则：编辑 `sbx/pi-env/pi-env.yaml` 中 `agent-context@2` 的 `content`，运行 `node --test sbx/pi-env/tests/`，然后重建沙箱（`sbx rm` + 同名创建）或新建沙箱。直接在沙箱内修改 `AGENTS.md` 不会跨重建保留（重建时由 kit 重新生成；项目级 `AGENTS.md` 由项目自行管理）。

## 1. 全局 AGENTS.md 规则摘要

kit 注入的正文（与 `sbx/pi-env/pi-env.yaml` 保持一致）：

```markdown
## 全局规则（Pi 环境）

### Python 依赖管理

任何项目需要执行 Python 命令或运行 Python 文件时，遵守以下规则：

- 禁止将依赖包安装到全局/系统 Python 环境：不使用裸 `pip install`、`pip3 install`、`python -m pip install`（不带虚拟环境的调用一律视为全局安装）。
- 禁止用 `pip install --user`、conda 装进 base 环境等方式绕过。
- 项目已有 `pyproject.toml`（Poetry 或 PEP 621 `[project]` 格式均可）：添加依赖用 `poetry add <package>`；安装已有依赖用 `poetry install`。
- 项目没有 Poetry 配置：先 `poetry init`（非交互），再 `poetry add`。
- 运行 Python 一律走项目虚拟环境：`poetry run python <script.py>`、`poetry run pytest`、`poetry run <command>`；长交互调试可用 `poetry shell`。
- 例外：确需全局可用的命令行工具（如 CLI 工具）用 `pipx install <tool>`，而非全局 pip。
- 本环境事实：系统 `python3` 为 Debian 13 的 3.13；默认 Python 版本/环境管理用 Poetry（`poetry python install <version>`、`poetry env use <version>`、`poetry install`、`poetry run`；项目 `.venv` 位于项目目录）；`uv` 可用（仅作解释器回退/可选）；无 conda/anaconda；多包 monorepo 中各子项目依赖加到各自 `pyproject.toml`，不要互相污染。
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
- 若项目存在 `.remember/remember.md`，会话开始先读取作为上次会话交接。
```

> 说明：实际文件还包含 pi kit 注入的 `Environment Persistence`、`Network access`、`Git Authentication`、`Pi`、`Installing Packages` 等段落；修改规则后请用 `grep -n "^## " /home/agent/.pi/agent/AGENTS.md` 核对。

## 2. Python（Poetry 默认版本/环境管理）

### 环境事实（实测）

- 系统：`/usr/bin/python3` = 3.13.5（Debian 13，保留）。
- Poetry 2.5.3：`pipx install poetry==2.5.3` 装到 `~/.local/bin/poetry`。
- Poetry 管理的 Python：`poetry python install 3.15.3`（下载 Python Standalone Builds；实测成功）；`poetry python list` 含 `3.15.3`。
- `POETRY_VIRTUALENVS_IN_PROJECT=true`（install hook 同时执行 `poetry config virtualenvs.in-project true`）：项目虚拟环境落在项目 `.venv`。
- `PIP_REQUIRE_VIRTUALENV=true`：裸 `pip install` 失败（`ERROR: Could not find an activated virtualenv (required)`）；`poetry run pip` 与 venv 内 pip 正常。
- 工具：`ruff` 0.17.8（pipx）、`uv` 0.14.0（apt）、`pyright` 1.1.414 / `pyright-langserver`（npm 全局）、`python3-dev`、`pkg-config`、`libffi-dev`、`libssl-dev`。

### 新项目工作流

```bash
# 在项目目录（workspace 内）
poetry init --no-interaction          # 如尚无 pyproject.toml
poetry env use 3.15.3                 # 使用 Poetry 管理的 3.15.3，创建 .venv
poetry add <package>                  # 添加依赖（不要用 pip install）
poetry install                        # 安装已有依赖
poetry run python script.py           # 运行
poetry run pytest                     # 测试
```

- 若 `poetry python install 3.15.3` 失败：install hook 回退 `uv python install 3.15.3`；项目可用 `poetry env use "$(uv python find 3.15.3)"`。
- 使用系统 Python 3.13：`poetry env use python3`。
- 只读检查：`poetry env info --path`、`poetry run python -c "import sys; print(sys.version)"`。

### 常见系统库（按需 apt）

```bash
sudo apt-get update
sudo apt-get install -y libpq-dev libxml2-dev libxslt1-dev libjpeg-dev zlib1g-dev cmake sqlite3
```

- 作用：安装 Python C 扩展/源码构建所需系统库（`psycopg2`、`lxml`、`Pillow` 等）。
- 影响：写入沙箱根文件系统（不跨 `sbx rm`）；需要网络策略放行 `deb.debian.org:80`（pi kit 已放行）。
- 撤销：`sudo apt-get remove --purge <pkg>` 或重建沙箱。

### 测试服务

- 官方镜像预期提供沙箱内 Docker（Docker Hub 已放行），但本次验证未实际执行容器测试；如可用：`docker run --rm -d -p 5432:5432 -e POSTGRES_PASSWORD=... postgres`、`docker run --rm -d -p 6379:6379 redis`。若不可用，改用 apt 安装 `postgresql-client`/`redis-tools` 或宿主服务。
- 或 apt 安装 `postgresql-client` / `redis-tools`。

### 可选镜像源

在 `/etc/sandbox-persistent.sh` 或项目配置中设置 `PIP_INDEX_URL` / `UV_INDEX_URL` / Poetry source；使用镜像主机需 `sbx policy allow network --sandbox <name> <mirror-host>`。不要把镜像源凭据写进仓库。

### pipx / 全局 CLI

- 全局 CLI 工具用 `pipx install <tool>`（`poetry`、`ruff` 即此方式）；不要裸 `pip install`。
- `pipx` 安装在 `~/.local`，不跨 `sbx rm`（install hook 每次创建会重装 `poetry`/`ruff`/Python/Node；用户自装工具需重建后重装）。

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

- 若 Pi 1.12.0 在 Node 26 下异常：install hook 回退 `fnm default 24.24.0`，Node 26 通过 `fnm use 26.15.1` 或 `node26` 暴露；实测 Node 26.15.1 下 Pi 1.12.0 正常。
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
export POETRY_VIRTUALENVS_IN_PROJECT=true
```

- `bash`（含 `bash -c`，通过 `BASH_ENV`）与登录 shell 会加载该文件；`sh -c`/dash 不加载（非登录 `sh` 可能使用镜像的 `/usr/bin/node` 24）。实测 `bash -lc 'echo $PIP_REQUIRE_VIRTUALENV $POETRY_VIRTUALENVS_IN_PROJECT'` 输出 `true true`。
- 新增持久变量：`echo 'export VAR=value' | sudo tee -a /etc/sandbox-persistent.sh >/dev/null`（该文件可能为 root 所有，hook 也会在不可写时用 sudo；不要写 shell completion；不要写密钥）。
- 持久化边界：`/etc/sandbox-persistent.sh` 在 `sbx stop/start` 后保留，但 `sbx rm` 后随容器重建；install hook 会重新写入上述片段。`/home/agent/.pi/agent` 卷内容跨 `sbx rm` 保留。

## 6. MCP

- pi kit 在创建期注册 `mcp-gateway`（`http://mcp-gateway.docker.internal/mcp`）；实测 `pi mcp list` 显示 `mcp-gateway: connected, 5 tools (codemode, global)`，工具：`code-mode`、`mcp-add`、`mcp-config-set`、`mcp-exec`、`mcp-find`。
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

| 命令（沙箱内或宿主） | 作用 | 影响 | 撤销/清理 |
|---|---|---|---|
| `echo 'export VAR=value' | sudo tee -a /etc/sandbox-persistent.sh >/dev/null`（沙箱内） | 增加持久环境变量 | 修改沙箱根文件系统；`sbx rm` 后丢失 | 编辑删除该行或重建沙箱 |
| `poetry env use 3.15.3`（项目目录） | 选择项目 Python 3.15.3 | 创建/更新项目 `.venv`（workspace 内） | 删除 `.venv` 或改用其他版本 |
| `poetry add <pkg>` | 添加 Python 依赖 | 修改 `pyproject.toml`/`poetry.lock` 并安装到 `.venv` | `poetry remove <pkg>` / git 恢复 |
| `pipx install <tool>` | 安装全局 CLI | 写入 `~/.local`（不跨 `sbx rm`） | `pipx uninstall <tool>` |
| `fnm install/use/default <ver>` | 管理 Node 版本 | 写入 `~/.local/share/fnm`；`use` 更新 multishell 符号链接 | `fnm uninstall <ver>` / `fnm default 26.15.1` |
| `rustup toolchain install <ver>` | 安装 Rust 工具链 | 写入 `~/.rustup`（不跨 `sbx rm`） | `rustup toolchain uninstall <ver>` |
| `sudo apt-get install -y <pkg>` | 安装系统包 | 写入沙箱根文件系统（不跨 `sbx rm`） | `sudo apt-get remove <pkg>` / 重建 |
| `pi mcp add ...` | 添加 MCP server | 修改 `/home/agent/.pi/agent/mcp.json`（卷内） | `pi mcp remove <server>` 或编辑文件 |
