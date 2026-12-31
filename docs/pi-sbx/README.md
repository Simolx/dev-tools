# Pi in Docker Sandboxes（pi-env）文档

本目录说明如何用 `sbx run -d --name <name> --kit ./sbx/pi-env ... sbx/pi:latest <workspace>` 创建带完整配置的 Pi Agent 沙箱，并在 macOS / Linux 上通过 **Orca**、**Herdr TUI（`hc`）**、**Herdr App** 调用。沙箱内 Python 虚拟环境统一由 **uv** 管理（不再使用 Poetry）。

- **规格基线**（唯一事实来源）：`docs/superpowers/specs/2026-12-31-pi-sbx-herdr-uv-spec.md`
- **kit 版本**：`0.3.0`（默认新增 `pstack-claude v1.0.4`、`mattpocock/skills` 稳定 27 技能、Bun 1.5.0 与 pstack 模型表；0.2.0 已完成 Poetry → uv 与 `herdr-core 0.1.23`）
- **最近更新**：2026-12-31
- **验证环境**：`sbx` v0.57.0、kit `pi-env` 0.3.0、镜像 `docker.io/sbx/pi:latest`（Pi 1.12.0 / Debian 13）、`hc 0.1.23`、`herdr-app 0.1.21`、`uv 0.14.0`、Python 3.15.3、Orca 1.4.325（macOS）。

## 支持矩阵

| 宿主机 | Orca | Herdr TUI（`hc`） | Herdr App |
|---|---|---|---|
| macOS | 一级支持（**已实测**：2026-12-28 Orca GUI + CLI；2026-12-31 kit 0.2.0 回归未执行：操作者跳过 GUI 步骤，见验证状态） | 一级支持（**已实测**：2026-12-31 沙箱实机完成 machine add/ls、`hc run`/`read`/`send`/`wait`/`exec`；模型回复因网关拒绝当前 secret 返回 401，见验证状态） | 一级支持（**已实测**：2026-12-31 沙箱实机非 `--temp` machine + `herdr-app do space.new` 启动 Pi 并读取；模型回复同 401，见验证状态） |
| Linux | 一级支持（**按文档推导未实测**：Orca 官方支持 Linux） | 一级支持（**按文档推导未实测**） | 一级支持（**按文档推导未实测**） |

- 逐项状态以上表与每篇文档顶部的"已验证 / 未实机验证"标注为准；禁止把未验证项写成已验证。实机未通过的子项（如模型调用 401、Orca 回归未执行）均在验证状态中列出。
- Windows 专属流程不在本版支持矩阵内；保留 `scripts/sbx/pi-sbx.ps1` 与 `setup.md` 中的 Windows 说明，仅同步 uv/herdr 相关事实，未实机验证。

## 验证状态（2026-12-31）

