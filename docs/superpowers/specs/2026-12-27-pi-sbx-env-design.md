# Pi Agent in Docker Sandboxes 环境设计方案

> **历史文档**：已由 `docs/superpowers/specs/2026-12-31-pi-sbx-herdr-uv-spec.md` 取代，仅作历史参考（Poetry 已由 uv 替换，并新增 Herdr 接入）。

日期：2026-12-27（状态栏决策更新 2026-12-28）
状态：已确认（方案 A；状态栏采用 `@erichll/pi-statusline`）
取代：旧 SSH 配方计划（本方案改为官方 `sbx/pi` workload + 环境 kit）

## 1. 意图与背景

在 Docker Sandboxes 中以 `sbx run sbx/pi:latest` 运行 Pi Agent，形成一套可迁移、可复现的工作环境，服务于三类场景：

1. 系统需求分析和方案设计
2. 软件开发和测试
3. code review

环境需要：

- 默认对接自定义 `baseUrl` + `api-key` 的模型网关，默认 API 形态为 `openai-completions`。
- 默认的 plugin / skill / 全局配置达到不低于 Claude Code、Codex、其他 agent CLI 的能力。
- 延续当前 Claude Code 环境的全局规则（如 Python 虚拟环境 / Poetry 管理）。
- 支持用 Orca 管理 Pi 会话。
- 在 macOS、Windows、Linux 上既能手工迁移/复现，也能由 AI Agent 照文档复现。
- 允许为 Pi 单独安装 skill / plugin，不要求复用其他 Agent 的配置目录。

## 2. 目标 / 非目标 / 反目标

### 目标

1. **一条命令创建**：`sbx run -d sbx/pi:latest --kit ./sbx/pi-env ...`（或 `sbx create`）得到配置完整、Orca 就绪的沙箱。
2. **自定义模型接入**：`~/.pi/agent/models.json` 默认写 `openai-completions` provider；网关地址、模型 ID、上下文窗口等由 kit 参数提供；API key 只留在宿主机，通过 `sbx secret set-custom` 以占位符注入；网关域名由 kit 网络策略放行。
3. **能力基线**：针对三类场景内置 Pi 扩展、技能与提示模板（计划模式、subagents、todo、web 访问、LSP/lint、code review 等），并映射到 Claude Code / Codex 等的对应能力。
4. **全局配置**：把现有全局 agent 规则（如 `CLAUDE.md` 中的 Python 规则）适配进 Pi 全局 `AGENTS.md`；在沙箱内提供 python3、venv、pipx、Poetry、uv、`build-essential` 等依赖。
5. **Orca 会话管理**：`sbx setup ssh` + Orca SSH 目标 `<name>.sbx` / `_default_user_`；Orca 能发现 `pi`、列出模型、以 chat/terminal 启动；会话与托管扩展持久化。
6. **可复现文档**：完整文档覆盖 macOS / Windows / Linux 的安装、配置、验证、排错，并有一份面向 AI Agent 的确定性操作手册。

### 非目标

- 不实现 cloud sandboxes（`sbx --cloud`）。
- 不把 kit 发布到公共 registry（发布为可选后续；文档说明方法）。
- 不替换 `sbx/pi` 基础镜像，不修改官方 pi kit。
- 不整体移植 Claude Code 插件 / hooks，不复用其他 Agent 的配置目录作为配置源。
- 不把浏览器自动化 / Playwright 作为默认基线（列为可选扩展）。
- 不在本阶段引入 `sbxenv.yaml` 作为主入口（可选后续）。

### 反目标

- 任何密钥写入仓库、kit 参数、命令行参数、日志或沙箱文件。
- 为省事使用 `--network "**"` 或放行无关域名。
- 依赖交互式提示完成无人值守 / AI Agent 复现。
- 强依赖宿主机 Docker Desktop / Buildx（宿主机只需 `sbx`）。
- 修改宿主其他 Agent 配置目录或挂载宿主 `~/.pi` 进沙箱。

## 3. 约束与已验证事实

`sbx` v0.57.0 的实测事实：

- 已验证 `sbx` v0.57.0 可用；`sbx setup ssh` 写托管 SSH 配置。
- 官方 `docker.io/sbx/pi` 镜像事实：
  - Kit 摘要：`docker.io/sbx/pi@sha256:b01c5e40c9562076f10dcad98392ba96f4121d71b0f087640590826cd7e16668`
  - Pi 1.12.0（`@earendil-works/pi-coding-agent`），Debian 13，Node 24.24.0，`sudo` 免密。
  - 已装：git、gh、rg、fd、make、docker、curl、jq；**没有 Python（python3/pip/pipx/poetry/uv）和 gcc/g++**。
  - `pi` 位于 `/usr/local/share/npm-global/bin/pi`。
  - apt 源：Debian trixie（`deb.debian.org`）与 DHI（`dhi.io`）；可安装 `python3` 3.13、`python3-venv`、`python3-pip`、`pipx` 1.7.1、`uv` 0.14.0、`build-essential`。
- 官方 pi kit 的行为（已读 `/usr/share/sandbox/kit/pi/kit.yaml`）：
  - `provides: ["pi@1.12.0", ...]`。
  - 安装钩子无条件重写 `~/.pi/agent/settings.json`，内容来自 kit 参数 `model`（正则 `^[A-Za-z0-9._/:-]*$`，**不接受 `[1m]`**）与 `thinkingLevel`，并写 `defaultProjectTrust: always`。
  - 安装钩子把 npm 指向沙箱代理，并通过 `pi mcp add mcp-gateway --url "$MCP_GATEWAY_URL"` 注册 Docker MCP gateway。
  - 网络策略 `runtime.allow`：`api.anthropic.com:443`、`platform.claude.com:443`、`registry.npmjs.org:443`、`pi.dev:443`、`deb.debian.org:80`、`dhi.io:80`。
  - `credential@1`：Anthropic API key / OAuth；`agent-skills@1` 把共享技能库挂到 `/home/agent/.agents/skills`（readonly）。
  - `agent-context@1`/`@2` 把沙箱说明与 Pi 说明写入 `/home/agent/.pi/agent/AGENTS.md`。
- 全局网络策略：默认拒绝（default deny），本地策略约 196 条 allow（含 `default-ai-services`、`default-package-managers`、`default-code-and-containers`）。
  - 实测：`pypi.org:443`、`registry.npmjs.org:443`、`github.com:443`、`raw.githubusercontent.com:443`、`astral.sh:443`、`www.google.com:443`、`models.dev:443` 放行；`duckduckgo.com:443`、`www.bing.com:443`、`exa.ai:443`、`api.tavily.com:443` 拒绝；`deb.debian.org:80` 与 `pi.dev:443` 全局拒绝但被 pi kit 放行。
  - 用户网关主机 `<gateway-host>:443` 在全局与现有沙箱上下文均为 **Denied**（default deny）。
- 自定义凭据（`sbx secret set-custom`）：
  - `--host <host> --env <VAR> --value-stdin`；沙箱内 `<VAR>` 得到占位符，代理只在匹配主机 + 绑定的请求头（默认含 `Authorization`）替换为真实值。
  - 本地自定义 secret 值至少 8 字符；默认只对 HTTPS 注入（明文 HTTP 需 `secret.allowPlaintextHTTP`）。
  - `sbx secret set` 只支持内置服务列表，自定义网关必须用 `set-custom`。
- Kit v3 规格（`sandbox-kit-spec`）：
  - `kind: mixin` **可以没有 recipe**（声明式-only 镜像）；有 `build:`/`dockerfile:` 时以描述符目录为构建上下文。
  - `args` 在 create 时对整个描述符（含 capability 配置）做结构化展开；`env:` 可导出到容器环境；参数值对沙箱可见，不能放密钥。
  - `lifecycle@1`：`install` 钩子在 create 时按依赖顺序执行（provider 先于 requirer），在 entrypoint 前完成；钩子环境默认拒绝，只给 `env:` 声明的变量 + 平台基线（`PATH`、`HOME` 等）；`files` 在每次启动 entrypoint 前写入，`overwrite` 默认 true，支持 `${{ kit.args.* }}` 展开；组合时拒绝重复文件路径。
  - `agent-context@2`：mixin 默认 progressive（每 kit 一个文件 + 索引）；`delivery: inline` 直接并入每个 profile 的正文。
  - `volume@1`：块存储，`sbx rm` 后保留，同名重建自动挂回。
  - 本地源 kit 构建由 sbx 的 builder sandbox（`sbx-kit-builder`）完成，宿主机无需 Docker（待实现阶段验证）。
  - `sbx kit validate ./dir --kit-arg ...`、`sbx kit inspect ... --resolved` 可用于校验。
- Orca（1.4.x，已读 app.asar 与 Orca 文档）：
  - 无 Docker Sandboxes 专用集成；把沙箱当普通 SSH 主机：`sbx setup ssh` 写托管 SSH 配置；目标 `<name>.sbx`，用户名 `_default_user_`；host picker 不自动列出 `*.sbx`，需手输。
  - 首次连接在沙箱内安装 relay；远程终端需要 `node-pty`，Linux 沙箱需 C++ 编译器（`build-essential`）。
  - Pi agent id 为 `pi`；通过 `pi --mode rpc` 启动（另有 `--append-system-prompt`、`--skill`、`--extension`、`--session`/`--fork`、`--model`/`--effort` 等参数）；`--model` 用 `provider/id`，`--effort` 映射为 `--thinking`。
  - 在 `~/.pi/agent/extensions/` 写入 `@orca-managed-pi-extension` 托管扩展；如果同名文件已存在且不是 Orca 的，会跳过（`skipped-user-owned`）。
  - Orca 的 MCP 配置路径：`~/.pi/agent/mcp.json`；账户目录变量 `PI_CODING_AGENT_DIR`。
  - 会话恢复句柄是会话文件绝对路径（`~/.pi/agent/sessions/...`）；文件缺失时恢复失败（`transcriptNotFound`）。
  - Orca 支持的 Pi 能力：rewind、portable fork、compact、context usage、image prompts、steering。
- Pi 1.12 本体：
  - 内置工具 `read`、`bash`、`edit`、`write`（`grep`、`find`、`ls` 需通过 `defaultTools` 启用）；`codemode`、`tool_search` 为内置扩展工具；内置 MCP 支持（`~/.pi/agent/mcp.json`）。
  - 无内置 subagents、plan mode、todo、web 访问、审批提示。
  - 支持 skills（`~/.pi/agent/skills`、`~/.agents/skills`）、prompt templates（`~/.pi/agent/prompts`）、extensions、Pi packages（`packages` in settings / `pi install npm:...`）、compaction（含按模型覆盖）、session tree/fork/clone。
- 宿主 Agent 配置参考（不记录具体宿主路径、环境变量或插件清单）：
  - 宿主 Claude Code 的全局规则聚焦 Python 依赖管理（Poetry / pipx / 禁止全局 pip / 禁止 conda base），本方案将其适配进 Pi 全局规则。
  - 常用共享技能包括 `security-audit`（`cloudflare/security-audit-skill`，MIT）与 `open-code-review`（依赖 `ocr` CLI）；`sbx skills import` 不扫描所有 Agent 目录，必要时从上游仓库添加。
