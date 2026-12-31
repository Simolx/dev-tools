# 需求与技术规格确认单：Pi Agent in sbx（Herdr 接入 + uv 替换 Poetry）

- **日期**：2026-12-31
- **仓库**：`dev-tools`（分支 `develop`）
- **状态**：已与需求方逐轮确认，作为实施与验收基线
- **相关历史文档**（保留原文，仅标注"历史文档"）：`docs/superpowers/specs/2026-12-27-pi-sbx-env-design.md`、`docs/superpowers/plans/2026-12-28-pi-sbx-env.md`
- **增量需求（2027-01-01 确认，已实施并完成本地与 macOS 沙箱实机验证）**：默认集成 `michael-denyer/pstack-claude` 与 `mattpocock/skills` 并安装其依赖，详见第 8 节；kit 版本升至 `0.3.0`。

## 1. 目标

优化 `docs/`（`docs/pi-sbx/`）与 `sbx/`（`sbx/pi-env/`）以及配套 `scripts/sbx/`，使得：

1. 用 `sbx` 配置的 Pi Agent 沙箱能在 **macOS 和 Linux** 上通过 **Orca、Herdr TUI（`hc`）、Herdr App** 调用。
2. 输出的配置与操作文档同时支持 **其他 AI Agent 自动执行** 与 **人工手动操作**。
3. 沙箱内 Python 虚拟环境管理工具由 **Poetry** 彻底替换为 **uv**。

## 2. 范围

**范围内**：
- `sbx/pi-env/`（kit manifest、hooks、skills、README）
- `docs/pi-sbx/`（全部主题文档 + 新增 `herdr.md` + 根目录 `AGENTS.md` 入口）
- `scripts/sbx/pi-sbx.sh`、`scripts/sbx/pi-sbx.ps1`、`scripts/sbx/tests/`
- 本确认单落盘

**范围外**：
- 不扩展 Windows 专属流程（保留现有 Windows 内容，仅同步 uv/herdr 相关事实，避免与 macOS/Linux 表述矛盾）
- 不修改 `~/.claude/CLAUDE.md` 等宿主机个人配置
- 不为沙箱运行时网络策略新增放行（仅 install 阶段新增 `releases.herdr.dev:443`）
- 不实际运行 Linux 实机验证（Linux 按官方资料推导并明确标注"未实测"）

## 3. 支持矩阵（文档首页必须展示）

| 宿主机 | Orca | Herdr TUI (`hc`) | Herdr App |
|---|---|---|---|
| macOS | 一级支持（回归验证既有流程） | 一级支持（本次实机验证） | 一级支持（本次实机验证） |
| Linux | 一级支持（写入文档，未实机验证；若官方无 Linux 客户端则在矩阵标注"该平台不适用"） | 一级支持（文档推导，未实机验证） | 一级支持（文档推导，未实机验证） |

规则：逐项标注"已实测 / 按文档推导未实测"；禁止把未验证写成已验证。

## 4. 技术规格

### 4.1 Herdr 接入（kit 预装 herdr-core）

- **方案**：kit install hook 为 agent 用户预装与宿主机匹配的 Linux 版 **`herdr-core 0.1.23`**（固定版本，随宿主 `hc` 升级再改），安装于 `~/.local/share/herdr-core/current`，在 `~/.local/bin` 建 `hc`、`herdr-core` 软链。
- **来源**：`https://releases.herdr.dev/core/install.sh`；实施时先审阅脚本/确认固定版本与校验方式，必要时直接下载 release 二进制。
- **网络**：`sbx/pi-env/pi-env.yaml` 的 `install.allow` 新增 `releases.herdr.dev:443`；`runtime.allow` 保持不变（`hc machine` 走 SSH，不需要沙箱出网）。
- **doctor**：新增 `herdr-core` 版本检查（0.1.23）。
- **宿主机接入方式**（文档写入，两种前端共用 `hc machine` 注册）：
  - Herdr TUI：`hc machine add <name>.sbx --temp`（可 `--install`），`hc run --on <name>.sbx pi`、`hc read`、`hc send`、`hc wait`。
  - Herdr App：Settings → Machines 选择 `~/.ssh/config` 中的 `<name>.sbx`；或用 `herdr-app do space.new --name <n> --machine <name>.sbx --folder <dir> --argv '["pi"]' --task '...'`。