- **kit 0.3.0 增量验证（2027-01-01，macOS sbx 沙箱 `pi-verify-20270101` 实机通过）**：`doctor` 全 PASS（新增 `git`/`gh`/`jq`/`rg`、`bun (1.5.0)`、`package:pstack-claude`、`pstack-settings`/`pstack-skill`、`mattpocock-skills (27 present)`、`commander-cache`、`pstack-models (pi models: opus=gateway/<model-id>)`）；`pi list` 含 `git:github.com/michael-denyer/pstack-claude@v1.0.4` 且保留 `pi-subagents`；`~/.pi/agent/skills` 含 31 个技能目录，`matt-code-review`/`matt-tdd`/`matt-teach` frontmatter 名称正确且无重名；pstack 包含 69 个技能；`watch-pr --help` 与 `ship-pr --help` 可运行；`pi --list-models` 启动无扩展/工具冲突警告；`cleanup --name pi-verify-20270101 --volume --ssh-config --yes` 成功（并实测未注册 Herdr machine 时自动跳过提示），沙箱、卷与 SSH 托管块均已清除。真实模型 `hello` 调用仍受宿主机现有 secret 被网关 401 拒绝的外部阻塞影响，未在本轮重新验证。本轮未执行 Herdr/Orca 回归（默认技能新增不改其协议，按需另行验证）；临时本地 registry、`/tmp` 文件与 buildx mirror 配置已清理并恢复原 `sbx-builder`。
- **已实测（本地，非沙箱）**：`node --test sbx/pi-env/tests/`（36 pass / 0 fail，含 kit 0.3.0 manifest/技能/重命名/pstack-models 测试）；`bash -n`；`bash scripts/sbx/tests/pi-sbx.test.sh`（含 new doctor checks、cleanup 默认 machine 名 `<name>` 等用例）；YAML 解析；verify harness doctor；真实宿主 CLI `cleanup --dry-run`（只读预览）。
- **已实测（Debian 容器冒烟，非 sbx 沙箱）**：`pipx install --force uv==0.14.0` → `uv 0.14.0`；`uv python install/find 3.15.3`；herdr-core 0.1.23 官方安装脚本（sha256 校验）与 `hc` 软链；`uv init` / `uv add six` / `uv run python`（Python 3.15.3）；`uvx migrate-to-uv` + `uv sync`。
- **已实测（macOS sbx 沙箱实机，2026-12-31，专用沙箱 `pi-verify-20261231`）**：
  1. 创建与 hooks：修复 `install-agent.sh` 的 rustup 调用（`sh "$rustup_init" -y ...`，原 `-s --` 导致 rustup-init 报错）后，kit 构建与全部 install hooks 成功（system hook 约 130s，agent hook 约 99s）。
  2. `doctor` 全 PASS（含 `uv (0.14.0)`、`uv python (3.15.3)`、`herdr-core (0.1.23)`、`hc (0.1.23)`、`AGENTS.md (Python 依赖与虚拟环境管理)`、`AGENTS.md-uv (uv sync)`、`persistent-env (true 3.15.3)`）；修复了 doctor 的 `python3-config --prefix` 检查与 AGENTS 标题匹配。
  3. 沙箱内 uv 冒烟通过：`uv 0.14.0 (aarch64-unknown-linux-gnu)`、`uv python find 3.15.3`、`uv init` / `uv add six` / `uv run python`（Python 3.15.3 + six 1.17.0）、Poetry 格式项目 `uvx migrate-to-uv` + `uv sync` 成功。
  4. Herdr TUI 通过（连接与 TUI 层）：`hc machine add pi-verify-20261231.sbx --temp` 成功，`hc 0.1.23` 默认 machine 名为短名 `pi-verify-20261231`（`target` 为 `pi-verify-20261231.sbx`）；`hc machine ls` 为 `connected`；`hc run --on pi-verify-20261231` 返回 `pi-verify-20261231/t1`；`hc read` 看到 Pi TUI、启动帮助、扩展与状态栏（网关默认模型 `<model-id>`）；`hc send` / `hc wait` 触发请求并返回 `status: error`（401）；`hc exec --on pi-verify-20261231 pi --version` 输出 `1.12.0`。
  5. Herdr App 通过（连接与 UI 层）：`--temp` machine 不进入 Herdr App；改为非 `--temp` 的 `hc machine add pi-verify-20261231.sbx` 后，`herdr-app do space.new --name pi-verify-20261231 --machine pi-verify-20261231 --folder /tmp/pi-verify-20261231-ws --argv '["pi"]' --task "Reply with the word hello." --focus false` 返回 space 与终端 `pi-verify-20261231/t2`；`herdr-app ls` 列出该远程 space，`hc read` 显示 Pi 状态栏与任务文本、回复为 `401 Consumer authentication failed.`；`herdr-app do space.close --id ... --confirmed true` 关闭 space。
  6. 占位符环境修复并验证：`herdr-core serve` 启动的远程会话最初没有继承沙箱初始环境中的 `PI_GATEWAY_API_KEY`，Pi 报 `No API key found for the selected model`；install hook 现把当前 `apiKeyEnv` 的占位符（非真实密钥）写入 `/etc/sandbox-persistent.sh`，重建后 `hc exec --on pi-verify-20261231 bash -lc 'printf "%s %s" "${#PI_GATEWAY_API_KEY}" "$UV_PYTHON"'` 输出 `23 3.15.3`，Herdr TUI 状态栏显示网关模型。
  7. **真实模型调用未通过**：`pi -p "Reply with the word hello."` 与网关 `/v1/models` 均返回 `401 Consumer authentication failed.`（`X-Auth-Failure: key_auth:unknown_api_key`）；无 `Authorization` 头时为 `missing_api_key`。`sbx secret ls` 显示该 host 的 `PI_GATEWAY_API_KEY` 存在，但网关拒绝该 secret，疑为宿主机 secret 值过期/失效；kit 的 `models.json`（`apiKey: "$PI_GATEWAY_API_KEY"`）、默认模型与 `doctor` 模型条目均正确。需操作者用隐藏输入更新 secret 后复测，Agent 不读取或改写密钥。
  8. **Orca 回归本轮未执行**：`sbx setup ssh` 初始因宿主 `feature.ssh` 未启用失败（`the sandboxd SSH endpoint is disabled or unavailable`）；批准并启用 `feature.ssh` 后 SSH 连通（`ssh pi-verify-20261231.sbx -- 'echo ok; whoami'` → `ok` / `agent`）。Orca 的 Settings → SSH Add Target 为 GUI-only，操作者选择跳过本轮 Orca GUI，因此 Orca 回归未执行；保留 2026-12-28 历史已验证记录。
  9. 清理演练通过：`cleanup --name pi-verify-20261231 --dry-run` 预览正确；`cleanup --name pi-verify-20261231 --volume --ssh-config --yes` 实际移除沙箱、Herdr machine、保留卷与 `~/.ssh/config` 托管块；清理后 `sbx ls --json` 为 `[]`、`hc machine ls --json` 为 `{"machines":[]}`、`sbx volume ls` 无保留卷、Herdr App 无验证 space。
  10. 宿主变更：`feature.ssh` 目前保持启用（`sbx settings get feature.ssh` 为 enabled；撤销：`sbx settings unset feature.ssh && sbx daemon restart`）；验证用的本地 registry 容器、临时 `/tmp` 文件与 buildx mirror 配置已清理并恢复原 `sbx-builder`（`docker-container` + `network=host`）。