- 平台支持（Docker 官方文档）：macOS 14+ Apple Silicon；Windows 11 x64 + Windows Hypervisor Platform；Ubuntu 24.04+ + KVM。沙箱内部始终是 Debian 13 Linux。
- 用户确认（2026-12-27）：
  - 模型网关的 base URL 路径是 `/v1`，但要支持其他 API 格式与 URL 形式；模型 ID、完整 URL、API key 要能在不同部署环境中分别设置。
  - 预留真实的 `contextWindow` / `maxTokens` 等参数设置能力，最好能在连接模型时自动获取。
  - 执行任何命令前要说明该命令和产生的影响，交用户审核（文档中每条命令都要写清影响；实现阶段对宿主机的写操作先提交清单，获批后再执行）。
  - Orca 的 SSH 目标添加只能通过 GUI；端到端验证中该步骤为人工检查点。
- 宿主 Agent 能力基线参考（不记录具体宿主配置、环境变量、插件清单）：
  - 其他 agent CLI 使用自定义 OpenAI 兼容网关（`/v1`，模型 `example/model-a`，上下文 1048576、输出 393216、input text+image、reasoning low/medium/high）与 Superpowers、security-audit、open-code-review、记忆/状态栏/LSP 等能力；另有 `/compatible` Anthropic 兼容端点与 `[1m]` 模型别名、状态栏与插件生态。
  - 关键结论：OpenAI 兼容端点使用 `/v1`，模型 ID 为无括号的 `example/model-a`（`[1m]` 是部分客户端在 `/compatible` 端点上的模型别名）；`1048576 - 25% = 786432` 与自动压缩窗口一致；superpowers 与 security-audit 是常用能力，当前 Pi 基线缺失，需要补入。
- 最新稳定版盘点（2026-12-28 查询 endoflife.date / PyPI / npm）：
  - Python 3.15.3（Poetry 2.5.3 的 `poetry python install` 管理；镜像/Debian 默认 3.13.5；DHI 有 python-3.14）；Node.js 26.15.1 LTS（fnm 1.39.0 管理；镜像自带 24.24.0）；Rust 1.100.1；TypeScript 7.1.2；typescript-language-server 6.1.0；pyright 1.1.414；Poetry 2.5.3；ruff 0.17.8；uv 0.14.0（可选）；pipx 1.22.0（Debian 包 1.7.1）；`@alibaba-group/open-code-review` 1.15.3；fnm 1.39.0。
  - Pi 包均为当前最新：pi-subagents 0.91.0、superpowers v7.1.0、@narumitw/pi-plan-mode 0.68.0、@juicesharp/rpiv-todo 2.16.0、pi-web-access 0.49.0、pi-lens 4.9.0、pi-memory 0.4.2、@erichll/pi-statusline 0.11.1。
  - 可选语言最新版：Go 1.27.5、Ruby 4.0.10、PHP 8.6.1、.NET 11.0.1、Java LTS 25（最新特性版 27.0.1）。

## 4. 已考虑的方案

| 方案 | 做法 | 优点 | 缺点 | 结论 |
|---|---|---|---|---|
| **A. 环境 kit（v3 mixin）** | `sbx run sbx/pi:latest --kit ./sbx/pi-env`；kit 带文件、install hook、网络策略、凭据、卷 | 与 `sbx run sbx/pi:latest` 一致；声明式；每个新沙箱自动完整配置；跨平台一致；对 Orca 最稳（创建期装好编译器、配置先于 Orca 连接） | 改配置需新建沙箱；需验证 kit 构建/hook 顺序/与 pi kit 的 `settings.json` 写入顺序 | **选用** |
| B. 宿主机引导脚本 + 共享技能库 | 先建沙箱，再 `sbx cp` / `sbx exec` 注入 | 不用构建；可改现有沙箱；步骤直观 | 非声明式、易漂移；重建要重跑；脚本跑在 Orca 连接后可能覆盖 Orca 托管扩展；网络/凭据仍需单独命令 | 不采用（仅作故障兜底思路） |
| C. `sbxenv.yaml` 声明式环境 | `sbx env run` 从 YAML 创建 | 一份契约、`plan` 预览、密钥可用命令解析、对 AI Agent 友好 | `sbx env` 实验性；`agent` 字段对 Pi workload 写法待验证；命令不再是 `sbx run sbx/pi:latest` | 不作为主入口；记为可选后续 |

选择 A 的理由：用户明确要求 `sbx run sbx/pi:latest` 方式；A 是该方式下唯一能声明式携带全部配置、且在 Orca 首次连接前完成 `build-essential`、网络策略、模型配置与技能安装的方案。

## 5. 设计

### 5.1 产物与目录结构（本仓库）

```
sbx/pi-env/
  pi-env.yaml              # v3 mixin 描述符（args + capabilities + 内联 build）
  skills/                  # 内置 Pi 技能（solution-design、code-review、open-code-review、testing）
  prompts/                 # 提示模板（design.md、review.md、test.md）
  statusline/config.json   # 默认 pi-statusline 配置（ASCII 图标/pipe 分隔；含 model/thinking/context/git/speed/usage）
  README.md                # kit 用法摘要，链接 docs/pi-sbx
scripts/sbx/
  pi-sbx.sh                # macOS / Linux 宿主机辅助脚本
  pi-sbx.ps1               # Windows 宿主机辅助脚本
docs/pi-sbx/
  README.md                # 总览、快速开始、架构
  setup.md                 # 各平台宿主机准备（macOS / Windows / Linux）
  models.md                # 自定义网关、凭据注入、网络策略、排错
  capabilities.md          # 能力基线、与 Claude Code/Codex 等对照、扩展方法
  global-config.md         # 全局 AGENTS.md 规则、工具链、MCP、环境变量持久化
  orca.md                  # Orca SSH 对接、会话管理、排错
  operations.md            # 创建/启停/删除、卷、更新、备份、安全
  troubleshooting.md       # 常见故障与诊断命令
  ai-agent-runbook.md      # 面向 AI Agent 的确定性复现手册
docs/superpowers/specs/2026-12-27-pi-sbx-env-design.md   # 本设计
```

约定：kit 目录名 `pi-env` 即 `--kit-arg pi-env.<name>=...` 的 handle；文档中的命令以 `sbx` v0.57.0 为准，实现时逐条核对 `--help`。

### 5.2 Kit `pi-env` 规格

**形态**：`schemaVersion: "3"`，`kind: mixin`，`requires: ["pi"]`（保证 pi workload 的 install 钩子先执行、且只能与 pi workload 组合），`version: "0.1.0"`。
**内容**：内联 `build:` 从 `scratch` 复制 `skills/`、`prompts/` 到 `/opt/pi-env/`（静态资源）；不打包工具链（由 install 钩子安装）。
**不声明** `interactive`（避免与 pi kit 的 `agent-interactive-sessions@1` 冲突），不声明 `provides`。

**kit 参数**（均非密钥；值对沙箱可见）：

| 参数 | 必填/默认 | 约束 | 用途 |
|---|---|---|---|
| `gatewayHost` | 必填 | `^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$` | 网关主机名（无 scheme/端口）；用于网络放行与凭据注入匹配 |
| `gatewayPort` | `443` | `^[0-9]{1,5}$` | 网关端口；网络放行 `host:port` |
| `gatewayBaseUrl` | 必填 | `^https?://[^[:space:]"\\]+$`（默认必须 https，见 `allowInsecureHttp`） | 完整 base URL（含 `/v1` 或其它路径），如 `https://gw.example.com/v1` |
| `api` | `openai-completions` | `enum: [openai-completions, openai-responses, anthropic-messages, google-generative-ai, mistral-conversations]` | 网关 API 形态；其它 Pi 支持的 API 可通过扩展枚举加入 |
| `allowInsecureHttp` | `false` | `enum: ["false","true"]` | 允许 `http://` baseUrl；为 true 时文档要求宿主机设置 `secret.allowPlaintextHTTP`，默认禁止 |
| `providerId` | `gateway` | `^[a-z][a-z0-9_-]*$` | Pi provider ID；Orca 模型 ID 为 `providerId/modelId` |
| `modelId` | 必填 | `^[^[:space:]"\\]+$` | 发送给网关的精确模型 ID（允许 `/`、`[`、`]`、`:`）；当前网关示例 `example/model-a` |
| `defaultModelId` | `""` | `^([^[:space:]"\\]+)?$` | 默认模型 ID；空则用 `modelId`；多模型时用于选默认 |
| `apiKeyEnv` | `PI_GATEWAY_API_KEY` | `^[A-Z][A-Z0-9_]*$` | 沙箱内占位符环境变量名（`models.json` 的 `apiKey` 引用它；`sbx secret set-custom --env` 同名）；可设为 `CUSTOM_GATEWAY_API_KEY` 对齐现有命名 |
| `authHeader` | `auto` | `enum: [auto, "true", "false"]` | `auto` 不写 provider 字段；`true/false` 写入 `authHeader`（非 OpenAI 兼容 API 的 Bearer 认证用） |
| `extraModelsJson` | `""` | 无 pattern（单行 JSON 数组；钩子内 Node 校验） | 追加到同一 provider 的额外模型定义，例如 `[{"id":"example/model-b","contextWindow":1048576,"maxTokens":131072,"input":["text","image"]}]`；非法 JSON 使创建失败 |
| `thinkingLevelMapJson` | `""` | 无 pattern（单行 JSON 对象；钩子内 Node 校验） | 主模型的 `thinkingLevelMap`，例如 `{"minimal":null,"low":"low","medium":"medium","high":"high"}`（对齐其他 agent CLI 的 `reasoningEfforts`）；空则省略 |
| `contextWindow` | `""`（自动） | `^(|[0-9]+)$` | 非空时强制使用；空则尝试自动探测，最后回退 128000 |
| `maxTokens` | `""`（自动） | `^(|[0-9]+)$` | 非空时强制使用；空则尝试自动探测，最后回退 16384 |
| `reasoning` | `auto` | `enum: [auto, "true", "false"]` | 非 auto 时强制；auto 时用探测结果，最后回退 `false` |
| `input` | `text` | `enum: [text, text+image]` | 模型输入模态；`text+image` 写 `["text","image"]` |
| `defaultThinkingLevel` | `medium` | `enum: [off,minimal,low,medium,high,xhigh,max]` | 写入 `settings.json` |
| `compactionReserveTokens` | `""`（自动） | `^(|[0-9]+)$` | 非空时使用；空则按最终 `contextWindow` 的 25% 计算（1048576 → 262144，触发压缩于 786432，与 Claude Code 的 `CLAUDE_CODE_AUTO_COMPACT_WINDOW` 一致） |
| `packageProfile` | `baseline` | `enum: [baseline,minimal]` | `baseline` 安装 5.4 的包、工具与技能；`minimal` 只做模型/规则/工具链 |

**capabilities**：

1. `com.docker.sandbox/network-policy@1`
   - `install.allow`：`deb.debian.org:80`、`dhi.io:80`、`registry.npmjs.org:443`、`pypi.org:443`、`files.pythonhosted.org:443`、`nodejs.org:443`、`github.com:443`、`codeload.github.com:443`、`objects.githubusercontent.com:443`、`release-assets.githubusercontent.com:443`、`sh.rustup.rs:443`、`static.rust-lang.org:443`、`${{ kit.args.gatewayHost }}:${{ kit.args.gatewayPort }}`（apt、npm、pipx/Poetry、uv Python 下载、Node 源码包、rustup、Pi git 包、创建期模型元数据探测）。
   - `runtime.allow`：`${{ kit.args.gatewayHost }}:${{ kit.args.gatewayPort }}`、`registry.npmjs.org:443`、`pi.dev:443`（与 pi kit 叠加；其余沿用 pi kit 与全局策略）。
   - 不放行 `**`；额外域名（如 web 搜索服务商）通过 `sbx policy allow network --sandbox <name> <host>` 按需添加并写入文档。