- **人工手册**：给出与 kit 预装等价的手动安装/配置步骤。
- **升级说明**：更新 herdr-core 需与宿主机 `hc` 版本同步并重建沙箱。

### 4.2 Python：uv 彻底替换 Poetry

- **移除**：`install-agent.sh` 不再 `pipx install poetry`、不再 `poetry python install` / `poetry config`；删除 `POETRY_VIRTUALENVS_IN_PROJECT`；文档、脚本、测试中不再要求 Poetry。
- **安装**：`pipx install uv==0.14.0`（装到 `~/.local/bin/uv`）；保留 `pipx install ruff==0.17.8`；保留 `PIP_REQUIRE_VIRTUALENV=true`。
- **解释器**：install hook 执行 `uv python install 3.15.3`；`/etc/sandbox-persistent.sh` 增加 `UV_PYTHON=3.15.3`。
- **项目环境**：项目内默认 `.venv`（uv 默认行为）。
- **沙箱全局 AGENTS.md Python 规则**（与 `~/.claude/CLAUDE.md` 对齐）：
  1. 有 `pyproject.toml`（uv / PEP 621）→ `uv sync` 安装、`uv add <pkg>` 添加、`uv run <cmd>` 运行；只需空环境 → `uv venv`。
  2. 无 uv 配置 → `uv init`（非交互）再 `uv add`；只需空环境 → `uv venv`。
  3. Poetry 格式 `[tool.poetry]` 项目 → 优先 `uvx migrate-to-uv` 转换后 `uv sync`；不转换时 `uv venv && uv pip install -e .`。
  4. 全局 CLI 工具用 `pipx install <tool>`，不要裸 `pip install`。
  5. 本环境事实：系统 `python3` 为 Debian 13 的 3.13；`UV_PYTHON=3.15.3`；无 conda；多包 monorepo 各子项目依赖加到各自 `pyproject.toml`。
- **同步修改**：`pi-env.yaml`、`install-agent.sh`、`skills/testing/SKILL.md`、`sbx/pi-env/README.md`、`pi-sbx.sh` / `pi-sbx.ps1` doctor（uv 0.14.0、`uv python` 3.15.3、herdr-core 0.1.23、持久化环境变量断言）、测试、全部文档（`capabilities.md`、`global-config.md`、`operations.md`、`troubleshooting.md`、`README.md` 等）。

### 4.3 文档结构（单一事实源，双受众）

- **保留现有文件名**：`README.md`、`setup.md`、`models.md`、`capabilities.md`、`global-config.md`、`orca.md`、`operations.md`、`troubleshooting.md`、`ai-agent-runbook.md`；**新增 `docs/pi-sbx/herdr.md`**。
- **不新建 `manual/`、`agent/` 分叉目录**。
- **步骤模板**（README 说明一次，各文档统一使用）：
  `前置条件 → 命令 → 预期输出 → 作用/影响/撤销 → 审批门标记`
  审批门标记四类：`Agent 可直接执行` / `需人工确认` / `需人工 GUI` / `需人工输入密钥`。