- **按文档推导未实测**：Linux 全部组合（`sbx`、Docker/buildx、Orca、Herdr TUI/App）、Windows、`scripts/sbx/pi-sbx.ps1`（仅静态审查）。

## 架构

```text
宿主机（macOS / Linux）
  ├─ sbx CLI v0.57.0 ── Docker Desktop / Docker Engine
  │    ├─ 构建 kit（内联 build: + hooks/skills/prompts/statusline）
  │    ├─ 网络策略（默认拒绝；kit 放行网关、包管理器、pi.dev；仅 install 阶段放行 releases.herdr.dev:443）
  │    └─ 宿主机 secret store（真实 API key 只在这里）
  │
  ├─ sbx run -d --name <name> --kit ./sbx/pi-env ... sbx/pi:latest <workspace>
  │    └─ 沙箱 <name>
  │         ├─ 官方 pi workload（Pi 1.12.0、Debian 13、Node 24 镜像基础）
  │         ├─ pi-env mixin（0.3.0）
  │         │    ├─ install hook：apt 工具链、uv 0.14.0 + Python 3.15.3、herdr-core 0.1.23 + hc、
  │         │    │                 Bun 1.5.0、pstack-claude 包、mattpocock 27 技能、fnm/Node 26.15.1、Rust 1.100.1、npm 工具、技能/prompt/状态栏、models.json、settings.json、pstack-models.md
  │         │    ├─ startup hook：运行时探测网关 /models 刷新模型元数据
  │         │    ├─ 持久卷 /home/agent/.pi/agent（2g，跨 sbx rm 保留）
  │         │    └─ 全局 AGENTS.md 规则（Python/uv、Node/fnm、Rust、其他语言）
  │         ├─ 沙箱内只有 API key 占位符（代理替换真实值）
  │         └─ SSH 目标：<name>.sbx / 用户 _default_user_
  │
  ├─ Orca（GUI/CLI）── SSH ── 沙箱内 Orca relay/server ── Pi（terminal surface）
  ├─ Herdr TUI（hc）── SSH ── 沙箱内 herdr-core ── Pi
  └─ Herdr App（GUI）── 共用 hc machine 注册表 ── 沙箱内 Pi
```