2. `com.docker.sandbox/volume@1`
   - `path: /home/agent/.pi/agent`，`size: 2g`（块存储，`sbx rm` 后保留；同名重建挂回）。
   - 用途：Orca/Pi 会话、Orca 托管扩展、Pi 包缓存与用户状态跨重建保留。
   - 明确**不组合**官方 `sbx/pi-sessions` mixin：它把 `sessions/extensions/skills/prompts/themes` 改为指向 `/home/agent/pi-history/<sandbox>` 的符号链接，与 kit 内置技能/扩展的落盘顺序冲突（其钩子遇到非空目录会失败）；本 kit 的卷覆盖同样的持久化需求。
3. `com.docker.sandbox/lifecycle@1`
   - `install`（按顺序）：
     1. `user: "0"`：确保 `/home/agent/.pi`、`/home/agent/.pi/agent` 存在并 `chown agent:agent`（卷挂载后修正属主）。
     2. `user: "0"`：`apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends python3 python3-venv python3-pip python3-dev pkg-config libffi-dev libssl-dev pipx uv xz-utils build-essential`（`python3-dev` + `pkg-config` 用于编译 C 扩展；`libffi-dev`/`libssl-dev` 覆盖常见源码构建；`xz-utils` 解压 Node 官方包；其余系统库按需 `apt-get install`，见 5.5）。
     3. `user: agent`：Python 默认版本/环境管理使用 **Poetry**：若 `poetry` 不存在则 `pipx install poetry==2.5.3`；若 `ruff` 不存在则 `pipx install ruff==0.17.8`；向 `/etc/sandbox-persistent.sh` 幂等追加带标记片段（避免重复追加；不写 shell completion）：`PATH="$HOME/.local/bin:$HOME/.cargo/bin:$FNM_DIR/aliases/default/bin:$PATH"`、`FNM_DIR="$HOME/.local/share/fnm"`、`PIP_REQUIRE_VIRTUALENV=true`（阻止裸 `pip install`，与全局规则一致；venv 内与 pipx 不受影响）、`POETRY_VIRTUALENVS_IN_PROJECT=true`（虚拟环境落在项目 `.venv`，随 workspace 持久化）。
     4. `user: agent`：用 Poetry 管理最新稳定 Python 3.15.3：`poetry python install 3.15.3`（Poetry 2.5.3 的 `poetry python` 实验特性，从 Python Standalone Builds 下载；不覆盖系统 `python3` 3.13）；项目用 `poetry env use 3.15.3`（或 `poetry env use python3` 用系统 3.13）创建 `.venv`。若 `poetry python install` 不可用/失败，回退 `uv python install 3.15.3` 并用 `poetry env use "$(uv python find 3.15.3)"` 接入，记录到文档。
     5. `user: agent`：Node.js 默认版本管理使用 **fnm** 1.39.0：按 `uname -m` 从 GitHub release 下载 `fnm-linux.zip`（x86_64）或 `fnm-arm64.zip`（aarch64），解压 `fnm` 到 `$HOME/.local/bin/fnm`；`export FNM_DIR="$HOME/.local/share/fnm"`；`fnm install 26.15.1`；`fnm default 26.15.1`；验证 `node --version` 为 v26.15.1 且 `pi --version` 仍正常。若 Pi 在 Node 26 下异常，回退：`fnm install 24.24.0 && fnm default 24.24.0`，Node 26 以 `fnm use 26.15.1`/`node26` 暴露并写入文档。项目可用 `.node-version`/`.nvmrc` + `fnm use` 切换版本。
     6. `user: agent`：最新稳定 Rust 1.100.1：`curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain 1.100.1`；`rustup component add rust-analyzer clippy rustfmt --toolchain 1.100.1`；`rustup default 1.100.1`；验证 `rustc --version`、`cargo --version`、`rust-analyzer --version`（`~/.cargo/bin` 已在持久化 PATH 中）。
     7. `user: agent`：安装基线 CLI 与语言服务器（npm 全局前缀 `/usr/local/share/npm-global` 为 agent 所有，使用 Node 26 的 npm）：`npm install -g --no-audit --no-fund @alibaba-group/open-code-review@1.15.3 typescript@7.1.2 typescript-language-server@6.1.0 pyright@1.1.414`；若已存在则跳过或 `npm update -g` 由实现阶段决定（幂等）。Go 语言服务器（gopls）不在基线，文档说明可选安装。
     8. `user: agent`：复制 `/opt/pi-env/skills/*`、`/opt/pi-env/prompts/*` 到 `/home/agent/.pi/agent/{skills,prompts}`（覆盖同名内置文件，不动其它文件）；创建 `/home/agent/.pi/agent/extensions/pi-statusline/` 并复制 `/opt/pi-env/statusline/config.json` 到其 `config.json`（默认 ASCII 图标、pipe 分隔，显示 model/thinking/context/git/speed/usage；用户可在 TUI 用 `/statusline` 修改并持久化在卷内）。
     9. `user: agent`（`env: [<apiKeyEnv>]`）：解析模型元数据并写入 `models.json`（见 5.3）：
        - 若 `allowInsecureHttp=false` 且 baseUrl 为 `http://` → 以清晰错误终止创建。
        - `api` 为 `openai-completions` / `openai-responses` 时，尝试 `GET <baseUrl 去掉尾斜杠>/models`（带 `Authorization: Bearer $<apiKeyEnv>` 占位符；代理在 install 阶段替换真实 key）；解析 `context_length` / `context_window` / `max_context_length`、`max_output_tokens` / `max_completion_tokens` / `top_provider.max_completion_tokens`、`supports_reasoning` / `reasoning` / `capabilities` 等常见字段。其它 `api` 跳过探测。
        - 优先级：显式 kit 参数（非空/非 auto）> 探测值 > 回退默认（`contextWindow=128000`、`maxTokens=16384`、`reasoning=false`、`input=text`）。
        - 合并 `extraModelsJson`（Node 校验；每个模型可自带字段）与 `thinkingLevelMapJson`；`apiKey` 引用 `$<apiKeyEnv>`；`authHeader` 非 auto 时写入布尔值；`defaultModelId` 空时取 `modelId`。
        - 最终写入 `/home/agent/.pi/agent/models.json`（含 `$schema`、provider、models 条目）与 `/home/agent/.pi/agent/.pi-env.json`（记录最终值与来源：`arg` / `probe` / `default`，供 `doctor` 与排错）。
     10. `user: agent`：用 Node 把生成的 `settings.override.json` 深合并进 `~/.pi/agent/settings.json`（保留 pi kit 写的 `defaultProjectTrust` 与未知键，写入本 kit 的键：`defaultProvider`、`defaultModel=<defaultModelId|modelId>`、`defaultThinkingLevel`、`defaultTools`、`compaction.modelOverrides[<provider>/<model>].reserveTokens`；`compactionReserveTokens` 为空时按最终 `contextWindow` 的 25% 计算）；写入 `packages` 数组（仅 `packageProfile=baseline`）。
     11. `user: agent`：`packageProfile=baseline` 时执行 `pi update --extensions`（或逐个 `pi install`，以实现验证为准）使 `packages` 在创建期装好；失败不阻塞创建，但在日志中输出警告（Pi 会在启动时重试）。
   - 不声明 `files`（`models.json` 与 `settings.json` 由 install 钩子按上述优先级动态生成）；不声明 `startup`（pi kit 已有 apt 缓存后台更新；保持启动快）。
   - 探测失败（超时、404、无元数据字段）不阻塞创建；回退默认值并在 `.pi-env.json` 标注 `default`，由 `doctor` 提示可用显式 kit 参数修正。
4. `com.docker.sandbox/agent-context@2`
   - `delivery: inline`（全局规则必须直接出现在 profile 中，而不是按需索引）；`content` 为 5.5 的全局规则。
   - 依赖 pi kit 的 profile（`/home/agent/.pi/agent/AGENTS.md`），运行时将正文并入。

**关键顺序假设**：`requires: ["pi"]` 使 pi workload 的 install 钩子先于本 kit 执行，因此本 kit 合并 `settings.json` 时覆盖 pi kit 的初始值。实现阶段用最小测试 kit 验证钩子顺序；若顺序不符，回退方案：用 pi kit 的 `--kit-arg model=<providerId>/<modelId>`（要求 modelId 无 `[` `]` 且符合其正则）写默认模型，本 kit 只合并其余键。

**声明式-only 回退**：若某平台无法构建带 `build:` 的 kit，可改为声明式-only kit，把 `skills/`、`prompts/` 内联进 `lifecycle.files`（注意 64 KiB 警告 / 512 KiB 上限），或用 `sbx cp` 补拷贝；文档记录该回退。

### 5.3 模型接入与凭据（需求 1）

**按部署环境配置**：完整 base URL（默认路径 `/v1`，也支持其它路径/端口）、模型 ID、API 形态（`api`）在创建沙箱时通过 kit 参数传入；API key 通过宿主机 secret 设置。推荐每个部署环境维护一份**不入库**的本地参数文件（如 `~/.config/pi-sbx/<env>.env` 或 `--kit-args-file`），由 `pi-sbx` 脚本读取后传给 `sbx run`；kit 参数不是密钥，不能放 key。同一宿主机上多个环境共用网关但 key 不同时，用 `sbx secret set-custom --sandbox <name>` 做沙箱级覆盖。

**`models.json`（install 钩子生成，动态值）**：

```json
{
  "$schema": "https://pi.dev/schemas/models.schema.json",
  "providers": {
    "${{ kit.args.providerId }}": {
      "name": "Custom Gateway",
      "baseUrl": "${{ kit.args.gatewayBaseUrl }}",
      "api": "${{ kit.args.api }}",
      "apiKey": "$<apiKeyEnv>",
      "models": [
        {
          "id": "${{ kit.args.modelId }}",
          "name": "${{ kit.args.modelId }}",
          "contextWindow": <arg|probe|128000>,
          "maxTokens": <arg|probe|16384>,
          "reasoning": <arg|probe|false>,
          "input": <["text"] | ["text","image"]>,
          "cost": { "input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0 }
        }
      ]
    }
  }
}
```

**已验证的示例值**（来自已验证的网关配置，可直接作为 kit 参数示例；宿主名用占位符）：

```text
gatewayBaseUrl = https://<gateway-host>/v1
api            = openai-completions
modelId        = example/model-a
contextWindow  = 1048576
maxTokens      = 393216
reasoning      = true
input          = text+image
thinkingLevelMapJson = {"minimal":null,"low":"low","medium":"medium","high":"high"}
compactionReserveTokens 自动 = 262144 → 触发压缩于 786432（= Claude Code 的 CLAUDE_CODE_AUTO_COMPACT_WINDOW）
extraModelsJson = [{"id":"example/model-b","contextWindow":1048576,"maxTokens":131072,"input":["text","image"]},{"id":"example/model-c","contextWindow":1048576,"maxTokens":393216}]
apiKeyEnv      = CUSTOM_GATEWAY_API_KEY（或默认 PI_GATEWAY_API_KEY）
```

Claude Code 使用的 Anthropic 兼容端点 `/compatible` + `example/model-a[1m]` 作为另一种接入方式保留在文档中（`api: anthropic-messages`，可能需要 `authHeader=true` 或 `x-api-key` 头；实现阶段验证）。

