# Pi in Docker Sandboxes（pi-env）文档

本目录说明如何用 `sbx run sbx/pi:latest --kit ./sbx/pi-env` 启动带完整配置的 Pi Agent 沙箱，并支持 macOS、Linux、Windows 以及 Orca 会话管理。

- **验证环境**：`sbx` v0.57.0、kit `pi-env` 0.1.0、镜像 `docker.io/sbx/pi:latest`（摘要 `b01c5e40c9562076f10dcad98392ba96f4121d71b0f087640590826cd7e16668`，Pi 1.12.0 / Debian 13）。
- **验证日期**：2026-12-28。
- **实机验证**：macOS 上的沙箱创建、hooks、doctor、模型调用、Poetry/Node/Rust 冒烟、持久化、Orca terminal surface 与状态栏。
- **未实机验证**：Windows 11、Ubuntu 24.04；`scripts/sbx/pi-sbx.ps1` 仅做静态审查（未执行 `pwsh` 动态验证）。这些平台按本文档操作后请以 `doctor` 结果为准。

## 架构

```text
宿主机（macOS / Linux / Windows）
  ├─ sbx CLI v0.57.0 ── Docker Desktop / Docker Engine
  │    ├─ 构建 kit（内联 build: + hooks/skills/prompts/statusline）
  │    ├─ 网络策略（默认拒绝；kit 放行网关、包管理器、pi.dev）
  │    └─ 宿主机 secret store（真实 API key 只在这里）
  │
  ├─ sbx run -d --name <name> --kit ./sbx/pi-env ... sbx/pi:latest <workspace>
  │    └─ 沙箱 <name>
  │         ├─ 官方 pi workload（Pi 1.12.0、Debian 13、Node 24 镜像基础）
  │         ├─ pi-env mixin
  │         │    ├─ install hook：apt 工具链、Poetry/Python 3.15.3、fnm/Node 26.15.1、Rust 1.100.1、npm 工具、技能/prompt/状态栏、models.json、settings.json
  │         │    ├─ startup hook：运行时探测网关 /models 刷新模型元数据
  │         │    ├─ 持久卷 /home/agent/.pi/agent（2g，跨 sbx rm 保留）
  │         │    └─ 全局 AGENTS.md 规则（Python/Poetry、Node/fnm、Rust、其他语言）
  │         ├─ 沙箱内只有 API key 占位符（代理替换真实值）
  │         └─ Orca SSH 目标：<name>.sbx / 用户 _default_user_
  │
  └─ Orca（GUI）── SSH ── 沙箱内 Orca relay/server ── Pi（terminal surface）
```

## 快速开始

以下命令中的 `<gateway-host>`、`<name>`、`<workspace>`、`<model-id>`、`<apiKeyEnv>` 请替换为实际值；API key 永远不要写进命令参数。

### macOS / Linux

```bash
# 1. 宿主机准备（详见 setup.md；写操作先阅读影响与撤销方式）
sbx login
sbx setup ssh
sbx skills add cloudflare/security-audit-skill --force

# 2. 设置网关密钥（隐藏输入，推荐由操作者本人执行）
# 交互式读取不回显，经 stdin 传给 sbx（不要把值放进 argv）：
read -rs YOUR_KEY && printf '%s' "$YOUR_KEY" | sbx secret set-custom --host <gateway-host> --env <apiKeyEnv> --value-stdin; unset YOUR_KEY
# 或使用脚本的隐藏输入（内部 read -rs + --value-stdin）：
# bash scripts/sbx/pi-sbx.sh set-secret --gateway-host <gateway-host> --api-key-env <apiKeyEnv>

# 3. 创建沙箱（参数完整示例见 models.md）
sbx run -d --name <name> \
  --kit ./sbx/pi-env \
  --kit-arg pi-env.gatewayHost=<gateway-host> \
  --kit-arg pi-env.gatewayBaseUrl=https://<gateway-host>/v1 \
  --kit-arg pi-env.modelId=<model-id> \
  --kit-arg pi-env.apiKeyEnv=<apiKeyEnv> \
  sbx/pi:latest /path/to/workspace

# 4. 验证
bash scripts/sbx/pi-sbx.sh doctor --name <name>
```

`scripts/sbx/pi-sbx.sh` 封装了上述步骤（`prepare`、`set-secret`、`create`、`doctor`、`allow-host`、`rm`），所有子命令支持 `--dry-run`。`prepare`/`create`/`rm`/`allow-host` 的宿主机写操作在 TTY 下交互确认，非 TTY 时需 `--yes`；`set-secret` 通过显式命令与隐藏输入/stdin 写入（不读取明文参数）。Windows 使用 `scripts/sbx/pi-sbx.ps1`（需要 PowerShell 7.3+；参数同义：`-DryRun` / `-Yes` / `-FromEnv`）。

### 前置条件提示（macOS Docker Desktop）

实测发现：如果 Docker Desktop 当前 buildx builder 是 `docker` driver，`sbx kit validate`/`sbx run` 会报：

```text
OCI exporter is not supported for the docker driver
```

需要创建一个 `docker-container` buildx builder 并在构建时选中它：