- `herdr.md` 内容：Herdr TUI 与 Herdr App 两条调用路径、宿主机安装 Herdr 前置（`releases.herdr.dev` 安装脚本，含影响/撤销）、沙箱接入、在沙箱内启动/验证 Pi、已知限制、排错、清理。
- `ai-agent-runbook.md` 改为确定性编排索引，纳入 Herdr 接入与验证环境清理。
- `README.md` 放支持矩阵、文档索引、步骤模板说明、已验证版本表（更新日期）。
- **根目录 `AGENTS.md`**：简短入口（约 20–30 行），说明仅当任务涉及 `sbx/pi-env`、`scripts/sbx`、`docs/pi-sbx` 时适用；指向 `docs/pi-sbx/ai-agent-runbook.md`；重申密钥红线、宿主机写操作审批门、uv 规则与确认单路径。

### 4.4 验证环境清理

- `scripts/sbx/pi-sbx.sh cleanup --name <name>`（`pi-sbx.ps1` 镜像同名子命令）：
  - 必做：`sbx rm --force <name>`；`hc machine rm <name>`（不存在则跳过并提示）。
  - 可选 `--volume`：删除保留的 `/home/agent/.pi/agent` 卷（默认不删；执行前警告将永久删除会话/配置/包）。
  - 可选 `--ssh-config`：执行 `sbx setup ssh remove`。
  - 输出仍需人工处理的项：Herdr App 验证 space、Orca SSH 目标与 worktree（GUI）。
  - 延续 `--dry-run` / `--yes` / TTY 交互确认语义。
- 文档在 `herdr.md`、`operations.md`、`troubleshooting.md` 与 `ai-agent-runbook.md` 增加"验证环境清理"清单（顺序、作用、影响、撤销）。

### 4.5 确认单落盘

- 本文件路径：`docs/superpowers/specs/2026-12-31-pi-sbx-herdr-uv-spec.md`。
- 旧的 `docs/superpowers/plans|specs/2026-12-27|28-*.md` 原样保留，仅加一行"历史文档"标注。

## 5. 验证与验收

### 5.1 macOS 实机验证（每项宿主机写操作先列出命令/影响/撤销，经操作者批准）

1. 本地测试：`node --test sbx/pi-env/tests/`、`bash -n ...`、`bash scripts/sbx/tests/pi-sbx.test.sh` 全部通过。
2. 创建专用验证沙箱（建议名 `pi-verify-<YYYYMMDD>`）：install hooks 成功；`doctor` 全 PASS（含 uv 0.14.0、Python 3.15.3、herdr-core 0.1.23）。
3. uv 冒烟：项目内 `uv init` / `uv add` / `uv run python -c ...`、Poetry 格式项目 `uvx migrate-to-uv` 或替代路径至少一条实测。
4. 真实模型调用：`pi -p "Reply with the word hello."` 输出 `hello`。
5. Herdr TUI：`hc machine add <name>.sbx --temp` → `hc machine ls` 含该机器 → `hc run --on <name>.sbx pi ...` → `hc read` 可见 Pi TUI（状态栏）+ 回复；`hc exec --on <name>.sbx` 正常。
6. Herdr App：Settings → Machines 可见/添加 `<name>.sbx`；`herdr-app do space.new --machine <name>.sbx --argv '["pi"]' ...` 启动 Pi 并验证输出。
7. Orca 回归：SSH 连通、`orca agent installed/models/launch --surface terminal` 与状态栏仍正常（按 `orca.md` 既有检查点）。
8. 清理演练：执行 `cleanup`（按确认后的真实命令），确认沙箱、herdr machine、卷（按需）、SSH 配置（按需）与人工项处理完毕；记录结果。

### 5.2 Linux

- 按官方文档核实 `sbx`、Docker、buildx、Herdr、Orca 的 Linux 安装与前置步骤，写入 `setup.md` / `herdr.md` 并标注"未实机验证"。
- Orca 是否有 Linux 客户端：实施前核实；若无，在矩阵标注"该平台不适用"。

### 5.3 验收标准