**API 形态**：默认 `openai-completions`；通过 `api` 参数支持 `openai-responses`、`anthropic-messages`、`google-generative-ai`、`mistral-conversations`。其它 Pi 支持的 API 形态在实现时按需扩充 `api` 枚举（kit 参数枚举需在 `pi-env.yaml` 中更新）。不同 `api` 的认证头/元数据探测方式不同：自动探测只对 `openai-completions` / `openai-responses` 走 `GET <baseUrl>/models` + `Authorization: Bearer`；其它 `api` 使用显式参数或默认值，并在文档写明如何配置对应 header（如 Anthropic 的 `x-api-key` 需 `sbx secret set-custom --header x-api-key` 并在 provider `headers` 中引用 `$<apiKeyEnv>`；`authHeader=true` 会额外发送 `Authorization: Bearer`）。

**模型元数据自动获取与优先级**：

1. 显式 kit 参数（`contextWindow`、`maxTokens`、`reasoning`、`input` 非空/非 auto）优先。
2. 否则 install 钩子尝试探测网关的模型列表（`<baseUrl>/models`，OpenAI 兼容），从常见字段（`context_length`、`context_window`、`max_context_length`、`max_output_tokens`、`max_completion_tokens`、`top_provider.max_completion_tokens`、`supports_reasoning`、`capabilities` 等）提取；字段缺失或探测失败则继续回退。
3. 回退默认：`contextWindow=128000`、`maxTokens=16384`、`reasoning=false`、`input=text`。
4. 最终值及来源写入 `/home/agent/.pi/agent/.pi-env.json`；`doctor` 用 `pi --list-models` 与 `.pi-env.json` 报告实际生效的 context/max-out/thinking，提醒用显式参数修正探测不到的值。
5. 可选二次回退（实现阶段决定）：若模型 ID 能匹配 Pi 自带的 models.dev 目录，可参考其元数据；不作为必需路径。

**凭据**：

- `apiKey: "$<apiKeyEnv>"`（默认 `PI_GATEWAY_API_KEY`）：宿主机执行 `printf '%s' "$KEY" | sbx secret set-custom --host <gatewayHost> --env <apiKeyEnv> --value-stdin` 后，沙箱内该变量为占位符；代理只对 `<gatewayHost>:<gatewayPort>` 的 `Authorization` 头替换真实值（默认头列表含 `Authorization`，适配 `Bearer` 格式）。`--sandbox <name>` 可做沙箱级作用域。若宿主机已有 `CUSTOM_GATEWAY_API_KEY`（其他 agent CLI 使用），可把 `apiKeyEnv` 设为同名并直接复用该环境变量作为输入。
- 非 `Authorization` 头（如 `X-Api-Key`）：`sbx secret set-custom ... --header X-Api-Key`，并在 `models.json` provider 增加 `headers: { "X-Api-Key": "$<apiKeyEnv>" }`（文档给出示例）。
- HTTPS 为默认；`allowInsecureHttp=true` 时允许 `http://`，但宿主机必须设置 `secret.allowPlaintextHTTP`，文档标注风险；kit 的 install 钩子在未开启该参数时拒绝 `http://`。
- `compat` 默认不写（Pi 按 URL 自动探测）；实现阶段用真实网关验证工具调用、流式 usage、reasoning/thinking 字段后，把已验证字段写入模板并记录在 `models.md`。`thinkingLevelMap` 通过 `thinkingLevelMapJson` 传入（网关对主模型暴露 low/medium/high；示例 `{"minimal":null,"low":"low","medium":"medium","high":"high"}`），仅在需要 `xhigh`/`max` 或自定义 effort 映射时添加。
- 模型 ID：已验证 `/v1` OpenAI 兼容配置使用**无括号**的 `example/model-a`；Claude Code 的 `example/model-a[1m]` 是 `/compatible` Anthropic 兼容端点上的别名。Pi 默认使用无括号 ID，避免 `--model` glob 把 `[1m]` 当字符类；若某部署环境只有带括号 ID，需在实现阶段验证精确 ID 选择并在 `models.md` 写明。**不**依赖 pi kit 的 `model` 参数（其正则拒绝 `[` `]`）。
- 多模型：`extraModelsJson` 允许同一 provider 下追加模型（如 `example/model-b`、`example/model-c`）；`defaultModelId` 选默认。多 provider（如 zai / zai-coding-cn）通过手工编辑 `models.json`（持久卷内）或后续扩展 kit 参数实现，文档给出示例。
- 默认选择写入 `settings.json`：`defaultProvider`、`defaultModel`、`defaultThinkingLevel`。
- 内置 Anthropic 凭据（pi kit）保留但不作为默认 provider；两套可共存。多 provider/多模型可在 `models.json` 中手工扩展（文档说明）。

### 5.4 能力基线（需求 2 与 4）

**Pi 内置配置**：

- `defaultTools`：`["read","bash","edit","write","grep","find","ls","+codemode","+tool_search"]`（补上 grep/find/ls；codemode 便于调用 MCP gateway 工具，tool_search 用于延迟加载的 MCP 工具）。
- `compaction.modelOverrides`：`<providerId>/<defaultModelId>` → `{ "reserveTokens": <最终值> }`（`compactionReserveTokens` 为空时按最终 `contextWindow` 的 25% 自动计算：1048576 → 262144，触发压缩于 786432，与 Claude Code 的 `CLAUDE_CODE_AUTO_COMPACT_WINDOW=786432` 一致；`keepRecentTokens` 用默认 20000）。
- `packages`（`packageProfile=baseline`，版本在实现时锁定为精确版本）：
  - `npm:pi-subagents` —— subagents / 后台委派 / 脚本化多代理工作流（并行 review、scout、实现）。
  - `git:github.com/obra/superpowers@v7.1.0` —— 上游 Superpowers（MIT）原生 Pi 包：15 个技能 + `using-superpowers` 引导扩展（与 Claude Code 7.0.2 等对齐；GitHub 不可达时可退回 `npm:@tsubus/pi-superpowers@7.0.2`）。
  - `npm:@narumitw/pi-plan-mode` —— Codex 风格 `/plan` 只读计划模式（需 Pi ≥0.80.6，当前 1.12.0 满足）。
  - `npm:@juicesharp/rpiv-todo` —— todo 工具与任务面板。
  - `npm:pi-web-access` —— web 搜索、URL 抓取、GitHub/PDF 提取（搜索服务商主机需按 5.2 额外放行或配置密钥）。
  - `npm:pi-lens` —— LSP / linter / 格式化 / 类型检查实时反馈（Node ≥22.19，当前 26.15.1 满足，镜像 24.24.0 亦满足；可在项目内按需禁用）。
  - `npm:pi-memory` —— 跨会话记忆（Markdown 存于 `~/.pi/agent/memory/`，随卷持久化；可选 qmd 语义搜索），对应 Claude Code 的 remember 插件。
  - `npm:@erichll/pi-statusline@0.11.1` —— Pi 原生底栏扩展：显示模型、thinking、context bar、cwd、git 分支/改动、输出速度、session 用量等（0 依赖；要求 Pi ≥1.4.0、Node ≥22.19，当前满足；配置在 `~/.pi/agent/extensions/pi-statusline/config.json`，随卷持久化；`/statusline` 实时预览与开关）。
- 工具链补充（install 钩子，见 5.2）：最新稳定版——Python 3.15.3（由 **Poetry** 管理：`poetry python install 3.15.3` + `poetry env use`；系统 `/usr/bin/python3` 3.13 保留）、Node.js 26.15.1 LTS（由 **fnm** 1.39.0 管理：`fnm install/default 26.15.1`；镜像 24.24.0 可作回退）、Rust 1.100.1（rustc/cargo/rustup + rust-analyzer/clippy/rustfmt）、Poetry 2.5.3、ruff 0.17.8、uv 0.14.0（可选）；npm 全局：`@alibaba-group/open-code-review@1.15.3`（`ocr` CLI）、`typescript@7.1.2`、`typescript-language-server@6.1.0`、`pyright@1.1.414`（含 `pyright-langserver`）。Go 语言服务器（gopls）不在基线，文档说明可选安装。
- **状态栏（已选基线）**：用户需要显示 git、速度等信息，采用 `@erichll/pi-statusline`（见上）。它只在 Pi TUI（`sbx run` 或 Orca terminal surface）可见，不进入 Orca chat（Orca chat 有自己的模型/上下文/状态展示）。kit 自带 `statusline/config.json` 默认模板（ASCII 图标、pipe 分隔、无需 Nerd Font；含 model/thinking/context/cwd/git/speed/usage）。回退：若 1.12.0 实测不兼容，退回 `pi-ccstatusline` + `ccstatusline@2.2.27`（复用现有状态栏布局；外部渲染器每 10s 刷新；布局在宿主目录，不在持久卷）或 Pi 内置底栏；其它可选 `@narumitw/pi-statusline`、`@sonht1109/agent-statusline`。
- 说明：`pi-subagents` 与 `pi-background-tasks` 功能重叠，只选前者；`@teelicht/pi-superagents`（Superpowers 工作流 + 模型分层）、权限系统、`pi-rewind`、浏览器/Playwright、review panel、`pi-ccstatusline` 等列为可选扩展，写入 `capabilities.md`。

**内置技能（kit 自带，Agent Skills 格式，`~/.pi/agent/skills/`）**：

| 技能 | 对应场景 | 内容 |
|---|---|---|
| `solution-design` | 需求分析与方案设计 | 澄清需求与约束 → 枚举方案与权衡 → 产出设计文档/ADR → 验证与风险 |
| `code-review` | code review | 读取 diff / PR（`gh pr diff`、`git diff`，可选 GitCode）与上下文 → 检查正确性/安全/兼容/测试 → 输出 `blocker/major/minor/nit`、证据（`file:line`）与建议 |
| `open-code-review` | code review | 封装 `ocr review --audience agent` / `ocr delegate` 流程（改编自上游 agent CLI 的 delegate/review 命令，Apache-2.0 署名） |
| `testing` | 开发与测试 | 制定测试计划、编写/运行测试、边界条件、报告命令与真实结果 |

- **Superpowers 技能**（随 `git:github.com/obra/superpowers@v7.1.0` 提供）：brainstorming、writing-plans、executing-plans、test-driven-development、systematic-debugging、verification-before-completion、requesting-code-review、receiving-code-review、using-git-worktrees、dispatching-parallel-agents、subagent-driven-development、finishing-a-development-branch、writing-skills、diagnosing-superpowers、using-superpowers。
- **共享技能库**（`~/.agents/skills`，由宿主 `sbx skills add` 管理）：基线推荐 `sbx skills add cloudflare/security-audit-skill`（MIT，`security-audit` 技能，常见 agent CLI 均已使用）；`sbx skills import` 可导入宿主共享技能目录，但非必需；不扫描其他 agent 配置目录，需要时从上游仓库添加。
- **提示模板**（`~/.pi/agent/prompts/`）：`design.md`（`/design`）、`review.md`（`/review`）、`test.md`（`/test`）；可选 `/simplify`（对应 Claude Code code-simplifier）。

**能力对照（基线目标）**：

