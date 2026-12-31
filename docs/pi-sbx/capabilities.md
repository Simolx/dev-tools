# 能力基线、插件与技能

本页列出 `pi-env` 默认安装的 Pi 包、技能、prompt、状态栏、工具链与默认语言支持，并说明如何增删包、配置状态栏、扩展其他语言，以及与 Claude Code / Codex / 其他 agent CLI 的能力对照。

- 验证日期：2026-12-28（kit 0.1.0：`pi list`、`pi mcp list`、`pi --list-models`、状态栏 TUI 渲染、8 个 Pi 包加载、4 个 kit 技能与 `security-audit` 共享技能可见）；2026-12-31 kit 0.2.0 沙箱实机 `doctor` 全 PASS（uv 0.14.0、uv python 3.15.3、herdr-core/hc 0.1.23、8 个 Pi 包、mcp-gateway、状态栏配置）。kit 0.3.0 新增 pstack-claude、mattpocock 27 技能、Bun 1.5.0、commander 缓存与 pstack 模型表，已于 2027-01-01 在 macOS sbx 沙箱实机通过 `doctor`、`pi list`、技能与 pstack 脚本冒烟验证（详见 `README.md`「验证状态」）；未实测项不得写成已验证。
- 版本以 `sbx/pi-env/hooks/config-lib.mjs` 的 `BASELINE_PACKAGES`、`install-agent.sh` 与 `pi-sbx.sh doctor` 为准；升级时同步修改、测试并重建沙箱。
- 步骤模板与审批门标记见 `README.md`。

## 1. 基线 Pi 包（`settings.json` 的 `packages`）

| 包 | 版本 | 用途 |
|---|---|---|
| `npm:pi-subagents@0.91.0` | 0.91.0 | 子代理/后台委派/脚本化多代理工作流（并行 review、scout、实现） |
| `git:github.com/michael-denyer/pstack-claude@v1.0.4` | v1.0.4（提交 `eeeed4a`） | pstack 完整官方 Pi 包：约 70 个技能、4 个 agent 与 Pi 扩展，注册 `agent`/`ask_user_question`/`send_message`/`list_agents`/`stop_agent`/`schedule_wakeup` 等工具及 `/loop` 命令；与 `pi-subagents` 的 `subagent*` 工具名不冲突 |
| `git:github.com/obra/superpowers@v7.1.0` | v7.1.0 | 上游 Superpowers（MIT）原生 Pi 包：15 个技能 + `using-superpowers` 引导扩展 |
| `npm:@narumitw/pi-plan-mode@0.68.0` | 0.68.0 | Codex 风格 `/plan` 只读计划模式（需 Pi ≥0.80.6，Pi 1.12.0 满足） |
| `npm:@juicesharp/rpiv-todo@2.16.0` | 2.16.0 | todo 工具与任务面板 |
| `npm:pi-web-access@0.49.0` | 0.49.0 | web 搜索、URL 抓取、GitHub/PDF 提取（搜索服务商主机需按需放行） |
| `npm:pi-lens@4.9.0` | 4.9.0 | LSP/linter/格式化/类型检查实时反馈（需 Node ≥22.19，当前 26.15.1/24.24.0 满足） |
| `npm:pi-memory@0.4.2` | 0.4.2 | 跨会话记忆（`~/.pi/agent/memory/`，随卷持久化；可选 qmd 语义搜索） |
| `npm:@erichll/pi-statusline@0.11.1` | 0.11.1 | Pi 原生底栏扩展：模型、thinking、context bar、cwd、git、速度、session 用量等 |

安装方式：install hook 写 `settings.json` 后执行 `pi update --extensions`（失败只警告，Pi 启动时会重试）；包目录位于持久卷 `~/.pi/agent/{npm,git}`。pstack 扩展还会注入 pstack 路由指令并在 `~/.pi/agent/pstack-models.md` 读取模型别名映射（见 `models.md`）。

## 2. Superpowers 技能（随 `git:github.com/obra/superpowers@v7.1.0`）

brainstorming、writing-plans、executing-plans、test-driven-development、systematic-debugging、verification-before-completion、requesting-code-review、receiving-code-review、using-git-worktrees、dispatching-parallel-agents、subagent-driven-development、finishing-a-development-branch、writing-skills、diagnosing-superpowers、using-superpowers。