- 支持矩阵六组合均有明确文档路径与验证状态。
- 沙箱内不存在 Poetry 依赖；uv 规则、doctor 与文档一致。
- Herdr TUI 与 Herdr App 均能对沙箱内 Pi 发起会话并读取结果（macOS 实测）。
- 每篇文档的写操作均有作用/影响/撤销与审批门标记；`ai-agent-runbook.md` 可被其他 AI Agent 独立遵循。
- 验证环境清理步骤可复现且已演练。
- 确认单、旧文档历史标注、根目录 `AGENTS.md` 已落盘。

## 6. 安全与审批契约（不可违反）

- 真实 API key 仅由操作者本人通过 `sbx secret set-custom --value-stdin`（或脚本隐藏输入）设置；AI Agent 不读取、不打印、不写入仓库/参数/日志。
- 宿主机写操作（`sbx login/logout`、`sbx setup ssh`、`sbx skills add`、`sbx run/create/rm/stop`、`sbx policy allow/rm`、`sbx volume rm`、`docker buildx ...`、`hc machine add/rm`、Herdr/Orca GUI 操作）执行前必须列出确切命令、影响、撤销方式并获得批准。
- 禁止项：`--network "**"`；挂载宿主 `~/.pi` 或其他 agent 配置目录；组合 `sbx/pi-sessions` mixin；`--clone`；修改宿主其他 agent 配置；伪造验证结果。
- 无法实机验证的项必须如实标注"未验证"。

## 7. 默认实现约定（无需另行确认）

- `sbx/pi-env/pi-env.yaml` 的 `version` 由 `0.1.0` 升级为 `0.2.0`（破坏性变更：Poetry→uv、新增 herdr-core）。
- 验证沙箱使用独立名称（如 `pi-verify-20261231`）与临时工作区，验证结束后按 `cleanup` 清理。
- 文档语言保持中文。
- 所有示例使用占位符（`<name>`、`<gateway-host>`、`<model-id>`、`<apiKeyEnv>` 等），不出现真实密钥或内网地址。

## 8. 增量需求：默认集成 pstack-claude 与 mattpocock/skills（2027-01-01 确认，已实施）

> **状态：已按本节规格实施并完成本地测试与 macOS sbx 沙箱实机验证（2027-01-01，沙箱 `pi-verify-20270101`）。** 实机验证结果与外部阻塞见第 8.8 节与 `docs/pi-sbx/README.md`「验证状态」。

### 8.1 目标与范围

在 `sbx` 的 Pi Agent 默认配置（`packageProfile=baseline`）中增加以下两个默认技能来源，并完成其运行依赖安装与默认配置生成：

1. `michael-denyer/pstack-claude`（官方 Pi 包）。
2. `mattpocock/skills`（上游推荐的稳定技能集合）。

`packageProfile=minimal` 保持精简，不安装新增包、技能、Bun 依赖与 pstack 模型表。不改变既有 uv/Python 3.15.3、Herdr TUI/App、Orca、Poetry 移除与密钥红线约定。

### 8.2 来源、固定版本与加载范围