| 能力 | Claude Code / Codex 等 | 本环境 Pi 基线 |
|---|---|---|
| 自定义模型网关 | env / config.toml / credentials | `models.json` + 代理注入凭据（已验证 `/v1` + 无括号模型 ID + 元数据） |
| 全局/项目指令 | CLAUDE.md / AGENTS.md | Pi `AGENTS.md`（全局 kit 注入 + 项目自动发现） |
| 基础工具 | Bash/Read/Edit/Write/Grep/Glob | read/bash/edit/write/grep/find/ls + codemode/tool_search |
| Subagents | Task / 多代理 | `pi-subagents` + Superpowers 工作流 + Orca workers |
| Plan mode | 内置 plan mode | `@narumitw/pi-plan-mode` + `solution-design` + Superpowers writing-plans |
| Todo | TodoWrite | `@juicesharp/rpiv-todo` |
| Web | WebSearch/WebFetch | `pi-web-access`（网络策略按需放行） |
| LSP/lint | TS/Pyright/gopls/rust-analyzer LSP 插件 | `pi-lens` + TS/Pyright/rust-analyzer 语言服务器 + `ruff`（Go 可选） |
| 技能/插件 | plugins / skills / 其他 agent skills | Pi packages（含 Superpowers）+ kit 技能 + 共享技能库（security-audit） |
| 代码审查 | code-review / open-code-review / claude-security | `code-review` 技能 + `ocr` CLI + `open-code-review` 技能 + `security-audit`（claude-security 的托管功能不移植） |
| 记忆 | remember 插件（`.remember/`） | `pi-memory`（`~/.pi/agent/memory/`，随卷持久化）；可选读取 `.remember/remember.md` |
| MCP | 内置 MCP / playwright MCP | Pi 内置 MCP + Docker MCP gateway（已预注册）；Playwright MCP 可选 |
| Hooks/状态 | Orca hooks / 插件 hooks / 状态栏工具 | Pi extensions + Orca 托管扩展（Superpowers 引导扩展）+ `@erichll/pi-statusline`（TUI 底栏：git/context/speed/usage） |
| 权限/隔离 | 审批模式 / 沙箱 | Docker Sandboxes 边界 + 网络白名单（Pi 无审批；权限扩展可选） |
| 会话 | resume/fork/compact | Pi session tree/fork/clone/compaction + Orca + 卷持久化 |
| Python/venv | 全局 agent 规则（CLAUDE.md） | 适配后的全局 AGENTS.md + Python 3.15.3/Poetry 2.5.3/uv/pipx |
| Rust | 无默认（需自装） | rustc/cargo/rustup 1.100.1 + rust-analyzer/clippy/rustfmt + crates.io 放行 |
| Orca 管理 | chat/terminal/worktree | 同一套 Orca SSH/relay/RPC 流程 |

### 5.5 全局配置与工具链（需求 3）

- **全局 AGENTS.md**（`agent-context@2` inline 内容）：
  - 适配全局 agent 规则（`CLAUDE.md`）中的 Python 规则：禁止裸 `pip install` / `pip3 install` / `python -m pip install`；禁止 `pip install --user`、conda 绕过；项目有 `pyproject.toml` → `poetry add` / `poetry install`；无 → `poetry init`（非交互）→ `poetry add`；运行用 `poetry run ...`；长交互用 `poetry shell`；CLI 工具用 `pipx install`。
  - 环境事实（替换原宿主环境说明）：Python 默认版本/环境管理用 **Poetry**（`poetry python install 3.15.3`、`poetry env use`、`poetry install`、`poetry run`；项目 `.venv` 在 workspace 内；系统 `/usr/bin/python3` 3.13 保留）；Poetry 2.5.3 由 pipx 装在 `~/.local/bin`；`ruff` 0.17.8、`uv` 0.14.0（可选）可用；Node.js 默认版本管理用 **fnm** 1.39.0（默认 26.15.1；`fnm install/use/default`，支持 `.node-version`/`.nvmrc`）；Rust 1.100.1（`~/.cargo/bin`）；无 conda；monorepo 各子项目独立 `pyproject.toml`。
  - 通用约定（本方案新增，标注为约定）：不打印/复制/提交密钥；网关密钥是代理占位符；大改动先给方案/计划再实现；测试要真实运行并报告结果；review 使用 `code-review` 技能或 `/review`；若项目存在 `.remember/remember.md`（Claude Code remember 插件）先读取作为上次会话交接。
- **工具链**：Python 3.15.3（Poetry 管理）+ venv + pip + `python3-dev` + `pkg-config` + `libffi-dev` + `libssl-dev` + pipx + uv 0.14.0（可选）+ Poetry 2.5.3 + `ruff` 0.17.8 + `build-essential` + `xz-utils`；Node.js 26.15.1 LTS（fnm 1.39.0 管理，node/npm/npx/corepack）；Rust 1.100.1（rustc/cargo/rustup/rust-analyzer/clippy/rustfmt）；npm 全局安装 `@alibaba-group/open-code-review@1.15.3`（`ocr`）、`typescript@7.1.2`、`typescript-language-server@6.1.0`、`pyright@1.1.414`（含 `pyright-langserver`）；PATH（`~/.local/bin`、`~/.cargo/bin`、fnm 默认 alias bin）与 Python 环境变量通过 `/etc/sandbox-persistent.sh` 持久化（跨启停有效；`sbx rm` 后由 install 钩子重建）。
- **Python 项目开发补充**：
  - 默认版本/环境管理使用 **Poetry**：`poetry python install 3.15.3`（Poetry 2.5.3 实验特性，从 Python Standalone Builds 下载）后，在项目内 `poetry env use 3.15.3`（或 `poetry env use python3` 用系统 3.13）创建 `.venv`；`poetry add/install/run` 管理依赖与运行；`POETRY_VIRTUALENVS_IN_PROJECT=true` 使 `.venv` 落在 workspace 内随宿主持久化。若 `poetry python install` 不可用/失败，回退 `uv python install 3.15.3` + `poetry env use "$(uv python find 3.15.3)"`（uv 仅作解释器来源，不是默认工作流）；不使用 conda。
  - 项目依赖一律在项目 `.venv`；`PIP_REQUIRE_VIRTUALENV=true` 让裸 `pip install` 失败；`poetry run` 与 venv 内 `pip` 正常。
  - 常见需源码构建时的系统库（按需 `sudo apt-get install -y`）：`libpq-dev`（psycopg2）、`libxml2-dev` `libxslt1-dev`（lxml）、`libjpeg-dev` `zlib1g-dev`（Pillow）、`libmagic1`/`libmagic-dev`、`cmake`、`xz-utils`、`sqlite3`；测试用服务可用沙箱内 Docker（`docker run postgres/redis`，Docker Hub 已放行）或 apt 安装 `postgresql-client`/`redis-tools`。
  - 可选镜像源：在 `/etc/sandbox-persistent.sh` 或项目配置中设置 `PIP_INDEX_URL`/`UV_INDEX_URL`/Poetry source；使用镜像主机需 `sbx policy allow network --sandbox <name> <mirror-host>`。
  - `~/.local`（pipx 工具、Poetry 管理的 Python 解释器）、`~/.local/share/fnm`（Node 版本）不在持久卷内，`sbx rm` 后由 install 钩子重装 `poetry`/`ruff`/Python/Node；用户自行安装的工具需重建后重装（或按需手工安装）。
- **Node.js 开发补充**：
  - 默认版本管理使用 **fnm** 1.39.0（`~/.local/share/fnm`）：`fnm install <version>`、`fnm use <version>`、`fnm default <version>`、`fnm list`；默认 26.15.1；项目可用 `.node-version`/`.nvmrc` + `fnm use` 切换；`node`/`npm`/`npx`/`corepack` 来自 fnm 默认 alias。
  - 全局 npm 工具装在 `/usr/local/share/npm-global`（agent 所有）；pnpm/yarn 可用 `corepack enable` 或 `npm install -g` 安装（npm/yarnpkg 已放行）；若 Pi 1.12.0 在 Node 26 下异常，回退 `fnm default 24.24.0`（镜像版本），Node 26 以 `fnm use 26.15.1`/`node26` 暴露。
- **Rust 开发补充**：
  - 基线：rustup 1.100.1（`--profile minimal`）+ `rust-analyzer`、`clippy`、`rustfmt`；`~/.cargo/bin` 在持久化 PATH 中；`cargo build/test/clippy/fmt` 可用；`rust-analyzer` 供 `pi-lens` 发现。
  - 依赖：crates.io / index.crates.io / static.crates.io 已被全局策略放行；`libssl-dev`、`pkg-config`、`build-essential` 已装，满足常见 `*-sys` crate 链接需求；其他系统库按需 `apt-get install`。
  - 版本管理：`rustup toolchain install <version>` / `rustup default <version>`；`cargo install` 的工具在 `~/.cargo/bin`，不跨 `sbx rm`；长期保留写入 kit 钩子或 companion mixin。
- **默认语言支持范围与动态补充**：
  - 基线一等支持：**Python**（Poetry 管理：3.15.3 + Poetry 2.5.3/ruff/pyright + python3-dev；系统 3.13 保留）、**JavaScript/TypeScript**（fnm 管理：Node.js 26.15.1 LTS + npm/npx/corepack + TypeScript 7.1.2 + typescript-language-server 6.1.0 + pi-lens）、**Rust**（1.100.1 + cargo/rust-analyzer/clippy/rustfmt）、**Shell**（bash/sh + git/gh/rg/fd/jq/curl/make）、**C/C++**（gcc/g++/make，来自 `build-essential`；clang/cmake 按需）。
  - 未预装但可动态补充：Go（最新稳定 1.27.5；DHI 有 `golang-1.26`）、Java/Kotlin（最新 LTS 25，特性版 27.0.1；apt `default-jdk-headless`）、Ruby（4.0.10）、PHP（8.6.1）、.NET/C#（11.0.1）、Elixir/Erlang、Dart/Flutter、Swift 等。沙箱是 Debian 13 + 免密 sudo + 沙箱内 Docker；apt 源（Debian trixie + DHI，DHI 提供版本化工具链如 `golang-1.26`、`python-3.14`）与常见包仓库（npm、PyPI、Go proxy/sum、crates.io、RubyGems、Packagist、pub.dev、Hex、rustup/static.rust-lang.org、Docker Hub）已被全局策略放行；**Maven Central（repo1.maven.org）、NuGet（api.nuget.org）、Swift（download.swift.org）默认被拒**，需 `sbx policy allow network --sandbox <name> <host>`（或写入 kit 的 network allow）。
  - 动态安装方式：`sudo apt-get update && sudo apt-get install -y <pkg>`；`npm install -g`；`pipx install` / `uv tool install`；`go install ...@latest`；`rustup` / `cargo install`；`gem install`；`composer`；`dotnet` 等。安装后把语言服务器放到 PATH，`pi-lens` 会自动发现（如 `gopls`、`rust-analyzer`、`clangd`、`jdtls`、`solargraph`、`intelephense`）。
  - 持久化边界：沙箱内动态安装跨 `sbx stop/start` 保留，但 `sbx rm` 后丢失（项目依赖在 workspace 内的 `.venv`/`node_modules`/`go.sum`/`Cargo.toml` 等随宿主保留）；要长期固化，把包与语言服务器加入 `install-system.sh`/`install-agent.sh` 或新增 companion mixin，并在 `pi-env.yaml` 的 network allow 中加对应主机。
  - 版本管理：Python 用 **Poetry**（`poetry python install <version>`、`poetry env use <version>`；回退 `uv python install` + `poetry env use <path>`）；Node 用 **fnm**（`fnm install/use/default`，`.node-version`/`.nvmrc`；pnpm/yarn 用 corepack 或 npm）；Go/Rust/Java 用 apt/DHI 或官方安装器；不使用 conda。项目级工具链（`go.mod`、`Cargo.toml`、`package.json`、`Gemfile` 等）由项目自身管理，Pi 可按需在沙箱内安装。
  - AGENTS.md 全局规则中写明：其他语言按项目工具链安装；被网络策略阻止时请用户执行 `sbx policy allow network --sandbox <name> <host>`；系统级安装若需长期保留应写入 kit。