## 文档索引

| 文档 | 内容 |
|---|---|
| [setup.md](setup.md) | macOS / Linux（及保留的 Windows）宿主机安装、登录、SSH、skills、buildx 前置条件与命令影响表 |
| [models.md](models.md) | 自定义网关、kit 参数、models.json、模型元数据探测、secret、网络放行、401/403 排错 |
| [capabilities.md](capabilities.md) | 基线 Pi 包（含 pstack-claude）/技能（含 mattpocock 27 个）/prompt/状态栏、依赖（Bun 1.5.0）、与 Claude Code/Codex 等对照、默认语言与动态补充 |
| [global-config.md](global-config.md) | 全局 AGENTS.md 规则、Python/uv、Node/fnm、Rust、MCP、环境变量持久化 |
| [orca.md](orca.md) | Orca SSH 目标（GUI 人工步骤）、worktree、模型/effort、会话、状态栏、限制与排错 |
| [herdr.md](herdr.md) | Herdr TUI（`hc`）与 Herdr App 调用路径、宿主机安装、沙箱接入、验证、已知限制、排错与清理 |
| [operations.md](operations.md) | 创建/启停/删除/重建、卷、备份迁移、更新、安全、验证环境清理与命令影响表 |
| [troubleshooting.md](troubleshooting.md) | 构建、网络、密钥、Python/uv、Node/Rust、Herdr、Pi 包、Orca、状态栏故障排查与清理 |
| [ai-agent-runbook.md](ai-agent-runbook.md) | 面向其他 AI Agent 的确定性编排索引（含审批门、Herdr 接入、验证与清理） |

## 步骤模板与审批门（各文档统一使用）

文档中的操作步骤统一采用以下五项模板：

```text
前置条件 → 命令 → 预期输出 → 作用/影响/撤销 → 审批门
```

审批门标记共四类：

| 标记 | 含义 | 执行方式 |
|---|---|---|
| `Agent 可直接执行` | 只读检查、本地测试、dry-run 预览，或仅影响临时目录的命令 | AI Agent 可直接运行 |
| `需人工确认` | 宿主机写操作或会触发外部状态变更的命令（沙箱/网络/secret/GUI 外围） | 先列出确切命令、影响、撤销方式，经操作者批准后执行（非 TTY 需脚本 `--yes`） |
| `需人工 GUI` | 只能在桌面应用界面完成的操作（Orca Add Target、Herdr App Settings/Machines、关闭验证 space 等） | AI Agent 停下，请操作者完成并确认 |
| `需人工输入密钥` | 涉及真实 API key 的操作 | 仅操作者本人隐藏输入（`--value-stdin` 或脚本隐藏提示）；AI Agent 不读取、不打印、不落盘 |

## 快速开始（macOS / Linux）

以下命令中的 `<gateway-host>`、`<name>`、`<workspace>`、`<model-id>`、`<apiKeyEnv>` 为占位符；API key 永远不要写进命令参数、仓库或日志。