```bash
docker buildx create --name sbx-builder --driver docker-container
docker buildx use sbx-builder
# 如宿主机访问 Docker Hub 需要本地代理，给 sbx 进程设置：
# HTTPS_PROXY=http://127.0.0.1:<proxy-port> HTTP_PROXY=http://127.0.0.1:<proxy-port> ...
# 创建完成后恢复默认 builder：
docker buildx use desktop-linux
```

撤销：`docker buildx rm sbx-builder`。详见 `setup.md` 与 `troubleshooting.md`。

## 文档索引

| 文档 | 内容 |
|---|---|
| [setup.md](setup.md) | macOS / Windows / Linux 宿主机安装、登录、SSH、skills、buildx 前置条件与命令影响表 |
| [models.md](models.md) | 自定义网关、kit 参数、models.json、模型元数据探测、secret、网络放行、401/403 排错 |
| [capabilities.md](capabilities.md) | 基线 Pi 包/技能/prompt/状态栏、与 Claude Code/Codex 等对照、默认语言与动态补充 |
| [global-config.md](global-config.md) | 全局 AGENTS.md 规则、Python/Poetry、Node/fnm、Rust、MCP、环境变量持久化 |
| [orca.md](orca.md) | Orca SSH 目标（GUI 人工步骤）、worktree、模型/effort、会话、状态栏、限制与排错 |
| [operations.md](operations.md) | 创建/启停/删除/重建、卷、备份迁移、更新、安全与命令影响表 |
| [troubleshooting.md](troubleshooting.md) | 构建、网络、密钥、Python/Node/Rust、Pi 包、Orca、状态栏故障排查 |
| [ai-agent-runbook.md](ai-agent-runbook.md) | 面向 AI Agent 的确定性复现手册（含审批门与密钥处理契约） |

## 已验证版本（2026-12-28 查询）

| 组件 | 版本 | 说明 |
|---|---|---|
| `sbx` | v0.57.0 | Docker Sandboxes CLI |
| `pi-env` kit | 0.1.0 | 本仓库 `sbx/pi-env` |
| `docker.io/sbx/pi` | Pi 1.12.0 / Debian 13 / 镜像 Node 24.24.0 | 官方 workload 镜像摘要见上 |
| Python | 3.15.3（最新稳定；系统 `/usr/bin/python3` 3.13.5 保留） | 由 **Poetry** 管理：`poetry python install 3.15.3` + `poetry env use 3.15.3` |
| Poetry | 2.5.3 | pipx 安装到 `~/.local/bin` |
| ruff | 0.17.8 | pipx 安装 |
| uv | 0.14.0 | Debian 13 apt 包，作为 Python 解释器回退 |
| Node.js | 26.15.1 LTS | 由 **fnm** 1.39.0 管理（镜像 24.24.0 可回退） |
| fnm | 1.39.0 | `~/.local/bin/fnm` |
| Rust | 1.100.1 | rustup + rust-analyzer/clippy/rustfmt |
| TypeScript | 7.1.2 | npm 全局 |
| typescript-language-server | 6.1.0 | npm 全局 |
| pyright | 1.1.414 | npm 全局（含 `pyright-langserver`） |
| `@alibaba-group/open-code-review` (`ocr`) | 1.15.3 | npm 全局 |
| `@erichll/pi-statusline` | 0.11.1 | Pi 包；TUI 底栏 |
| `pi-subagents` | 0.91.0 | Pi 包 |
| Superpowers (`obra/superpowers`) | v7.1.0 | Pi 包（git） |
| `@narumitw/pi-plan-mode` | 0.68.0 | Pi 包 |
| `@juicesharp/rpiv-todo` | 2.16.0 | Pi 包 |
| `pi-web-access` | 0.49.0 | Pi 包 |
| `pi-lens` | 4.9.0 | Pi 包 |
| `pi-memory` | 0.4.2 | Pi 包 |

## 安全与使用约定

- **密钥**：真实 API key 只进入宿主机 secret store（`sbx secret set-custom --value-stdin` 或隐藏输入）；沙箱内只有占位符。不要把 key 写入仓库、kit 参数、命令行参数、日志或文档。
- **宿主机写操作先审核**：`sbx setup ssh`、`sbx skills add`、`sbx secret set-custom`、`sbx run/create/rm`、`sbx policy allow`、`sbx volume rm`、`docker buildx ...`、非 `--offline` 的 `sbx kit validate`（会构建并使用缓存，可能创建 `sbx-kit-builder`）等执行前先确认命令、影响与撤销方式；只读命令（`sbx ls`、`sbx inspect`、`sbx policy check`、`sbx --help`、`sbx kit validate --offline`（v0.57.0 对 v3 source kit 可能因无 builder 报错）、`node --test`）可直接执行。
- **禁止项**：不使用 `--network "**"`；不挂载宿主 `~/.pi` 或其他 agent 配置目录；不组合 `sbx/pi-sessions` mixin（与本 kit 的卷/技能落盘冲突）；不使用 `--clone`；不修改宿主其他 agent 配置目录。
- **持久化边界**：`/home/agent/.pi/agent`（卷）跨 `sbx rm` 保留；系统包、`~/.local`、fnm、Rust 工具链、`/etc/sandbox-persistent.sh`、Orca 在沙箱内的 worktree 不跨 `sbx rm`（由 install hook 或人工重建）。详见 `operations.md`。
- **命令影响说明**：各文档中的宿主机写命令均列出“作用 / 影响 / 撤销或清理方式”；执行前请阅读对应表格。