- **MCP**：pi kit 在创建期注册 `mcp-gateway`；`~/.pi/agent/mcp.json` 位于持久卷内；新增服务器：`pi mcp add ...`（Pi 原生）或 `sbx mcp add ...` + 加载到沙箱（文档给出两种方式）；Playwright MCP（`npx -y @playwright/mcp@latest`）作为可选浏览器测试能力，需放行对应主机并安装 Chromium。
- **git/gh**：沿用沙箱自带的宿主 git 配置与代理注入的 GitHub 认证；不复制宿主密钥。GitCode 相关工作可选安装宿主同款 `gitcode` CLI（文档说明；不默认）。
- **设置项**：`defaultProjectTrust: always` 保留；`enableAnalytics` 保持默认 false；`retry` 默认；网关慢时文档说明调 `httpIdleTimeoutMs`；可选在 `/etc/sandbox-persistent.sh` 设 `PI_SKIP_VERSION_CHECK=1`（对应 Claude Code 的 `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`，减少 pi.dev 版本检查）。

### 5.6 会话持久化

- 卷 `/home/agent/.pi/agent`（2g）保留：`sessions/`、`extensions/`（含 Orca 托管扩展）、Pi 包与用户状态。
- 同名重建：`sbx rm <name>` 后 `sbx run ... --name <name> --kit ./sbx/pi-env ...` 会挂回卷；Orca 的 resume 句柄（会话文件路径）仍有效。
- 不同名重建不共享卷；文档说明迁移方法（`sbx cp` 导出会话或保持同名）。
- `sbx volume ls --sandbox <name>` 检查保留卷；文档说明清理方式。

### 5.7 Orca 对接（需求 5）

宿主机一次性：

1. `sbx setup ssh`（写托管 SSH 配置）。
2. 创建沙箱：`sbx run -d sbx/pi:latest --name <name> --kit ./sbx/pi-env --kit-arg ... <workspace>`（`-d` 不打开 Pi TUI，由 Orca 启动 `pi --mode rpc`；需要交互时 `sbx run --name <name>` 或 `sbx exec <name> -- pi`）。
3. Orca → Settings → SSH → Add Target：Host `<name>.sbx`，Username `_default_user_`，端口默认，Identity 留空；Test → Save。
4. 创建 worktree，在 “Run on” 选择该沙箱目标（首次连接安装 relay）。
5. 验证：
   - `orca agent installed --worktree <selector> --json` 含 `pi`；
   - `orca agent models --agent pi --worktree <selector> --json` 含 `<providerId>/<modelId>`；
   - `orca agent launch --agent pi --worktree <selector> --model <providerId>/<modelId> --effort high --prompt ... --json` 成功（chat 与 terminal 两种 surface）；
   - `orca agent read/send/wait` 正常。

设计约束：

- **SSH 目标是 GUI-only 步骤**：Orca 1.4.x 的 CLI 没有添加 SSH 目标的命令（`orca host` 只有 `list`/`rm`/`name`）；`Settings → SSH → Add Target` 与首次 worktree 的 “Run on” 必须由人在 Orca GUI 完成，文档与 AI Agent 手册将其标为人工检查点。
- 不预置与 Orca 托管扩展同名的文件（kit 的 `extensions/` 默认为空）。
- 使用直接挂载（默认，不用 `--clone`）：Orca 在沙箱内自行管理 git worktree。
- `build-essential` 在创建期装好，确保 Orca 远程终端可用；`doctor` 检查 `g++ --version`。
- 沙箱停止后 Orca 连接若无法自动拉起，先 `sbx start <name>`；文档写明并实测。
- 模型 ID 含 `[` `]` 时验证 Orca 的 `--model provider/id` 与 Pi 模型匹配行为（5.3 同一风险）。

### 5.8 宿主机准备脚本与 AI Agent 可复现（需求 6）

**脚本**（薄封装，不替代 `sbx`；不打印/不把密钥放 argv）：

- `scripts/sbx/pi-sbx.sh`（macOS/Linux）与 `scripts/sbx/pi-sbx.ps1`（Windows）提供一致子命令：
  - `prepare`：检查平台与 `sbx`；未安装时打印对应平台安装命令（brew / winget / apt，可加 `--install` 执行）；检查登录（`sbx login`）；执行 `sbx setup ssh`；推荐执行 `sbx skills add cloudflare/security-audit-skill`（共享技能库；可用 `--skip-skills` 跳过）；提示设置网关 secret（隐藏输入或 stdin；默认读取/写入 `<apiKeyEnv>`，可对齐 `CUSTOM_GATEWAY_API_KEY`）。
  - `create --name <name> --workspace <path> --gateway-host <host> [--gateway-port 443] --gateway-url <url> --model-id <id> [--api openai-completions] [--kit-arg ...]`：校验参数与 secret 是否存在，执行 `sbx run -d sbx/pi:latest --name <name> --kit <kit-dir> --kit-arg ... <workspace>`，输出 Orca 目标信息（`<name>.sbx` / `_default_user_`）。
  - `doctor --name <name>`：检查沙箱存在、`pi`/`g++`/`python3`/`poetry`/`uv` 版本、`pi list`、`pi mcp list`、`pi --list-models` 含目标模型、`sbx policy check network --sandbox <name> <gatewayHost>:<gatewayPort>`、卷存在、`.pi-env.json` 元数据来源、Orca 目标提示；失败返回非零。
  - `set-secret --gateway-host <host> [--api-key-env PI_GATEWAY_API_KEY]`：隐藏输入后调用 `sbx secret set-custom --host ... --env <apiKeyEnv> --value-stdin`（可选 `--sandbox <name>`；`<apiKeyEnv>` 需与 kit 参数一致，默认 `PI_GATEWAY_API_KEY`，可设为 `CUSTOM_GATEWAY_API_KEY`）。
  - `allow-host --name <name> <host>`：调用 `sbx policy allow network --sandbox <name> <host>`（web 搜索等按需放行）。
  - `rm --name <name>`：确认后 `sbx rm`，提示卷保留与清理方法。
  - 所有子命令支持 `--dry-run`：只打印将执行的命令、影响与撤销方式，不执行；实际执行写操作前需确认（`--yes` 用于已审核的自动化流程）。
- 脚本不自动安装软件（除非显式 `--install`），不处理密钥明文，输出简洁、诊断信息清晰。

**密钥来源契约（本方案决定）**：

- 网关 API key 始终由人提供：通过 `set-secret` 的隐藏交互输入，或由人预先把 key 放进宿主机环境变量（默认 `PI_GATEWAY_API_KEY`，可设为 `CUSTOM_GATEWAY_API_KEY`）后由脚本以 stdin 传给 `sbx secret set-custom`（脚本不回显、不写文件、不放进 argv）。
- AI Agent 不接触明文 key：无人值守流程假定人已预先设置 secret；AI Agent 只用 `sbx secret ls --host <host> --env-name <apiKeyEnv>` 检查是否存在，并在 `create`/`doctor` 中依赖这一检查。若 secret 不存在，AI Agent 停下并请人执行 `set-secret`。
- 文档与手册明确：不得把 key 写入仓库、kit 参数、命令行参数、日志或会话记录。

**AI Agent 可复现**：

- `docs/pi-sbx/ai-agent-runbook.md` 按顺序给出：前置检查命令与期望输出 → 安装/登录/SSH/secret → 创建沙箱 → `doctor` 验证 → Orca 对接 → 失败分支（每条检查失败时的下一步）。
- 所有步骤可用非交互方式执行（密钥走 stdin/隐藏提示；kit 凭据不依赖交互审批——自定义网关用 `sbx secret set-custom`，无 kit credential binding 需批准）；Orca 的 SSH 目标与首次 “Run on” 是唯一人工 GUI 检查点，手册中显式标注。
- 每条命令都附：作用、修改/产生的状态（文件、沙箱、卷、网络规则、secret）、撤销或清理方式；手册开头说明“先读影响再执行”。
- 文档明确禁止项：不把密钥写入命令行/文件/日志；不改宿主其他 agent 配置目录；不 `--network "**"`；不挂载宿主 `~/.pi`。
- 平台差异集中在 `setup.md` 与脚本的 OS 分支；沙箱内步骤统一。

### 5.9 文档清单

- `docs/pi-sbx/README.md`：用途、架构图（宿主机 → sbx → 沙箱 → Pi → Orca）、快速开始、目录索引。
- `docs/pi-sbx/setup.md`：macOS（Homebrew）、Windows（WinGet + Windows Hypervisor Platform）、Linux（Ubuntu 24.04 + KVM）安装 `sbx`、登录、`sbx setup ssh`、验证命令。
- `docs/pi-sbx/models.md`：`models.json` 字段、kit 参数（含 `api` 形态、`/v1` 与其它 URL 路径/端口、按环境配置、`apiKeyEnv`/`authHeader`/`extraModelsJson`/`thinkingLevelMapJson`）、已验证示例值（1048576/393216/text+image/low-medium-high）、自动探测 `contextWindow`/`maxTokens`/`reasoning` 与显式覆盖、secret 设置、网络放行、`compat`、模型 ID 注意事项（`/v1` 无括号 vs `/compatible` `[1m]`）、多模型/多 provider 示例、401/403 排错。
- `docs/pi-sbx/capabilities.md`：基线包/技能/模板（含 Superpowers、pi-memory、OCR、security-audit、语言服务器、`@erichll/pi-statusline`）、与其他 agent CLI 的能力对照表、如何增删包（`pi install/remove`、`settings.json` `packages`）、状态栏配置（`~/.pi/agent/extensions/pi-statusline/config.json`、`/statusline`；回退 `pi-ccstatusline`）、可选扩展（`@teelicht/pi-superagents`、claude-security 托管功能、understand-anything、claude-md-management、frontend-design、playground、权限系统、Playwright MCP、GitCode CLI 等）。
- `docs/pi-sbx/global-config.md`：全局 AGENTS.md 内容与修改方法、Python/Poetry/uv/pipx、PATH 持久化、MCP、环境变量。
- `docs/pi-sbx/orca.md`：SSH 目标（GUI-only 人工步骤）、Run on、模型/effort、会话恢复、托管扩展、排错（host picker、node-pty、resume 失败）。
- `docs/pi-sbx/operations.md`：创建/启停/删除/重建、卷、`sbx cp`、更新 kit/镜像、备份迁移、安全说明。
- `docs/pi-sbx/troubleshooting.md`：网关 401/403/超时、DNS/网络策略、apt/npm/pipx 失败、`pi list` 包加载失败、Orca 未发现 pi、终端起不来、模型列表为空。
- `docs/pi-sbx/ai-agent-runbook.md`：见 5.8。
- **命令影响说明**：所有文档中的每条命令都按“命令 / 作用 / 影响（创建或修改什么）/ 撤销或清理方式”呈现；`setup.md`、`operations.md`、`orca.md`、`ai-agent-runbook.md` 以表格列出宿主机写操作及其影响。
- 每篇文档标注验证过的 `sbx` 版本、kit 版本与日期；不含真实密钥/网关凭据。

### 5.10 安全模型