## 3. kit 内置技能与 prompt 模板

### 3.1 kit 自有技能

| 技能（`~/.pi/agent/skills/`） | 场景 | 内容 |
|---|---|---|
| `solution-design` | 需求分析与方案设计 | 澄清需求与约束 → 列 2–3 方案与权衡 → 设计文档/ADR → 验证与风险 |
| `code-review` | code review | 获取 diff/PR（`git diff`、`gh pr diff/view`）→ 读上下文与测试 → 检查正确性/安全/兼容/测试 → 输出 `blocker/major/minor/nit`、`file:line` 证据与建议 |
| `open-code-review` | code review | 封装 `ocr review --audience agent` / `ocr delegate preview|review` 流程（改编自其他 agent CLI 与 Claude Code，注明 Apache-2.0 来源） |
| `testing` | 开发与测试 | 测试计划 → 先写失败测试 → 最小实现 → 运行真实测试 → 边界条件 → 如实报告 |

### 3.2 mattpocock 稳定技能集合（27 个，内置）

- 来源 `https://github.com/mattpocock/skills`，固定提交 `558baad362af1352fb24c7998d758ba15ed8d581`（上游版本 1.3.2），采用官方 `.claude-plugin/plugin.json` 的稳定 27 个技能（`engineering` 20 个 + `productivity` 7 个，含 `setup-matt-pocock-skills`）。
- 不默认内置上游的 `in-progress`（9 个 beta）、`misc`（3 个，含 Claude Code 专用 `git-guardrails-claude-code`）与空的 `deprecated`；按需安装命令见第 10 节。
- 为避免重名，内置时将 `code-review`、`tdd`、`teach` 改名为 `matt-code-review`、`matt-tdd`、`matt-teach`，并更新技能内引用；其余 24 个保留原名。pstack 与 kit 自有技能名称保持不变。
- 上游 MIT 许可与来源/提交/重命名说明保存在 `sbx/pi-env/skills/mattpocock-skills-LICENSE.txt`。
- 首次在项目内使用工程技能前运行 `/skill:setup-matt-pocock-skills` 完成该仓库的 issue tracker、triage 标签与 domain 文档配置；沙箱全局 `AGENTS.md` 已加入该提示，不预写任何项目文件。

### 3.3 prompt 模板

Prompt 模板（`~/.pi/agent/prompts/`）：`design.md`（`/design`）、`review.md`（`/review`）、`test.md`（`/test`）。每个模板提示加载对应技能并给出输出格式。

Prompt 模板（`~/.pi/agent/prompts/`）：`design.md`（`/design`）、`review.md`（`/review`）、`test.md`（`/test`）。每个模板提示加载对应技能并给出输出格式。

## 4. 共享技能库（`~/.agents/skills`）

- 宿主机 `sbx skills add cloudflare/security-audit-skill --force` 安装 `security-audit`（MIT）到共享技能库，沙箱以只读方式挂载到 `/home/agent/.agents/skills`。
- 实测 `sbx skills add` 会提示仓库内 `bench/audit-variants/lean/SKILL.md` 同名冲突警告，但仍成功加入 `security-audit`。
- 可在宿主机执行 `sbx skills import` 导入宿主共享技能目录（不扫描其他 agent 配置目录）；也可用 `sbx skills add <repo>` 添加其他共享技能。
- 撤销：`sbx skills rm --force security-audit`（运行中沙箱链接立即失效；下次启动清理）。

## 5. CLI 与语言服务器