- **pstack-claude**：仓库 `https://github.com/michael-denyer/pstack-claude`，固定标签 `v1.0.4`（提交 `eeeed4acaf1d6b6cf4680b48c3d1510f659b8a68`，版本 `1.0.4`）。以 Pi 原生 git 包形式加入 `BASELINE_PACKAGES`：`git:github.com/michael-denyer/pstack-claude@v1.0.4`。加载完整官方内容：`plugins/pstack/skills` 下全部约 70 个技能、4 个 agent 与 `plugins/pstack/pi/index.ts` 扩展（注册 `agent`、`ask_user_question`、`send_message`、`list_agents`、`stop_agent`、`schedule_wakeup` 等工具，`/loop` 等命令，并注入 pstack 路由指令）。要求 Pi ≥1.5.1，当前沙箱 Pi 1.12.0 满足；现有 `pi-subagents@0.91.0` 保留，工具名 `subagent*` 与 pstack 工具名不冲突。
- **mattpocock/skills**：仓库 `https://github.com/mattpocock/skills`，固定提交 `558baad362af1352fb24c7998d758ba15ed8d581`（版本 `1.3.2`）。按上游 README 与 `.agents/install-block.md` 的推荐，采用稳定集合 27 个技能（`.claude-plugin/plugin.json` 列出的 `engineering` 20 个与 `productivity` 7 个，包含 `setup-matt-pocock-skills`）；不默认安装 `in-progress` 9 个 beta、`misc` 3 个（含 Claude Code 专用 `git-guardrails-claude-code`）与空的 `deprecated`。将这 27 个技能目录固定提交复制进 `sbx/pi-env/skills/`，保留 MIT 许可与归属说明，由现有 install hook 在 baseline profile 复制到 `~/.pi/agent/skills/`。文档记录上游同步提交与命令，并记录按需单独安装 `in-progress`/`misc` 技能的上游命令（如 `npx skills@latest add mattpocock/skills --skill=<name>`），不在沙箱运行时依赖 `npx skills`。
- 上游明确建议其他 agent（含 Pi）优先使用 skills.sh 而非 agent 原生仓库安装器，因为后者会同时拉入 `misc/` 与 `in-progress/`；本项目采用“固定提交内置稳定 27 个”的确定性等价方案，避免运行时获取最新版本。

### 8.3 重名技能处理

经核对，稳定 27 个 mattpocock 技能与现有集合存在以下重名：

| 冲突名称 | 现有来源 | mattpocock 内置后的名称 |
|---|---|---|
| `code-review` | kit 内置 `sbx/pi-env/skills/code-review/` | `matt-code-review` |
| `tdd` | pstack-claude | `matt-tdd` |
| `teach` | pstack-claude | `matt-teach` |

- 保持 pstack 与 kit 内置技能名称不变。
- 仅将内置的 mattpocock 三个重名技能改名为 `matt-code-review`、`matt-tdd`、`matt-teach`，同步更新其 `SKILL.md` frontmatter `name` 以及引用了这些名称的 mattpocock 技能文本（如 `ask-matt`、`implement`、`implement-spec`、`grill-with-docs` 等）。
- 其余 24 个 mattpocock 技能保留原名。
- 验收要求：Pi 技能目录中不存在重名；`/skill:matt-code-review`、`/skill:matt-tdd`、`/skill:matt-teach` 与 pstack、kit 原技能均可独立列出。

### 8.4 依赖安装

- 基线镜像已实测具备：`git`、`gh`、`jq`、`rg`、Node 26.15.1、系统 Python 3.13、uv 0.14.0；**缺少 `bun`**。
- install hook（baseline）新增：
  - 通过已放行的 npm registry 安装固定版本 Bun：`npm install -g bun@1.5.0`；校验 `bun --version` 为 `1.5.0`。仅使用现有 `registry.npmjs.org:443`（install.allow 与 runtime.allow 均已包含），不新增 `bun.sh:443` 或其他网络放行。
  - 预热 pstack `poteto-mode` 脚本依赖 `commander@14.0.0` 到 `~/.cache/pstack/poteto-mode-tools/<installKey>`（与 `plugins/pstack/skills/poteto-mode/scripts/bootstrap.ts` 相同的 `bun install --frozen-lockfile --production` 安装键与缓存布局），确保运行时无需首次联网下载；pstack 的 `statechart` 可由 Node 26.15.1 或 Bun 运行，`fast-check` 仅为测试依赖不安装。
  - `git`、`gh`、`jq`、`rg`、Node 在 doctor 中显式检查。
- mattpocock 稳定 27 个技能没有 npm 运行依赖；`gh` 用于 GitHub issue tracker，`glab` 仅在选择 GitLab issue tracker 时需要，`origin` 仅在 pstack 使用 Origin forge 时需要；`glab` 与 `origin` 默认不安装，文档给出按需安装命令与审批门标注。
- `doctor`（baseline）新增检查：pstack 包已安装/配置存在、27 个 mattpocock 技能存在（含三个重命名）、`bun 1.5.0`、commander 缓存存在、`pstack-models.md` 存在且包含 `pi models:` 映射；`minimal` 不要求新增检查。