- 隔离边界是 Docker Sandboxes；Pi 无工具审批，因此默认不加审批扩展，靠沙箱 + 网络白名单 + 凭据代理。
- 真实网关 key 只在宿主机 secret store；沙箱内仅占位符；`models.json` 不写字面密钥；`gatewayBaseUrl` 默认强制 HTTPS（`allowInsecureHttp=true` 为显式例外，需宿主机设置 `secret.allowPlaintextHTTP` 并自担风险）。
- 多环境 key：同一宿主机不同环境可用 `sbx secret set-custom --sandbox <name>` 做沙箱级 secret；全局 secret 仅用于共享同一 key 的场景。
- 网络最小放行：kit 只加网关 + 包管理器 + 探测所需网关；额外主机按需 `sbx policy allow network`（可用 `--sandbox` 限定）；禁止 `**`。
- kit 参数对沙箱与历史可见：禁止放入密钥；密钥只经宿主机隐藏输入/stdin 进入 secret store。
- 不挂载宿主 `~/.pi` 或其他 agent 配置目录；共享技能库默认 readonly。
- 第三方 Pi 包/技能会执行代码：版本锁定、来源审查；`defaultProjectTrust: always` 在沙箱内可接受，但文档说明不要用于不受信仓库的宿主机场景。
- 持久卷可能含会话与敏感内容：文档说明 `sbx volume ls`、清理与迁移注意。
- **执行前审核**：实现/验证阶段对宿主机的写操作先向用户提交命令清单与影响（见附录 A），获批后执行；只读检查可直接执行。

### 5.11 补充项（需求 4 的“未识别内容”）

- 镜像无 Python / 编译器：补 python3、venv、pip、pipx、uv、Poetry、`build-essential`；Python 项目开发再补 `python3-dev`、`pkg-config`、`libffi-dev`、`libssl-dev`，并用 `PIP_REQUIRE_VIRTUALENV=true` + `POETRY_VIRTUALENVS_IN_PROJECT=true` 固化“项目 `.venv`、禁止全局 pip”的规则；Python 版本由 Poetry 管理（`poetry python install`；回退 uv）；Node 版本由 fnm 管理；常见系统库/测试服务/镜像源按需安装或放行。
- 全局网络策略默认拒绝网关域名：kit 声明放行；`deb.debian.org:80` 全局拒绝需 kit 的 `install.allow`。
- 自定义 secret 本地最小长度 8、仅 HTTPS 注入、默认头列表；非 `Authorization` 头需显式 `--header`；同一宿主机多环境可用 `--sandbox` 作用域。
- 模型元数据自动探测（`/models`）与显式参数优先级；探测失败的回退与 `doctor` 提示；不同 `api` 形态的认证头差异。
- 按部署环境区分配置（URL / 模型 ID / API 形态 / key）；推荐不入库的环境参数文件与 `--kit-args-file`。
- 来自其他 agent CLI 能力基线的补充：Superpowers 技能与引导（两边都装）、`security-audit` 技能、Open Code Review（`ocr` CLI + 技能）、跨会话记忆（`pi-memory`，对应 remember）、TS/Pyright LSP 语言服务器与 `ruff`、多模型（`example/model-b`、`example/model-c`）与 `reasoningEfforts` 映射、`.remember/remember.md` 交接、状态栏（已选 `@erichll/pi-statusline` 显示 git/context/speed/usage，TUI-only；回退 `pi-ccstatusline`）、Playwright MCP 可选、GitCode CLI 可选；其他 agent CLI 的上下文/会话恢复由 Pi `/session` + Orca + 卷覆盖，子代理由 pi-subagents + Orca workers 覆盖。
- 其他编程语言：默认 Python 3.15.3（**Poetry** 管理版本/环境）/ JS-TS（**fnm** 管理，Node 26.15.1）/ Rust 1.100.1 / Shell / C-C++；其他语言在沙箱内动态安装（apt/DHI/npm/pipx/go/rustup/gem/composer/dotnet/Docker；最新稳定：Go 1.27.5、Java LTS 25、Ruby 4.0.10、PHP 8.6.1、.NET 11.0.1），Maven/NuGet/Swift 需额外 `sbx policy allow network`；动态安装不跨 `sbx rm`，长期固化写入 kit 钩子或 companion mixin；语言服务器由 pi-lens 自动发现。
- Orca SSH 目标添加是 GUI-only 人工步骤（CLI 无命令）；首次 “Run on” 同为人工步骤。
- 每条文档命令附影响与撤销方式；宿主机写操作执行前需用户审核（附录 A）。
- pi kit 无条件重写 `settings.json` 与 `model` 参数正则限制：kit 用 `requires: ["pi"]` 保证顺序并自行写模型参数。
- Orca 托管扩展、resume 会话路径、`PI_CODING_AGENT_DIR`、MCP 路径 `~/.pi/agent/mcp.json`、`--model`/`--effort` 映射、host picker 不列 `*.sbx`、remote terminal 编译依赖。
- 会话持久化与 `sbx/pi-sessions` 冲突：改用自有 `volume@1`。
- MCP gateway 预注册与 `codemode`/`tool_search` 启用；MCP 工具延迟加载。
- 1M 上下文压缩阈值设置；`defaultTools` 补齐 grep/find/ls。
- Pi 包在创建期安装的耗时与失败容忍；npm registry 在 install 阶段放行。
- 跨平台：Windows Hypervisor Platform、Ubuntu KVM、PowerShell 脚本、Windows 路径与 `orca.exe`、WSL 注意事项。
- 可观测/排错：`sbx diagnose`、`sbx policy log`、`sbx policy check network`、`pi --list-models`、`pi mcp list`、`pi list`、会话 JSONL、`orca agent models/installed`。
- 资源：`--cpus` / `--memory`、卷大小；首次创建 apt/pipx/npm 安装耗时说明。
- 更新：`sbx/pi` 镜像摘要/标签固定；沙箱内 `pi update` 不跨重建保留（镜像自带版本）；升级走重建。
- 可选能力：浏览器/Playwright MCP、权限扩展、review panel、GitCode CLI、`@teelicht/pi-superagents`、claude-security 托管功能、understand-anything、claude-md-management、frontend-design、playground、Go/Rust 语言服务器。

## 6. 验证计划

**审核门（用户要求）**：实现/验证阶段，任何**宿主机写操作**（`sbx setup ssh`、`sbx secret set-custom`、`sbx run/create/rm`、`sbx policy allow`、`sbx volume rm`、Orca GUI 变更等）执行前，先把确切命令、参数、影响与撤销方式发给用户审核，获批后再执行；只读检查（`sbx --help`、`sbx ls`、`sbx policy check`、`sbx inspect`、`sbx kit validate --offline` 等）可直接执行。通用影响说明见附录 A。

**验证模式**：没有可用 API key 时，完成静态与 kit 级验证（第 1、2 条与沙箱创建后的非模型检查）；真实模型调用、Orca 端到端作为用户参与/授权的验收检查点。有 key 时（通过隐藏输入或宿主机环境变量提供，用户同意发少量测试请求）执行完整验证。

1. **Kit 校验**：`sbx kit validate ./sbx/pi-env --kit-arg ...`；`sbx kit inspect ./sbx/pi-env --resolved --format yaml`；确认参数展开、能力配置、`requires` 通过。
2. **最小机制测试**（实现前）：用测试 kit 验证 install 钩子顺序（pi 先、本 kit 后）、`volume@1` 挂载与属主、`agent-context@2` inline 是否出现在 `/home/agent/.pi/agent/AGENTS.md`、本地源 kit 构建是否需要宿主机 Docker。
3. **创建**：`sbx run -d sbx/pi:latest --name pi-env-test --kit ./sbx/pi-env --kit-arg ... <tmp workspace>`；`sbx inspect` 显示 kit、卷、网络策略；`sbx ls` 状态正常。
4. **沙箱内**：`pi --version`、`g++ --version`、`python3 --version`、`poetry --version`、`uv --version`、`ruff --version`、`ocr --version`、`typescript-language-server --version`、`pyright --version`、`pi list`（含 pi-subagents、superpowers、plan-mode、rpiv-todo、pi-web-access、pi-lens、pi-memory、@erichll/pi-statusline）、`pi mcp list`、`pi --list-models`（含 `<providerId>/<modelId>` 及额外模型、探测到的 context/max-out/thinking）、`ls ~/.agents/skills`（security-audit）；检查 `settings.json`、`models.json`、`.pi-env.json`、`AGENTS.md`、`skills/`、`prompts/`、`extensions/pi-statusline/config.json`。
5. **元数据与覆盖**：分别用「无显式参数（探测或回退）」「显式 `contextWindow`/`maxTokens`/`reasoning`/`input`/`thinkingLevelMapJson` 参数」创建，确认 `.pi-env.json` 的来源标注、`pi --list-models` 结果与思考级别；确认 `compactionReserveTokens` 自动值（1048576→262144）或显式值生效；用 `extraModelsJson` 验证多模型出现在 `pi --list-models` 且 `defaultModelId` 选中正确默认。
6. **模型调用**（需 key 与用户授权）：`sbx exec <name> -- pi -p "Reply with the word hello."` 成功（计入网关用量）；确认 `env` 中只有占位符、真实 key 不在沙箱（不打印真实值，用长度/哈希比较）。
7. **网络与凭据**：`sbx policy check network --sandbox <name> <gatewayHost>:<gatewayPort>` Allowed；未放行域名 Denied；缺 secret 时 401 行为符合预期；`allowInsecureHttp=false` 时 `http://` baseUrl 被拒绝。
8. **能力冒烟**：Superpowers 引导与技能（`/skill:brainstorming` 或触发）、plan mode（`/plan`）、todo、subagent、`/review` 与 `code-review` 技能、`ocr review --audience agent`、`security-audit` 技能可见、`/design`、`/test`、`pi-memory` 工具写入/读取、`@erichll/pi-statusline`（TUI 底栏显示 model/thinking/context bar/cwd/git 分支与改动/speed/session 用量；`/statusline` 可切换与预览；ASCII 图标在无 Nerd Font 终端可读；Orca chat 不显示属预期）、web fetch 放行域名；分别在 TUI 与 RPC（Orca chat）下验证。
9. **Python / Node / Rust 版本与冒烟**：确认 `poetry --version` 2.5.3、`ruff --version` 0.17.8、`poetry python list` 含 3.15.3、`poetry env use 3.15.3` 可用、`/usr/bin/python3 --version` 3.13、`node --version` v26.15.1（由 fnm 管理：`fnm --version`、`fnm list`、`fnm default`）、`pi --version` 在 Node 26 下正常、`rustc --version` 1.100.1、`cargo --version`、`rust-analyzer --version`、`cargo clippy --version`、`rustfmt --version`。在 workspace 内建临时 Poetry 项目（`poetry init -n`、`poetry add pytest` 或写 `pyproject.toml` 后 `poetry install`、`poetry run python -c ...`、`poetry run pytest`），确认 `.venv` 落在项目目录、`PIP_REQUIRE_VIRTUALENV=true` 使裸 `pip install` 失败而 venv 内 `pip`/`poetry run pip` 正常、`python3 -m venv` 正常、`ruff`/`pyright`（含 `pyright-langserver`）可用；建临时 Rust 项目（`cargo init --name smoke`、`cargo check`、`cargo test`、`cargo clippy -- -D warnings`、`cargo fmt --check`）通过；验证 `fnm use 26.15.1` 与 `.node-version` 行为（`fnm use` 后 `node --version`）；可选验证 `uv python install 3.12` 与按需 `apt-get install libpq-dev`。
10. **其他语言动态补充（可选）**：选一个未预装语言验证动态安装（如 Go 1.27.5：DHI `golang-1.26` 或官方包 → `go version` → `go install golang.org/x/tools/gopls@latest` → `gopls version`）；确认 Maven/NuGet/Swift 主机默认被拒，按文档 `sbx policy allow network --sandbox <name> <host>` 后可访问；确认动态安装在 `sbx stop/start` 后保留、`sbx rm` 后丢失，并记录到 `global-config.md`/`capabilities.md`。
11. **持久化**：创建会话 → `sbx stop/start` → `--continue`/Orca resume；`sbx rm` → 同名重建 → 会话与 Orca 扩展仍在。
12. **Orca 端到端**（GUI 步骤人工检查点）：`sbx setup ssh` → SSH 目标 Test → worktree Run on → `orca agent installed/models/launch/read/send`；chat 与 terminal 两种 surface；远程终端可启动（`g++`）。
13. **跨平台**：Windows/Linux 无实机时，按文档核对命令、PowerShell 语法检查（如可用 `pwsh`）、脚本 `--dry-run` 干跑；文档标注未实机验证项。
14. **文档核对**：所有命令与 `sbx --help` v0.57.0 一致；每条命令有影响/撤销说明；无密钥示例；`doctor` 覆盖全部关键检查。