- npm 全局（`/usr/local/share/npm-global`，agent 所有）：`@alibaba-group/open-code-review@1.15.3`（`ocr`）、`typescript@7.1.2`、`typescript-language-server@6.1.0`、`pyright@1.1.414`（含 `pyright-langserver`）。
- pipx 全局（`~/.local/bin`）：`uv==0.14.0`、`ruff==0.17.8`。
- Herdr：`herdr-core 0.1.23`（`~/.local/bin/herdr-core`，`hc` 为同目录软链；passwordless sudo 可用时同时软链到 `/usr/local/bin/`），由官方 release 安装脚本在 install 阶段安装（sha256 校验；`releases.herdr.dev:443` 仅 install 阶段放行）。
- 其他：`g++`（build-essential）、`python3-config`、`rust-analyzer`、`cargo clippy`、`rustfmt`、`git`、`gh`、`jq`、`rg`（基线镜像已具备，doctor 检查）。
- Bun `1.5.0`：baseline install hook 通过 npm 全局安装，供 pstack 的 `watch-pr`/`ship-pr` 等脚本使用；同时预热 pstack `poteto-mode/scripts` 的 `commander@14.0.0` 缓存到 `~/.cache/pstack/poteto-mode-tools/<installKey>/ready-*/node_modules/commander`。`glab`（仅 GitLab issue tracker 可选）与 `origin` CLI（仅 pstack Origin forge 可选）默认不安装。
- Go 语言服务器 `gopls` 不在基线；按需安装（见第 8 节）。

## 6. 状态栏（`@erichll/pi-statusline@0.11.1`）

- 位置：`~/.pi/agent/extensions/pi-statusline/config.json`（持久卷内，跨 `sbx rm` 保留）。
- 默认配置：ASCII 图标（`icons: ascii`）、`separator: pipe`、`pathMode: basename`、`modelDisplay: name`、`contextDisplay: bar`、`spacing: 1`；启用 `model, thinking, speed, context, directory, git, session, toolTotal, tokens, statuses`；禁用 `quota, cost, input, output, cacheRead, cacheWrite`；`runtime.avg=true` 显示 `avg N tok/s`。
- 交互配置：在 Pi TUI 中执行 `/statusline`（配置面板与实时预览）、`/statusline on|off|reload`；手工编辑后 `/statusline reload`。
- 仅在 Pi TUI（`sbx run` 交互终端或 Orca terminal surface）显示；Orca chat surface 不显示 Pi TUI 底栏。
- 实测 TUI 渲染示例：

```text
example/model-a(high) | ctx: #--------- 2% | <worktree> | git: <branch> ok
run ok 1s | avg 1 tok/s | cache 40% | turns 1 | ses: <1m | tok: 20.5k | LSP Inactive
```

- 回退：若 Pi 1.12.0 与 `@erichll/pi-statusline` 不兼容，可移除该包并改用 `pi-ccstatusline` + `ccstatusline` 或 Pi 内置底栏（注意 ccstatusline 布局在宿主目录，不在沙箱卷内）。禁用其他 footer 扩展，避免多个扩展争用底栏。

## 7. 与 Claude Code / Codex 等的能力对照