```bash
# 1. 宿主机准备（详见 setup.md；写操作先阅读影响与撤销方式）
sbx login                                          # 审批门：需人工确认
sbx setup ssh                                      # 审批门：需人工确认（撤销：sbx setup ssh remove）
sbx skills add cloudflare/security-audit-skill --force  # 审批门：需人工确认

# 2. 设置网关密钥（仅操作者本人；隐藏输入经 stdin，不进入 argv）
#    审批门：需人工输入密钥
read -rs YOUR_KEY && printf '%s' "$YOUR_KEY" | sbx secret set-custom --host <gateway-host> --env <apiKeyEnv> --value-stdin; unset YOUR_KEY
# 或使用脚本隐藏输入：
# bash scripts/sbx/pi-sbx.sh set-secret --gateway-host <gateway-host> --api-key-env <apiKeyEnv>

# 3. 创建沙箱（审批门：需人工确认；可先加 --dry-run 只读预览）
bash scripts/sbx/pi-sbx.sh create \
  --name <name> --workspace /path/to/workspace \
  --gateway-host <gateway-host> --gateway-url https://<gateway-host>/v1 \
  --model-id <model-id> --api-key-env <apiKeyEnv> \
  --kit-arg contextWindow=1048576 --kit-arg maxTokens=393216 \
  --kit-arg reasoning=true --kit-arg input=text+image \
  --kit-arg defaultThinkingLevel=high \
  --yes

# 4. 验证（审批门：Agent 可直接执行）
bash scripts/sbx/pi-sbx.sh doctor --name <name>

# 5. 选择前端调用 Pi：见 orca.md 或 herdr.md
#    Herdr TUI：hc machine add <name>.sbx --temp → hc run --on <name> --bg pi → hc read/send/wait（机器名为 <name>）
#    Herdr App：hc machine add <name>.sbx（非 --temp）或 Settings → Machines，再 herdr-app do space.new --machine <name> --argv '["pi"]'

# 6. 验证结束清理（审批门：先把 --dry-run 结果与确切命令提交批准）
bash scripts/sbx/pi-sbx.sh cleanup --name <name> --dry-run   # Agent 可直接执行
bash scripts/sbx/pi-sbx.sh cleanup --name <name> --yes       # 需人工确认
```

`scripts/sbx/pi-sbx.sh` 子命令：`prepare`、`set-secret`、`create`、`doctor`、`allow-host`、`rm`、`cleanup`；均支持 `--dry-run`。`prepare`/`create`/`rm`/`allow-host`/`cleanup` 在 TTY 下交互确认，非 TTY 需 `--yes`；`cleanup` 可选 `--machine <alias>`、`--volume`、`--ssh-config`。Windows 使用 `scripts/sbx/pi-sbx.ps1`（PowerShell 7.3+；`-DryRun` / `-Yes` / `-FromEnv`；`cleanup` 对应 `-Machine` / `-Volume` / `-SshConfig`）。

### 前置条件提示（macOS Docker Desktop）

若 Docker Desktop 当前 buildx builder 是 `docker` driver，`sbx kit validate` / `sbx run` 会报：

```text
OCI exporter is not supported for the docker driver
```

需要创建并选中 `docker-container` builder（审批门：`需人工确认`；撤销：`docker buildx rm sbx-builder`）：

```bash
docker buildx create --name sbx-builder --driver docker-container
docker buildx use sbx-builder
# 如访问 Docker Hub 需要本地代理，给 sbx 进程设置：
# HTTPS_PROXY=http://127.0.0.1:<proxy-port> HTTP_PROXY=http://127.0.0.1:<proxy-port> ...
# 完成后恢复默认 builder：
docker buildx use desktop-linux
```

详见 `setup.md` 与 `troubleshooting.md`。

## 已验证版本（2026-12-31 更新）