### 8.5 默认配置

- **pstack 模型表**：pstack 子代理默认模型别名指向 `anthropic/*`，在仅配置自定义网关的沙箱中无法解析；install hook 按 kit 参数生成并覆盖 `/home/agent/.pi/agent/pstack-models.md`：
  - `pi models: opus=<providerId>/<defaultModelId>, fable=<providerId>/<defaultModelId>, sonnet=<providerId>/<defaultModelId>, haiku=<providerId>/<defaultModelId>`（`defaultModelId` 为空时用 `modelId`）。
  - 保留 pstack 默认角色表、`default effort: session` 与 `session hook: on`。
  - 项目内 `.claude/pstack-models.md` 仍按 pstack 规则优先覆盖用户表。
  - 文档在 `models.md`、`global-config.md`、`capabilities.md` 说明该默认表与自定义方式。
- **mattpocock 配置**：安装 `setup-matt-pocock-skills` 技能；在 `pi-env.yaml` 的 `agent-context@2` 沙箱全局 `AGENTS.md` 规则中增加一条，提示首次在项目内使用工程技能前运行 `/skill:setup-matt-pocock-skills` 并按提示完成该仓库的 issue tracker、triage 标签、domain 文档配置。不预写任何项目仓库的 `docs/agents/*`、`AGENTS.md` 或 `CLAUDE.md`；上游没有全局用户级配置。

### 8.6 版本与文件同步

- `sbx/pi-env/pi-env.yaml` 的 `version` 由 `0.2.0` 升级为 `0.3.0`；`sbx/pi-env/hooks/config-lib.mjs` 的 `buildEnvRecord` `version` 同步为 `0.3.0`。
- 需同步修改：
  - `sbx/pi-env/pi-env.yaml`（version、description、agent-context 规则；按需补充安装期依赖；不新增网络 allowlist）
  - `sbx/pi-env/hooks/config-lib.mjs`（`BASELINE_PACKAGES` 增加 pstack git 包引用；`.pi-env.json` 版本）
  - `sbx/pi-env/hooks/install-agent.sh`（baseline 安装 `bun@1.5.0`、预热 commander 缓存、生成/覆盖 `pstack-models.md`）
  - `sbx/pi-env/skills/`（新增 27 个 mattpocock 稳定技能目录，含 MIT 许可/归属；三个技能重命名与引用更新）
  - `sbx/pi-env/README.md`、根 `AGENTS.md`
  - `scripts/sbx/pi-sbx.sh`、`scripts/sbx/pi-sbx.ps1` 的 doctor 与 `scripts/sbx/tests/pi-sbx.test.sh`
  - `sbx/pi-env/tests/`（manifest/config 测试）
  - `docs/pi-sbx/`（README 支持矩阵/版本表/验证状态、capabilities.md、global-config.md、models.md、operations.md、troubleshooting.md、ai-agent-runbook.md、herdr.md 与 orca.md 如受影响）
- 既有 uv/Poetry、Herdr、cleanup、审批门与占位符约定保持有效。

### 8.7 验证与验收

