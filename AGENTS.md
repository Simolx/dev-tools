# AGENTS.md

本文件仅在任务涉及 `sbx/pi-env/`、`scripts/sbx/` 或 `docs/pi-sbx/` 时适用；其他任务（`k8s/`、`images/`、`notebooks/` 等）请忽略。

- **目标**：用 `sbx` 配置 Pi Agent 沙箱，并支持 macOS / Linux 上通过 Orca、Herdr TUI（`hc`）、Herdr App 调用；文档同时面向人工与其他 AI Agent；沙箱 Python 环境用 `uv`（不使用 Poetry）。
- **步骤模板**：`前置条件 → 命令 → 预期输出 → 作用/影响/撤销 → 审批门`；审批门四类：`Agent 可直接执行` / `需人工确认` / `需人工 GUI` / `需人工输入密钥`。
- **支持矩阵与验证状态**：`docs/pi-sbx/README.md` 逐项标注"已实测 / 按文档推导未实测"；本机验证受阻项见其「验证状态」与 `herdr.md` 第 8 节。
- **当前 kit**：`sbx/pi-env` 为 `0.3.0`；`sbx/pi-env/hooks/config-lib.mjs` 的 `.pi-env.json` `version` 同步为 `0.3.0`。0.2.0 完成 Poetry → uv 与 `herdr-core 0.1.23`；0.3.0 新增默认 `pstack-claude v1.0.4`（Pi git 包）与 `mattpocock/skills` 稳定 27 技能（内置，3 个冲突重命名为 `matt-code-review`/`matt-tdd`/`matt-teach`）。
- **新增依赖与配置（baseline）**：安装 Bun `1.5.0` 并预热 pstack `commander@14.0.0` 缓存；生成 `~/.pi/agent/pstack-models.md` 将模型别名映射到网关模型；首次使用 mattpocock 工程技能前在项目内运行 `/skill:setup-matt-pocock-skills`；`minimal` 不安装上述内容。
- **必读文档**（按顺序）：
  1. `docs/superpowers/specs/2026-12-31-pi-sbx-herdr-uv-spec.md`（需求与技术规格确认单，唯一事实来源）
  2. `docs/pi-sbx/README.md`（支持矩阵、步骤模板、审批门标记）
  3. `docs/pi-sbx/ai-agent-runbook.md`（确定性编排索引）
  4. 对应主题：`setup.md`、`models.md`、`capabilities.md`、`global-config.md`、`orca.md`、`herdr.md`、`operations.md`、`troubleshooting.md`
- **密钥红线**：真实 API key 只能由操作者本人隐藏输入（`sbx secret set-custom --value-stdin` 或 `scripts/sbx/pi-sbx.sh set-secret`）。不得读取、打印或写入仓库、kit 参数、命令行参数、日志与文档。只允许用 `sbx secret ls --host <host> --env-name <env>` 检查存在性。
- **宿主机写操作审批门**：`sbx login/logout`、`sbx setup ssh`、`sbx skills add/rm`、`sbx run/create/rm/stop`、`sbx policy allow/rm`、`sbx volume rm`、`sbx cp`、`docker buildx ...`、`hc machine add/rm/login`、`hc run --on`、`hc send`、`cleanup --yes` 等执行前，先列出确切命令、影响、撤销方式并获操作者批准。Orca Add Target、Herdr App Settings/Machines 等为 GUI-only，必须停下请操作者完成。
- **禁止项**：`--network "**"`；挂载宿主 `~/.pi` 或其他 agent 配置目录；组合 `sbx/pi-sessions` mixin；`--clone`；修改宿主其他 agent 配置；伪造验证结果；把"待实机验证/未实测"写成"已验证"。
- **沙箱内规则**：Python 用 `uv`（`uv sync` / `uv add` / `uv run` / `uv venv` / `uv init`；Poetry 格式项目先 `uvx migrate-to-uv`）；不得裸 `pip install`；全局 CLI 用 `pipx`。Python 3.15.3 为默认解释器（`UV_PYTHON=3.15.3`），项目环境为项目内 `.venv`。
- **Herdr**：沙箱内预装 Linux 版 `herdr-core 0.1.23`（`~/.local/bin/herdr-core`、`hc`）；宿主机用 `hc machine add <name>.sbx --temp`（Herdr App 需非 `--temp` 或 Settings → Machines）接入；`hc 0.1.23` 默认 machine 名为短名 `<name>`，`hc run --on <name>` / `cleanup` 默认都用 `<name>`；`releases.herdr.dev:443` 仅 install 阶段放行。
- **本地测试**：`node --test sbx/pi-env/tests/`、`bash -n sbx/pi-env/hooks/*.sh scripts/sbx/pi-sbx.sh scripts/sbx/tests/pi-sbx.test.sh`、`bash scripts/sbx/tests/pi-sbx.test.sh`。
- **验证环境清理**：`bash scripts/sbx/pi-sbx.sh cleanup --name <name> --dry-run`（只读预览）→ `--yes`（经批准）；`--volume` 永久删除卷，默认不执行。

## Agent skills

### Issue tracker

Issues live in this repo's GitHub Issues, managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Canonical labels: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout (`GLOSSARY.md` and `docs/adr/` at the repo root). See `docs/agents/domain.md`.