| 能力 | Claude Code / Codex 等 | 本环境 Pi 基线 |
|---|---|---|
| 自定义模型网关 | env / config.toml / credentials | `models.json` + 宿主机代理注入凭据（已验证 `/v1` + 无括号模型 ID + 元数据） |
| 全局/项目指令 | CLAUDE.md / AGENTS.md | Pi `AGENTS.md`（kit 注入全局规则 + 项目自动发现） |
| 基础工具 | Bash/Read/Edit/Write/Grep/Glob | `read/bash/edit/write/grep/find/ls` + `+codemode` + `+tool_search` |
| Subagents | Task / 多代理 | `pi-subagents` + pstack-claude 扩展（`agent`/`send_message`/`list_agents`/`stop_agent`）+ Superpowers 工作流 + Orca workers |
| Plan mode | 内置 plan mode | `@narumitw/pi-plan-mode` + `solution-design` + Superpowers writing-plans |
| Todo | TodoWrite | `@juicesharp/rpiv-todo` |
| Web | WebSearch/WebFetch | `pi-web-access`（搜索服务商主机按需放行） |
| LSP/lint | TS/Pyright/gopls/rust-analyzer 插件 | `pi-lens` + TS/Pyright/rust-analyzer 语言服务器 + `ruff`（Go 可选） |
| 技能/插件 | plugins / skills / 其他 agent skills | Pi packages（Superpowers、pstack-claude）+ kit 技能（4 自有 + 27 mattpocock 稳定技能）+ 共享技能库（security-audit） |
| 代码审查 | code-review / open-code-review / claude-security | `code-review` 技能 + `ocr` CLI + `open-code-review` 技能 + `security-audit`（claude-security 托管功能不移植） |
| 记忆 | remember 插件（`.remember/`） | `pi-memory`（`~/.pi/agent/memory/`，随卷持久化）；可选读取 `.remember/remember.md` |
| MCP | 内置 MCP / playwright MCP | Pi 内置 MCP + Docker MCP gateway（预注册，实测 `mcp-gateway: connected, 5 tools`）；Playwright MCP 可选 |
| Hooks/状态 | Orca hooks / 插件 hooks / 状态栏工具 | Pi extensions + Orca 托管扩展 + `@erichll/pi-statusline`（TUI 底栏） |
| 权限/隔离 | 审批模式 / 沙箱 | Docker Sandboxes 边界 + 网络白名单（Pi 无工具审批；权限扩展可选） |
| 会话 | resume/fork/compact | Pi session tree/fork/clone/compaction + Orca + 卷持久化 |
| Python/venv | 全局 agent 规则（CLAUDE.md） | 适配后的全局 AGENTS.md + Python 3.15.3（uv 管理，`UV_PYTHON=3.15.3`）+ uv 0.14.0 + ruff + pipx（无 Poetry） |
| Rust | 无默认（需自装） | rustc/cargo/rustup 1.100.1 + rust-analyzer/clippy/rustfmt |
| Orca 管理 | chat/terminal/worktree | SSH/relay/RPC；2026-12-28 实测 terminal surface 可启动 Pi 并显示状态栏；chat surface 在本次客户端不可用（详见 `orca.md`） |
| Herdr | 远程终端/agent 管理 | 沙箱内预装 herdr-core 0.1.23（`hc`）；宿主机用 Herdr TUI（`hc machine add`/`hc run`/`read`/`send`/`wait`）或 Herdr App（Settings → Machines / `herdr-app do space.new`）接入（详见 `herdr.md`） |

## 8. 默认语言支持范围与动态补充

### 基线一等支持

| 语言/领域 | 版本与工具 | 说明 |
|---|---|---|
| Python | Python 3.15.3（uv 管理：`uv python install 3.15.3`；`UV_PYTHON=3.15.3`）；系统 `/usr/bin/python3` 3.13；uv 0.14.0、ruff 0.17.8、python3-dev、pkg-config、libffi-dev、libssl-dev | 项目 `.venv` 默认在项目目录；`uv sync`/`uv add`/`uv run`/`uv venv`/`uv init`；Poetry 格式项目 `uvx migrate-to-uv`；`PIP_REQUIRE_VIRTUALENV=true` 禁止裸 pip |
| JavaScript/TypeScript | Node.js 26.15.1 LTS（fnm 1.39.0 管理）；npm/npx/corepack；TypeScript 7.1.2；typescript-language-server 6.1.0；`pi-lens` | 镜像自带 Node 24.24.0 可作回退；`.node-version`/`.nvmrc` + `fnm use` |
| Rust | rustc/cargo/rustup 1.100.1；rust-analyzer、clippy、rustfmt | `cargo build/test/clippy/fmt`；crates.io 全局策略已放行 |
| Shell | bash/sh、git、gh、rg、fd、jq、curl、make | 官方 pi kit 提供（未逐一实机执行） + 工具链 |
| C/C++ | gcc/g++ 14.2（build-essential）、make | clang/cmake 按需 apt 安装 |
| Bun / 技能运行时 | Bun 1.5.0（npm 全局）；pstack commander 缓存 | pstack 脚本（`watch-pr`/`ship-pr` 等）与 `statechart`；`gh`/`git`/`jq`/`rg` 已预装；`glab`/`origin` 按需 |

### 其他语言（未预装，可动态补充）