| 组件 | 版本 | 说明 |
|---|---|---|
| `sbx` | v0.57.0 | Docker Sandboxes CLI |
| `pi-env` kit | 0.3.0 | 本仓库 `sbx/pi-env` |
| `docker.io/sbx/pi` | Pi 1.12.0 / Debian 13 / 镜像 Node 24.24.0 | 官方 workload 镜像 |
| Python | 3.15.3（系统 `/usr/bin/python3` 3.13 保留） | 由 **uv** 管理：install hook `uv python install 3.15.3`；`UV_PYTHON=3.15.3` |
| uv | 0.14.0 | pipx 安装到 `~/.local/bin/uv` |
| ruff | 0.17.8 | pipx 安装 |
| herdr-core / `hc` | 0.1.23 | 官方 release 安装脚本（sha256 校验）到 `~/.local/bin/herdr-core`，`hc` 为软链；仅 install 阶段放行 `releases.herdr.dev:443` |
| Node.js | 26.15.1 LTS | 由 **fnm** 1.39.0 管理（镜像 24.24.0 可回退） |
| fnm | 1.39.0 | `~/.local/bin/fnm` |
| Rust | 1.100.1 | rustup + rust-analyzer/clippy/rustfmt |
| TypeScript | 7.1.2 | npm 全局 |
| typescript-language-server | 6.1.0 | npm 全局 |
| pyright | 1.1.414 | npm 全局（含 `pyright-langserver`） |
| `@alibaba-group/open-code-review` (`ocr`) | 1.15.3 | npm 全局 |
| `@erichll/pi-statusline` | 0.11.1 | Pi 包；TUI 底栏 |
| `pi-subagents` | 0.91.0 | Pi 包 |
| pstack-claude | v1.0.4 | Pi git 包（`git:github.com/michael-denyer/pstack-claude@v1.0.4`，完整技能/agents/扩展） |
| mattpocock/skills | 稳定 27 个（上游 1.3.2，提交 `558baad`） | 内置到 `sbx/pi-env/skills/`；3 个重命名为 `matt-code-review`/`matt-tdd`/`matt-teach`；不默认内置 `in-progress`/`misc` |
| Bun | 1.5.0 | npm 全局安装；pstack 脚本运行依赖与 commander 缓存预热 |
| Superpowers (`obra/superpowers`) | v7.1.0 | Pi 包（git） |
| `@narumitw/pi-plan-mode` | 0.68.0 | Pi 包 |
| `@juicesharp/rpiv-todo` | 2.16.0 | Pi 包 |
| `pi-web-access` | 0.49.0 | Pi 包 |
| `pi-lens` | 4.9.0 | Pi 包 |
| `pi-memory` | 0.4.2 | Pi 包 |

版本以 `sbx/pi-env/hooks/config-lib.mjs` 的 `BASELINE_PACKAGES`、`sbx/pi-env/hooks/install-agent.sh` 与 `pi-sbx.sh doctor` 为准；升级时同步修改、测试并重建沙箱。表中 uv / Python / herdr-core / Bun / pstack-claude / mattpocock 技能已在 Debian 容器与 sbx 沙箱实机实测（doctor 全 PASS）；真实模型调用因当前宿主 secret 被网关返回 401 仍需操作者更新 secret 后复测，详见「验证状态」。

## 安全与使用约定

- **密钥红线**：真实 API key 只由操作者本人通过 `sbx secret set-custom --value-stdin`（或脚本隐藏输入）设置；AI Agent 不读取、不打印、不写入仓库、kit 参数、命令行参数、日志或文档。只允许用 `sbx secret ls --host <host> --env-name <env>` 检查存在性。
- **宿主机写操作审批门**：`sbx login/logout`、`sbx setup ssh`、`sbx skills add/rm`、`sbx run/create/rm/stop`、`sbx policy allow/rm`、`sbx volume rm`、`sbx cp`、`docker buildx ...`、`hc machine add/rm/login`、`hc run --on`、`hc send`、`cleanup --yes` 等执行前必须列出确切命令、影响、撤销方式并获批准；Orca Add Target、Herdr App Settings/Machines 为 GUI-only。
- **禁止项**：不使用 `--network "**"`；不挂载宿主 `~/.pi` 或其他 agent 配置目录；不组合 `sbx/pi-sessions` mixin（与本 kit 的卷/技能落盘冲突）；不使用 `--clone`；不修改宿主其他 agent 配置。
- **沙箱内 Python**：统一用 uv（`uv sync` / `uv add` / `uv run` / `uv venv` / `uv init`；Poetry 格式项目先 `uvx migrate-to-uv`）；不得裸 `pip install`；全局 CLI 用 `pipx`；项目环境默认项目内 `.venv`。
- **持久化边界**：`/home/agent/.pi/agent`（卷）跨 `sbx rm` 保留；系统包、`~/.local`（uv/ruff/herdr-core）、fnm、Rust 工具链、`/etc/sandbox-persistent.sh`、Orca 在沙箱内的 worktree 不跨 `sbx rm`（由 install hook 或人工重建）。详见 `operations.md`。
- **文档约定**：所有写操作按"步骤模板"列出前置条件、命令、预期输出、作用/影响/撤销与审批门；无法实机验证的项如实标注"未实测"。