## 7. 风险与未决项（实现阶段先验证）

1. **install 钩子顺序**：`requires: ["pi"]` 是否保证 pi 的 install 钩子先于本 kit；若不成立，回退到 `--kit-arg model=` + 只合并其余键。
2. **本地源 kit 构建**：`build:` + 资产目录是否需要宿主机 Docker；`sbx kit builder` 是否在所有平台可用；否则退回声明式-only + 内联 files。
3. **Pi 包在 1.12.0 + RPC 模式下的兼容性**：`pi-subagents`、`git:github.com/obra/superpowers@v7.1.0`（引导扩展 + 15 技能）、`@narumitw/pi-plan-mode`（extension UI 对话）、`rpiv-todo`、`pi-web-access`、`pi-lens`、`pi-memory`、`@erichll/pi-statusline`（要求 Pi ≥1.4.0，需在 1.12.0 验证 TUI 底栏与 `/statusline`；只在 TUI 生效）是否都能加载并在 Orca chat 中工作；不兼容则降级为技能/提示模板、回退 `pi-ccstatusline`/内置底栏并记录。
4. **模型 ID 与多模型**：`/v1` 无括号 `example/model-a` 已验证；仍需验证 Pi `--list-models`、`defaultModel`、Orca `--model provider/id` 与 `extraModelsJson` 模型的选择；若某环境只有带括号 ID，需验证精确 ID 路径。
5. **网关元数据探测**：`/models` 可能不返回 `contextWindow`/`maxTokens`/`reasoning`，或字段名不同；需用真实网关验证提取规则，并确认显式参数覆盖路径与 `doctor` 提示；`api` 非 OpenAI 兼容形态默认不探测；`thinkingLevelMapJson` 与 其他 agent CLI 的 `reasoningEfforts`（low/medium/high）是否被网关接受需实测。
6. **网关兼容字段**：`openai-completions` 等形态下工具调用、流式 usage、reasoning/thinking 字段是否需要 `compat`；用真实网关验证后固化；Anthropic `/compatible` + `[1m]` + `authHeader`/`x-api-key` 路径需验证。
7. **`agent-context@2` inline 与 pi kit 的 `AGENTS.md` 合并结果**；若不合并，改用 `APPEND_SYSTEM.md` 或 install 钩子追加并验证 Pi 读取。
8. **`sbx secret set-custom` 占位符 env 在 install 钩子与 Orca 启动的 `pi --mode rpc` 进程中的可见性**（容器环境应继承，需实测；install 钩子需在 `env:` 中声明该变量）。
9. **新增工具链与技能**：`ocr` CLI、TS/Pyright 语言服务器、`ruff`、`pi-memory` 在沙箱内安装耗时与运行；`sbx skills add cloudflare/security-audit-skill` 在共享技能库的可见性与版本更新；Superpowers 技能在 Pi 下的工具名适配（subagent/todo/plan）需冒烟。
10. **Python / Node / Rust 版本**：`poetry python install 3.15.3` 为实验特性（失败则回退 `uv python install 3.15.3` + `poetry env use <path>`）；Poetry 2.5.3 在系统 3.13 上安装并由其管理项目 `.venv`，与 pipx/pyright/pi-lens 兼容性需验证；fnm 1.39.0 的 release 资产平台映射（`fnm-linux.zip`/`fnm-arm64.zip`）与 `fnm default` alias PATH 需验证；Node 26.15.1 与 Pi 1.12.0、Pi 包、npm 全局前缀的兼容性（异常时 `fnm default 24.24.0` 回退，Node 26 以 `fnm use 26.15.1`/`node26` 暴露）；rustup 1.100.1 下载耗时与 `rust-analyzer` 组件；`~/.local`/`~/.local/share/fnm`/`~/.cargo`/`~/.rustup` 不在持久卷，`sbx rm` 后由钩子重装。
11. **Python 项目依赖**：`python3-dev`/`pkg-config`/`libffi-dev`/`libssl-dev` 是否满足常见源码构建；`PIP_REQUIRE_VIRTUALENV=true` 不影响 Poetry/pipx/uv；项目 `.venv` 在 workspace 内持久化；部分包需额外系统库（如 `libpq-dev`）或镜像源时按文档 `apt-get`/`sbx policy allow`；`~/.local` 不在持久卷，`sbx rm` 后需重装用户 pipx 工具。
12. **其他语言动态补充**：Maven/NuGet/Swift 主机默认被拒，需 `sbx policy allow network`（文档写清命令与撤销）；语言服务器（gopls、clangd 等）依赖额外安装；动态安装在 `sbx rm` 后丢失，长期保留需写入 kit 钩子或 companion mixin。
10. **Orca 对已停止沙箱的连接行为**（是否自动启动；否则文档写 `sbx start`）；Orca SSH 目标 GUI-only，端到端验证需要人工配合。
11. **`sbx run -d` 与 `--name` 的复用语义**（同名已存在时的重启/重建行为）与卷挂回。
12. **Windows/Linux 实机**：当前仅在 macOS 验证；跨平台脚本与文档需标注待实机验证。
13. **宿主机写操作审批**：实现阶段任何写操作先发命令与影响给用户审核；若用户不在线，停在只读/静态验证阶段。

## 8. 实施顺序（供计划）

0. 把宿主机将执行的写操作命令清单（确切名称、路径、域名、影响、撤销方式）发给用户审核，获批后再执行写操作。
1. 最小机制验证（第 6 节第 2 条）。
2. 编写 `sbx/pi-env/`：`pi-env.yaml`、`skills/`、`prompts/`、`README.md`。
3. 编写 `scripts/sbx/pi-sbx.sh` 与 `pi-sbx.ps1`（prepare/create/doctor/set-secret/allow-host/rm，含 `--dry-run`）。
4. 在宿主机创建测试沙箱，验证模型网关、元数据探测、凭据、网络、工具链。
5. 安装并验证基线包/技能/提示模板（TUI 与 RPC）。
6. 完成 Orca 对接与持久化验证（GUI 步骤人工检查点）。
7. 编写 `docs/pi-sbx/` 全部文档与 AI Agent 手册；每条命令附影响与撤销方式；核对命令。
8. 最终验证清单（第 6 节）并记录已知限制。

## 9. 附录 A：宿主机写操作命令与影响（执行前需用户审核）

以下为模板；实现时把 `<name>`、`<host>`、`<path>` 等替换为确切值后提交用户审核，获批后再执行。只读命令（`sbx ls`、`sbx inspect`、`sbx policy check`、`sbx policy log`、`sbx kit validate --offline`、`sbx --help`）不在此列。

| 命令（示例） | 作用 | 影响 / 副作用 | 撤销 / 清理 |
|---|---|---|---|
| `brew trust docker/tap && brew install docker/tap/sbx`（macOS；Windows `winget install -h Docker.sbx`；Linux 按 setup.md） | 安装 sbx CLI（仅未安装时） | 安装可执行文件与 PATH 入口；不创建沙箱 | 卸载对应包 |
| `sbx login` | Docker 浏览器登录 | 在宿主机凭证存储写入 Docker 登录态 | `sbx logout` |
| `sbx setup ssh` | 生成 `*.sbx` SSH 托管配置 | 写 `~/.ssh/config` 托管块与 known_hosts 包含文件；不写私钥 | `sbx setup ssh remove` |
| `sbx skills add cloudflare/security-audit-skill` | 把 security-audit 技能加入共享技能库 | 写入宿主共享技能库（macOS `~/Library/Application Support/com.docker.sandboxes/sandboxes/agent-skills`），所有使用共享库的沙箱只读可见；拉取 GitHub 仓库 | `sbx skills rm security-audit` |
| `sbx secret set-custom --host <host> --env <apiKeyEnv> --value-stdin [--sandbox <name>]` | 存网关 key（隐藏输入/stdin；默认 `<apiKeyEnv>` 为 `PI_GATEWAY_API_KEY`） | 在宿主机 secret store 写一条自定义 secret（全局或沙箱级）；沙箱内只见占位符；代理只向 `<host>` 注入 | `sbx secret ls --host <host>` 查占位符；`sbx secret rm --placeholder <placeholder>` |
| `sbx run -d sbx/pi:latest --name <name> --kit ./sbx/pi-env --kit-arg ... <workspace>` | 创建并启动沙箱（不打开 TUI） | 首次可能创建 `sbx-kit-builder` 沙箱并构建 kit 缓存；拉取 `sbx/pi` 镜像；创建沙箱 `<name>`；把 `<workspace>` 以读写方式挂入；创建/挂回 `/home/agent/.pi/agent` 卷；应用网络策略；启动沙箱（占磁盘/内存） | `sbx rm <name>`（卷保留）；`sbx kit builder rm` 清构建缓存；`sbx volume ls --sandbox <name>` 查看卷 |
| `sbx exec <name> -- <cmd>` | 在沙箱内执行命令/检查 | 只影响沙箱文件系统与卷（如写会话、装包） | 沙箱内状态可重建；`sbx rm` 清除非卷数据 |
| `sbx policy allow network --sandbox <name> <host>` | 为沙箱增加网络放行 | 写本地策略规则（沙箱级）；允许该沙箱访问该主机 | `sbx policy rm network --sandbox <name> --resource <host>` |
| `sbx start <name>` / `sbx stop <name>` | 启停沙箱 | 启停容器；文件与卷保留 | 再次启停即可 |
| `sbx rm <name>` | 删除沙箱 | 删除沙箱容器与其中非卷文件；保留同名卷 | 用同名重建挂回卷；卷删除需显式命令（实现时核对 `sbx volume --help`） |
| `sbx cp <src> <dst>` | 在宿主与沙箱间复制文件 | 可覆盖目标路径文件（两侧皆可能） | 从备份/版本控制恢复 |
| Orca GUI：Settings → SSH Add Target（`<name>.sbx` / `_default_user_`）→ Test → Save；创建 worktree → “Run on” | 让 Orca 通过 SSH 连接沙箱并启动 Pi | 写 Orca 的 SSH 目标设置；首次连接在沙箱内安装 relay；在 workspace 内创建 git worktree 与 Orca 元数据 | 在 Orca 中移除目标/删除 worktree；沙箱内 relay 随 `sbx rm` 清除 |