| 语言 | 最新稳定版（2026-12-28 查询） | 建议安装方式 | 备注 |
|---|---|---|---|
| Go | 1.27.5 | `sudo apt-get install -y golang-go` 或 DHI 的 `golang-1.26`；或官方安装器；`go install ...@latest` | Go proxy/sum 已放行；gopls 需另装 |
| Java/Kotlin | Java LTS 25（特性版 27.0.1） | `sudo apt-get install -y default-jdk-headless` | Maven Central `repo1.maven.org:443` 默认拒绝，需 `sbx policy allow network --sandbox <name> repo1.maven.org` |
| Ruby | 4.0.10 | apt / rbenv / 官方 | RubyGems 已放行 |
| PHP | 8.6.1 | apt / 官方 | Packagist 已放行 |
| .NET/C# | 11.0.1 | apt / 官方 dotnet-install | NuGet `api.nuget.org:443` 默认拒绝，需放行 |
| Swift | 最新稳定 | 官方安装器 | `download.swift.org:443` 默认拒绝，需放行 |
| Elixir/Erlang、Dart/Flutter 等 | 按项目 | apt/官方/包管理器 | Hex、pub.dev 已放行 |

- 沙箱内可 `sudo apt-get update && sudo apt-get install -y <pkg>`（免密 sudo；审批门：`需人工确认`），也可用 `npm install -g`、`pipx install`、`uv tool install`、`go install`、`rustup`/`cargo install`、`gem install`、`composer`、`dotnet` 或沙箱内 Docker（若镜像提供；未实机验证容器运行）。
- 语言服务器放入 PATH 供 `pi-lens` 自动发现（如 `gopls`、`clangd`、`jdtls`、`solargraph`、`intelephense`）。
- 被网络策略拒绝时：`sbx policy check network --sandbox <name> <host>:443` 确认（`Agent 可直接执行`），再执行 `sbx policy allow network --sandbox <name> <host>`（避免 `**`；审批门：`需人工确认`）；撤销用 `sbx policy rm network --sandbox <name> --resource <host>`（审批门：`需人工确认`）。
- **持久化边界**：动态安装的系统包/工具在 `sbx stop/start` 后保留，但 `sbx rm` 后丢失（项目依赖在宿主 workspace 内的 `.venv`/`node_modules`/`Cargo.toml` 等保留）。要长期固化，把包与语言服务器加入 `sbx/pi-env/hooks/install-system.sh` / `install-agent.sh` 并在 `pi-env.yaml` 的 network allow 中加主机，或新增 companion mixin。

## 9. 增删 Pi 包与扩展

- 临时增删（沙箱内，持久卷保留；启动钩子刷新模型元数据时不会改写 `packages`/用户设置；但 `sbx rm` 后同名重建时 install hook 会按 `BASELINE_PACKAGES` 重写 `packages`）：

```bash
pi install npm:<package>@<version>   # 写入 settings.json packages 并安装
pi remove <source>                   # 移除
pi update --extensions               # 更新/补齐 packages
pi list                              # 查看已安装包
```

- 长期修改：编辑 `sbx/pi-env/hooks/config-lib.mjs` 的 `BASELINE_PACKAGES`（或新增参数/profile），运行本地测试，重建沙箱；文档同步更新。移除 `pstack-claude` 时同时清理/忽略 `~/.pi/agent/pstack-models.md` 与 `~/.cache/pstack` 缓存；内置 mattpocock 技能随 `sbx/pi-env/skills/` 一同升级。
- `packageProfile=minimal`：不复制 kit 技能/prompt/状态栏、不执行 `pi update --extensions`，`packages=[]`；模型/全局规则/工具链仍保留。若在已有卷上切换为 minimal，旧技能文件不会被自动删除（可手工清理）。
- Orca 会在首次连接时把托管扩展（`orca-agent-status.ts`、`orca-prefill.ts`、`orca-titlebar-spinner.ts`）写入 `~/.pi/agent/extensions/`；不要预置同名文件，保留它们以便 Orca 状态显示。

## 10. 可选扩展与回退