1. **本地测试**：`node --test sbx/pi-env/tests/`、`bash -n ...`、`bash scripts/sbx/tests/pi-sbx.test.sh` 全部通过；新增断言覆盖 kit 版本 `0.3.0`、`BASELINE_PACKAGES` 含 pstack 固定引用、install hook 安装 Bun `1.5.0`/预热 commander/生成 pstack 模型表、27 个 mattpocock 技能及重命名无重名、doctor 新检查、文档无真实密钥/内网地址且与实现一致。
2. **macOS sbx 沙箱实机验证**（实施后另行按审批门申请宿主机写操作）：专用验证沙箱 install hooks 成功；`doctor` 全 PASS（含 pstack 包、27 个技能、Bun 1.5.0、commander 缓存、pstack-models.md、既有 uv/herdr 检查）；Pi 启动无扩展或工具注册冲突；`pi list` 含 pstack 与既有包；技能列表包含 pstack 技能与 27 个 mattpocock 技能（含 `matt-code-review`/`matt-tdd`/`matt-teach`）；`bun --version` 为 `1.5.0`；pstack 脚本冒烟（如 `watch-pr --help` 或 `statechart` 帮助）与 commander 缓存可用；`pi-subagents` 仍正常；验证结束后执行 `cleanup --name <name> --volume --ssh-config --yes` 并核对清理结果。
3. **模型调用说明**：宿主机现有网关 secret 被网关返回 401 的外部阻塞仍可能存在；实机验证可证明包/技能/扩展/依赖加载与脚本可用，但 `pi -p "Reply with the word hello."` 输出 `hello` 仅在操作者更新 secret 后验证，不得把未通过写成已验证。
4. **验收标准**：baseline 默认加载 pstack 与 27 个 mattpocock 技能并完成依赖/配置；minimal 不变；无重名技能；文档、测试、doctor、规格确认单与实现一致；所有宿主机写操作遵循第 6 节审批门与密钥红线。

### 8.8 实施与验证状态

截至 2027-01-01，本节需求已实施并记录如下：

- **kit 与代码**：`sbx/pi-env/pi-env.yaml` 与 `config-lib.mjs` 版本升至 `0.3.0`；`BASELINE_PACKAGES` 增加 `git:github.com/michael-denyer/pstack-claude@v1.0.4`；内置 mattpocock 稳定 27 技能（`matt-code-review`/`matt-tdd`/`matt-teach` 重命名与引用更新，MIT 许可与归属在 `sbx/pi-env/skills/mattpocock-skills-LICENSE.txt`）；`install-agent.sh` 安装 `bun@1.5.0`、预热 `commander@14.0.0` 缓存；`write-config.mjs` 在 baseline 生成/覆盖 `pstack-models.md`（minimal 跳过）；`agent-context` 增加 `/skill:setup-matt-pocock-skills` 规则；doctor（sh/ps1）新增全部检查。
- **本地测试**：`node --test sbx/pi-env/tests/` 38 pass / 0 fail；`bash -n` 通过；`bash scripts/sbx/tests/pi-sbx.test.sh` 通过；YAML 解析通过；`git diff --check` 通过。
- **macOS sbx 沙箱实机（`pi-verify-20270101`，`sbx` v0.57.0）**：install hooks 成功；`doctor` 全 PASS（含 `git`/`gh`/`jq`/`rg`、`bun (1.5.0)`、`package:pstack-claude`、`pstack-settings`/`pstack-skill`、`mattpocock-skills (27 present)`、`commander-cache`、`pstack-models (pi models: opus=gateway/<model-id>)` 及既有 uv/herdr 检查）；`pi list` 含 pstack-claude v1.0.4 且保留 `pi-subagents`；31 个技能目录无重名，三个重命名技能 frontmatter 正确；pstack 包含 69 个技能；`watch-pr --help` / `ship-pr --help` 可运行；`pi --list-models` 启动无错误/冲突 stderr；`cleanup --volume --ssh-config --yes` 通过（并验证未注册 Herdr machine 自动跳过）。
- **外部阻塞与未执行项**：宿主机现有网关 secret 仍被网关返回 401，真实模型 `pi -p "Reply with the word hello."` 的 `hello` 输出本轮未重新验证，需操作者更新 secret 后复测；Herdr/Orca 回归本轮未执行（本次默认技能新增不改其协议）。临时本地 registry 容器、`/tmp` 文件与 buildx mirror 配置已清理并恢复原 `sbx-builder`。