- 浏览器/Playwright MCP：`npx -y @playwright/mcp@latest`（需放行对应主机并安装 Chromium；可作为 MCP server 配置）。
- `@teelicht/pi-superagents`（Superpowers 工作流 + 模型分层）、权限系统、`pi-rewind`、review panel、`pi-ccstatusline` 等按需安装。
- mattpocock 官方稳定集合之外：`in-progress` 9 个 beta 与 `misc` 3 个可用 `npx skills@latest add mattpocock/skills --skill=<name>` 按需安装（或复制到项目/用户技能目录）；`deprecated/` 为空。
- 可选 CLI：`glab`（GitLab issue tracker，安装前先批准）、`origin` CLI（pstack Origin forge）。
- 对应 Claude Code 但未移植：claude-security 托管扫描、understand-anything 知识图谱、claude-md-management、frontend-design、playground；可用对应技能/CLI 或手工流程替代。
- GitCode CLI：可选安装（不默认）。
- 状态栏回退：`@erichll/pi-statusline` 不可用时移除该包并使用 Pi 内置底栏或 `pi-ccstatusline`。

## 11. 能力/包相关命令影响表

| 命令 | 作用 | 影响 | 撤销/清理 | 审批门 |
|---|---|---|---|---|
| `pi install npm:<pkg>@<ver>`（沙箱内） | 安装/添加 Pi 包到 `settings.json` | 修改 `~/.pi/agent/settings.json` 与卷内包目录；`sbx rm` 后重建时会被 `BASELINE_PACKAGES` 覆盖 | `pi remove <source>` 或恢复 `settings.json` | `需人工确认` |
| `pi remove <source>`（沙箱内） | 移除 Pi 包 | 修改 `settings.json` 与卷内包目录 | 重新 `pi install` 或重建 | `需人工确认` |
| `pi update --extensions`（沙箱内） | 更新/补齐 `packages` | 修改卷内 Pi 包；网络访问 `registry.npmjs.org`/`github.com` | 重新安装指定版本或重建 | `需人工确认` |
| 编辑 `sbx/pi-env/hooks/config-lib.mjs` 或 `install-agent.sh`（仓库） | 修改基线包/工具链版本 | 修改 kit 源码；需重建沙箱生效 | git 恢复文件 | `Agent 可直接执行`（改完运行本地测试） |
| `sbx skills add cloudflare/security-audit-skill --force`（宿主） | 添加共享技能 | 写宿主共享技能库；所有沙箱只读可见 | `sbx skills rm --force security-audit` | `需人工确认` |
| `sbx skills rm --force security-audit`（宿主） | 移除共享技能 | 运行中沙箱链接失效 | 重新 `sbx skills add` | `需人工确认` |
| `sbx policy allow network --sandbox <name> <host>`（宿主） | 放行其他语言/工具仓库 | 写沙箱级网络规则 | `sbx policy rm network --sandbox <name> --resource <host>` | `需人工确认` |
| `sudo apt-get install -y <pkg>`（沙箱内） | 动态补充语言/系统库 | 写沙箱根文件系统（不跨 `sbx rm`） | `sudo apt-get remove <pkg>` 或重建 | `需人工确认` |
| 编辑 `sbx/pi-env/statusline/config.json` 或 `/statusline` | 修改状态栏显示 | 默认模板影响新沙箱；卷内配置仅当前沙箱 | 恢复默认/删除卷内配置文件 | `需人工确认`（沙箱内） / `Agent 可直接执行`（仓库模板） |
| 安装 Bun 1.5.0（`npm install -g bun@1.5.0`，install hook） | 提供 pstack 脚本运行时 | 写 npm 全局目录（不跨 `sbx rm`，重建重装） | 重建沙箱或 `npm uninstall -g bun` | `需人工确认` |
| pstack 包安装/更新（`pi update --extensions`） | 安装 pstack-claude 及基线包 | 写卷内包目录与缓存 | `pi remove <source>` 或重建 | `需人工确认` |
| 生成/覆盖 `~/.pi/agent/pstack-models.md`（install hook） | 将 pstack 模型别名映射到当前网关模型 | 写卷内用户模型表；重建覆盖 | 编辑或删除该文件；项目 `.claude/pstack-models.md` 优先 | `需人工确认`（直接改沙箱内文件） / `Agent 可直接执行`（kit 重新生成） |
| 编辑 vendored mattpocock 技能（`sbx/pi-env/skills/`） | 更新内置 27 技能 | 修改 kit 源码；需重建生效 | git 恢复文件并按上游固定提交同步 | `Agent 可直接执行`（改完运行本地测试） |

