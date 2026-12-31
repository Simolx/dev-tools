# AI Agent 复现手册（Runbook）

本手册是面向其他 AI Agent 的**确定性编排索引**：按步骤执行即可在 macOS / Linux 上复现 Pi Agent 沙箱，并通过 Orca、Herdr TUI（`hc`）、Herdr App 调用，最后清理验证环境。**所有步骤统一使用 `README.md` 的模板**：`前置条件 → 命令 → 预期输出 → 作用/影响/撤销 → 审批门`（`Agent 可直接执行` / `需人工确认` / `需人工 GUI` / `需人工输入密钥`）。

- 唯一事实来源：`docs/superpowers/specs/2026-12-31-pi-sbx-herdr-uv-spec.md`
- 主题细节：`setup.md`、`models.md`、`capabilities.md`、`global-config.md`、`orca.md`、`herdr.md`、`operations.md`、`troubleshooting.md`
- 平台状态：macOS 为一级支持（实测状态见 README「验证状态」）；Linux 按文档推导未实测；Windows 不在支持矩阵内（保留 `pi-sbx.ps1` 说明）。

## 0. 核心契约（不可违反）

1. **密钥红线**：真实 API key 只能由操作者本人通过宿主机 `sbx secret set-custom --value-stdin`（或 `pi-sbx.sh set-secret` 隐藏输入）设置。AI Agent 不得读取、打印、复制、提交真实 key；不得把 key 放入仓库、kit 参数、命令行参数、`--kit-args-file`、日志或文档。Agent 只允许用 `sbx secret ls --host <gateway-host> --env-name <apiKeyEnv>` 检查存在性（不打印值），缺失时停下请操作者设置（审批门：`需人工输入密钥`）。
2. **宿主机写操作审批门**（`需人工确认`）：执行前必须先列出确切命令、影响、撤销方式并获得操作者批准：
   - `sbx login` / `sbx logout`
   - `sbx setup ssh` / `sbx setup ssh remove`
   - `sbx skills add ...` / `sbx skills rm ...`
   - `sbx run` / `sbx create` / `sbx rm` / `sbx stop`、`cleanup --yes`
   - `sbx policy allow network ...` / `sbx policy rm ...`
   - `sbx volume rm ...`
   - `sbx cp`（可能覆盖目标时）
   - `docker buildx create/use/rm ...`、`docker pull`
   - `hc machine add/rm/login`、`hc machine update`、`hc run --on`、`hc send`、`hc kill`
   - `herdr-app do space.new`（含 `--task` 会触发模型请求）、`herdr-app do space.close`
3. **GUI-only 检查点**（`需人工 GUI`）：Orca Settings → SSH → Add Target、Orca “Run on”/worktree、Herdr App Settings → Machines、在 Herdr App 中关闭验证 space 等。Agent 必须停下请操作者完成并等待确认。
4. **禁止项**：不使用 `--network "**"`；不挂载宿主 `~/.pi` 或其他 agent 配置目录；不组合 `sbx/pi-sessions` mixin；不使用 `--clone`；不修改宿主其他 agent 配置目录；不跳过 `doctor` 或伪造验证结果；未实测的项不得写成已验证。
5. **可只读直接执行**（`Agent 可直接执行`）：`sbx --version`、`sbx ls`、`sbx inspect`、`sbx policy check network`、`sbx policy log`、`sbx secret ls`、`sbx volume ls`、`sbx exec <name> -- <read-only>`、`ssh <name>.sbx -- echo ok`、`hc --version`、`hc machine ls`、`hc ls`、`hc read`、`hc wait`、`herdr-app ls`、`herdr-app status`、`node --test sbx/pi-env/tests/`、`bash -n ...`、`bash scripts/sbx/tests/pi-sbx.test.sh`、`pi-sbx.sh cleanup --dry-run`。

## 1. 前置检查（只读）

前置条件：仓库根目录（含 `sbx/pi-env/`、`scripts/sbx/`、`docs/pi-sbx/`）。

```bash
command -v sbx && sbx --version
docker info --format '{{.ServerVersion}}'
sbx ls --json >/dev/null && echo "sbx ready"
docker buildx ls
node --test sbx/pi-env/tests/
bash -n sbx/pi-env/hooks/*.sh scripts/sbx/pi-sbx.sh scripts/sbx/tests/pi-sbx.test.sh
bash scripts/sbx/tests/pi-sbx.test.sh
```

- 预期输出：`sbx version v0.57.0`；Docker 版本非空；`sbx ready`；`docker buildx ls` 当前 builder 不是 `docker` driver（或后续按 2.2 处理）；`node --test` 全部 pass；`bash -n` 无输出；shell 测试输出 `all pi-sbx tests passed`。
- 作用/影响/撤销：全部只读（测试仅写临时目录）。
- 审批门：`Agent 可直接执行`。
- 失败分支：`sbx` 缺失 → 按 `setup.md` 平台安装（`需人工确认`）；未登录 → 请操作者 `sbx login`（`需人工确认`）；`node` 缺失 → 安装 Node ≥20。

## 2. 宿主机准备（写操作，先审批）

前置条件：第 1 节通过。按 `setup.md` 执行；下表列出审批时必需的信息。

| 步骤/命令 | 预期输出 | 作用/影响/撤销 | 审批门 |
|---|---|---|---|
| `sbx login` | 登录成功；`sbx ls --json` 可用 | 写宿主机登录态；撤销：`sbx logout` | `需人工确认` |
| `sbx setup ssh` | `~/.ssh/config` 含 `*.sbx` 托管块 | 写 SSH 托管配置与 known_hosts；不写私钥。撤销：`sbx setup ssh remove` | `需人工确认` |
| `sbx skills add cloudflare/security-audit-skill --force` | `sbx skills ls` 含 `security-audit` | 写宿主共享技能库；所有沙箱只读可见；需访问 GitHub。撤销：`sbx skills rm --force security-audit` | `需人工确认` |
| `docker buildx create --name sbx-builder --driver docker-container`（仅当前为 docker driver） | builder 创建成功 | 写 `~/.docker/buildx`；首次构建拉取 BuildKit 镜像并启动容器。撤销：`docker buildx rm sbx-builder` | `需人工确认` |
| `docker buildx use sbx-builder` | 当前 builder 切换 | 修改当前默认 builder。撤销：`docker buildx use desktop-linux` | `需人工确认` |
| 操作者隐藏输入：`read -rs YOUR_KEY && printf '%s' "$YOUR_KEY" \| sbx secret set-custom --host <gateway-host> --env <apiKeyEnv> --value-stdin; unset YOUR_KEY` | 存密钥成功 | 写宿主机 secret store；沙箱只见占位符。撤销：查占位符后 `sbx secret rm --placeholder <PLACEHOLDER>` | `需人工输入密钥` |

### 2.1 检查 secret 存在性（Agent 只做这一步）

```bash
sbx secret ls --host <gateway-host> --env-name <apiKeyEnv>
```

- 预期输出：有 secret 时输出表（含 host、`ENV`、占位符、脱敏 secret）；无 secret 时 `No custom secrets found`（兼容 `No secrets found`）。
- 作用/影响/撤销：只读。
- 审批门：`Agent 可直接执行`。
- 失败分支：无 secret → 停止，请操作者按上表隐藏输入（或运行 `bash scripts/sbx/pi-sbx.sh set-secret --gateway-host <gateway-host> --api-key-env <apiKeyEnv>`，审批门：`需人工输入密钥`）；确认已设置后再继续。

### 2.2 构建环境（如需要）

若 `docker buildx ls` 当前是 `docker` driver：执行第 2 节审批后的 `docker buildx create/use`。若 Docker Hub 访问需代理，给后续 `sbx` 命令加宿主机代理（`HTTPS_PROXY`/`HTTP_PROXY` 及小写，如 `http://127.0.0.1:<proxy-port>`），不写入持久配置；构建完成后恢复 `docker buildx use desktop-linux`。

## 3. 创建沙箱（写操作，先审批）

前置条件：第 2 节完成；已确定非密钥参数 `<name>`、`<workspace>`、`<gateway-host>`、`<model-id>`、`<apiKeyEnv>`。

### 3.1 只读预览

```bash
bash scripts/sbx/pi-sbx.sh create \
  --name <name> --workspace /path/to/workspace \
  --gateway-host <gateway-host> --gateway-url https://<gateway-host>/v1 \
  --model-id <model-id> --api-key-env <apiKeyEnv> \
  --kit-arg contextWindow=1048576 --kit-arg maxTokens=393216 \
  --kit-arg reasoning=true --kit-arg input=text+image \
  --kit-arg defaultThinkingLevel=high \
  --dry-run
```

- 预期输出：打印 `+ sbx secret ls ...` 与 `+ sbx run -d --name <name> --kit <abs>/sbx/pi-env ... sbx/pi:latest <abs workspace>`，以及创建/卷/撤销说明；不调用 `sbx`。
- 作用/影响/撤销：只读。
- 审批门：`Agent 可直接执行`。

### 3.2 执行创建

```bash
bash scripts/sbx/pi-sbx.sh create ...（同上参数，去掉 --dry-run） --yes
# 等价原生命令：
sbx run -d --name <name> --kit ./sbx/pi-env \
  --kit-arg pi-env.gatewayHost=<gateway-host> \
  --kit-arg pi-env.gatewayBaseUrl=https://<gateway-host>/v1 \
  --kit-arg pi-env.modelId=<model-id> \
  --kit-arg pi-env.apiKeyEnv=<apiKeyEnv> \
  sbx/pi:latest /path/to/workspace
```

- 预期输出：`✓ Created sandbox <name>`；`sbx ls` 显示运行中；install hooks 依次执行 pi kit 与 pi-env（`install-system.sh` → `install-agent.sh`，含 uv 0.14.0、Python 3.15.3、herdr-core 0.1.23、fnm/Node、Rust、npm 工具、技能/prompt/状态栏、配置生成）；startup hooks 注册 2 条（apt 缓存 + 模型元数据刷新）。
- 作用：构建/加载 kit，创建并启动沙箱，挂载 workspace，创建/挂回卷，应用网络策略，执行 hooks。
- 影响：首次构建创建 buildx 缓存（可能创建 `sbx-kit-builder` 沙箱）；拉取 `docker.io/sbx/pi`；占用磁盘/内存；workspace 读写挂载；`/home/agent/.pi/agent` 卷（2g）保留。
- 撤销：`sbx rm --force <name>`（卷保留）；`sbx kit builder rm`；`sbx volume rm <volume>`（删卷不可恢复）。
- 审批门：`需人工确认`。

### 3.3 创建失败分支

| 失败信息 | 下一步 |
|---|---|
| `OCI exporter is not supported for the docker driver` | 按 2.2 创建/选中 `sbx-builder` 后重试 |
| `DeadlineExceeded` resolving `docker/sandbox-kit:3` | 给 `sbx` 进程设置宿主机代理后重试 |
| `no secret found for host ...` | 请操作者设置 secret（2.1）后重试 |
| install hook `✗` | `sbx exec <name> -- cat /var/log/sbx-kits/pi-env/install-*.log`（只读）；按 `troubleshooting.md` 修复；更新 kit 后重建 |
| `releases.herdr.dev` 被拒绝 | 确认 `pi-env.yaml` `install.allow` 含 `releases.herdr.dev:443`；更新 kit 后重建；不要给 runtime 放行 |
| kit 参数错误 | 经审批后用 `sbx kit validate ./sbx/pi-env --kit-arg ...` 检查（写操作，需 builder/代理） |

## 4. 验证（只读 + 沙箱内）

### 4.1 doctor（含 uv / herdr-core / 持久化环境）

```bash
bash scripts/sbx/pi-sbx.sh doctor --name <name>
```

- 预期输出：逐项 `PASS:`，含 `uv (0.14.0)`、`uv python (3.15.3)`、`herdr-core (0.1.23)`、`hc (0.1.23)`、`git`、`gh`、`jq`、`rg`、`bun (1.5.0)`、`package:pstack-claude`、`pstack-settings`、`pstack-skill`、`mattpocock-skills (27 present)`、`commander-cache`、`pstack-models`、`AGENTS.md (Python 依赖与虚拟环境管理)`、`AGENTS.md-uv (uv sync)`、`persistent-env (true 3.15.3)`；最后 `pi-sbx: doctor checks passed`。
- 作用/影响/撤销：只读（`sbx exec` 可能启动已停止沙箱）。
- 审批门：`Agent 可直接执行`。
- 失败分支：按 `FAIL:` 行检查；secret/model 问题见 `models.md` 与 `troubleshooting.md`；若 secret 是沙箱创建后设置的，需 `sbx rm` + 同名重建以注入占位符。

### 4.2 uv 冒烟（沙箱内）

```bash
sbx exec <name> -- bash -lc 'uv --version && uv python find 3.15.3'
sbx exec <name> -- bash -lc 'mkdir -p /tmp/uv-smoke && cd /tmp/uv-smoke && uv init && uv add six && uv run python -c "import six; print(six.__version__)"'
# Poetry 格式迁移路径（二选一验证）：
sbx exec <name> -- bash -lc 'mkdir -p /tmp/uv-poetry && cd /tmp/uv-poetry && printf "[tool.poetry]\nname = \"demo\"\nversion = \"0.1.0\"\ndescription = \"\"\nauthors = []\n\n[tool.poetry.dependencies]\npython = \">=3.9\"\n" > pyproject.toml && uvx migrate-to-uv && uv sync'
```

- 预期输出：`uv 0.14.0` 与 3.15.3 路径；`uv init`/`uv add`/`uv run` 成功并打印 `six` 版本；Poetry 格式项目转换或 `uv venv && uv pip install -e .` 至少一条成功。
- 作用/影响/撤销：只写沙箱 `/tmp`（非卷）；撤销：`sbx exec <name> -- rm -rf /tmp/uv-smoke /tmp/uv-poetry`。
- 审批门：`Agent 可直接执行`（网络访问 PyPI 已由策略放行）。

### 4.3 真实模型调用

```bash
sbx exec <name> -- bash -lc 'pi -p "Reply with the word hello."'
```

- 预期输出：`hello`。
- 作用/影响/撤销：向网关发一次真实模型请求；写 Pi 会话（卷内）。撤销：会话内容保留，无需撤销；可按需删除会话文件。
- 审批门：`需人工确认`（产生模型请求）。

### 4.4 关键文件核对（只读）

```bash
sbx exec <name> -- bash -lc 'grep -n "^## " /home/agent/.pi/agent/AGENTS.md; grep -n "uv sync\|UV_PYTHON" /home/agent/.pi/agent/AGENTS.md'
sbx exec <name> -- sh -lc 'printf "%s %s\n" "$PIP_REQUIRE_VIRTUALENV" "$UV_PYTHON"'
sbx exec <name> -- bash -lc 'command -v uv; uv --version; command -v hc; hc --version; herdr-core --version'
sbx exec <name> -- bash -lc 'pi --list-models | grep gateway'
```

- 预期输出：`AGENTS.md` 含 `## Pi`、`## 全局规则（Pi 环境）`、`Python 依赖与虚拟环境管理`、uv 规则；持久化环境 `true 3.15.3`；`uv 0.14.0`、`hc 0.1.23`、`herdr-core` 0.1.23；模型列表含 `gateway/<model-id>`。
- 作用/影响/撤销：只读。
- 审批门：`Agent 可直接执行`。

### 4.5 Herdr TUI（`hc`）

前置条件：宿主机 `hc 0.1.23` 已安装（`herdr.md` 第 2 节）；沙箱运行中且 SSH 连通（`ssh -o BatchMode=yes -o ConnectTimeout=15 <name>.sbx -- 'echo ok; whoami'` 期望 `ok` / `agent`）。

```bash
hc machine add <name>.sbx --temp
hc machine ls --json
hc run --on <name> --bg --name pi-check --cwd <workspace> pi
hc read --lines 100 <name>/<t>
hc send <name>/<t> "Reply with the word hello."
hc wait <name>/<t>
hc read --lines 100 <name>/<t>
hc exec --on <name> pi --version
hc exec --on <name> bash -lc 'printf "%s %s\n" "${#PI_GATEWAY_API_KEY}" "$UV_PYTHON"'
```

- 预期输出：`hc machine add` 成功；`hc machine ls --json` 的 `machines` 含 `name: "<name>"`、`target: "<name>.sbx"`、`version: "0.1.23"`（`hc 0.1.23` 默认机器名为短名 `<name>`）；`hc run` 返回终端地址 `<name>/<t>`；首次 `read` 可见 Pi TUI 与状态栏；`send` 后 `wait` 等待本轮结束，再次 `read` 可见回复（`hello`；若网关拒绝当前 secret 则显示 `401 Consumer authentication failed.`）；`hc exec` 输出 Pi 版本（1.12.x）与占位符长度（非 0）及 `3.15.3`。
- 作用/影响/撤销：`machine add` 写宿主机 `~/.config/herdr-core` 注册（撤销：`hc machine rm <name>`）；`hc run` 在沙箱内启动 Pi（撤销：`hc kill <name>/<t>`）；`hc send` 触发模型请求。
- 审批门：`hc machine add`、`hc run --on`、`hc send` 为 `需人工确认`；`hc machine ls`、`hc read`、`hc wait`、`hc exec` 为 `Agent 可直接执行`。
- 失败分支：见 `herdr.md` 第 7 节（SSH、机器未注册、`needs_login`、版本不匹配、`No API key found`）。

### 4.6 Herdr App

前置条件：Herdr App 0.1.21 已安装并运行；machine `<name>` 已通过**非 `--temp`** 的 `hc machine add <name>.sbx` 或 GUI Settings → Machines 添加（`--temp` machine 不会出现在 Herdr App，`space.new` 会报 `machines added with --temp stay out of Herdr`）。

```bash
herdr-app status
herdr-app do space.new --name pi-<name> --machine <name> --folder <workspace> --argv '["pi"]' --task "Reply with the word hello." --focus false
herdr-app ls
hc read --lines 100 <name>/<t>
```

- 预期输出：`herdr-app status` 的 `errors` 为空；`space.new` 返回 `space`/`tab`/`terminal`（终端地址 `<name>/<t>`）并启动 Pi（或经 GUI 选择 machine `<name>` 新建 space）；`herdr-app ls` 列出该 space/终端；`hc read` 可见 Pi 状态栏与任务/回复（正常为 `hello`，secret 被拒时为 401 错误）。
- 作用/影响/撤销：写入 Herdr 窗口 space/终端并在沙箱内启动 Pi；撤销：关闭该 space（`herdr-app do space.close`，按 `herdr-app commands` 的参数）或 `hc kill` 对应终端；不删除沙箱。
- 审批门：`herdr-app do space.new --task` 为 `需人工确认`（触发模型请求）；Herdr App Settings → Machines / GUI 新建 space 为 `需人工 GUI`；`herdr-app status/ls`、`hc read` 为 `Agent 可直接执行`。
- 失败分支：machine 不存在/未连接 → 先 `hc machine ls --json`（确认 `temporary: false` 与 `state: connected`）；`space.new` 参数以 `herdr-app commands` 为准。

### 4.7 Orca 回归

1. 只读连通性：`ssh -o BatchMode=yes -o ConnectTimeout=15 <name>.sbx -- 'echo ok; whoami'`（期望 `ok` / `agent`）。审批门：`Agent 可直接执行`。
2. **停下请操作者完成 GUI（`需人工 GUI`）**：Orca → Settings → SSH → Add Target（Host `<name>.sbx`、Username `_default_user_`、Port 默认、Identity 留空；Test → Save）；创建/打开 worktree 并在 “Run on” 选择 `<name>.sbx`，等待 relay 安装。
3. 操作者确认后，只读/受控验证：

```bash
orca host list
orca worktree list --environment _default_user_@<name>.sbx
orca agent installed --worktree name:<worktree> --environment _default_user_@<name>.sbx --json
orca agent models --agent pi --worktree name:<worktree> --environment _default_user_@<name>.sbx --json
orca agent launch --agent pi --worktree name:<worktree> --environment _default_user_@<name>.sbx \
  --model gateway/<model-id> --effort high --prompt 'Reply with the word hello.' --surface terminal --json
orca terminal list --environment _default_user_@<name>.sbx --json
orca terminal read --terminal <handle> --screen --environment _default_user_@<name>.sbx --json
```

- 预期输出：`orca host list` 出现 `ssh target _default_user_@<name>.sbx ... connected` 与 `orca server ...`；`installed` 含 `pi`；`models` 含 `gateway/<model-id>`；`launch` 返回 `outcome.kind = terminal`；`terminal read --screen` 可见 Pi TUI 底栏（模型/thinking/context/git/速度/session）与回复 `hello`。
- 作用/影响/撤销：`agent launch` 启动 Pi 终端（写入卷内会话 JSONL），撤销：关闭 Orca 终端；GUI 目标/worktree 由操作者在 Orca 中移除。
- 审批门：`agent launch` 为 `需人工确认`（模型请求 + Orca 会话）；其余 CLI 检查为 `Agent 可直接执行`；Add Target/Run on 为 `需人工 GUI`。
- 已知限制（不要当失败强行修复）：Pi chat surface 不可用（用 `--surface terminal`）；`orca agent read` 返回 `agent_no_transcript`；`orca agent send` 拒绝 terminal agent；`sbx stop` 后终端消失（用 `sbx exec <name> -- true` 或 `sbx run --name <name>` 启动，无 `sbx start`）；`sbx rm` 后 worktree/relay 丢失但卷内会话保留。

### 4.8 pstack-claude、mattpocock 技能与 Bun 验证（沙箱内）

```bash
sbx exec <name> -- bash -lc 'bun --version; pi list; ls "$HOME"/.cache/pstack/poteto-mode-tools/*/ready-*/node_modules/commander/package.json 2>/dev/null; grep "^pi models:" "$HOME/.pi/agent/pstack-models.md"'
sbx exec <name> -- bash -lc 'for s in matt-code-review matt-tdd matt-teach setup-matt-pocock-skills code-review open-code-review solution-design testing; do test -f "$HOME/.pi/agent/skills/$s/SKILL.md" && echo "ok:$s" || echo "missing:$s"; done; find "$HOME/.pi/agent/skills" -mindepth 1 -maxdepth 1 -type d | wc -l'
sbx exec <name> -- bash -lc 'bun "$HOME/.pi/agent/git/github.com/michael-denyer/pstack-claude/plugins/pstack/skills/poteto-mode/scripts/watch-pr/watch-pr" --help | head -n 5'
sbx exec <name> -- bash -lc 'pi --list-models | grep gateway'
```

- 预期输出：`bun --version` 为 `1.5.0`；`pi list` 含 `git:github.com/michael-denyer/pstack-claude@v1.0.4`；commander 缓存路径存在；`pstack-models.md` 的 `pi models:` 四个别名指向 `<providerId>/<defaultModelId>`；8 个抽查技能全部 `ok:`（`~/.pi/agent/skills` 共 31 个技能目录）；`watch-pr --help` 正常输出帮助（无网络依赖）；`pi --list-models` 含 `gateway/<model-id>`；Pi 启动无扩展/工具注册冲突警告。
- 作用/影响/撤销：只读（`pi list`/`pi --list-models` 可能加载扩展；`watch-pr --help` 仅打印帮助）。
- 审批门：`Agent 可直接执行`。
- 失败分支：见 `troubleshooting.md` 6.1 节与 `capabilities.md`；不得把缺失技能或缓存写成通过。

## 5. 验证记录（执行后填写并如实标注未验证项）

```text
环境：<OS/架构>；sbx：<版本>；hc：<版本>；herdr-app：<版本>；orca：<版本>；日期：<YYYY-MM-DD>
本地测试：node --test=<pass/fail>；bash -n=<通过/失败>；pi-sbx.test.sh=<通过/失败>
前置检查：sbx/docker/登录/buildx=<PASS/FAIL>
secret 检查：存在（未读取值）/缺失（已请操作者设置）
创建：<name>；install hooks：PASS/FAIL；doctor：<PASS 数>/<总检查数>（uv 0.14.0 / uv python 3.15.3 / herdr-core 0.1.23 / persistent-env true 3.15.3 / bun 1.5.0 / pstack-claude / mattpocock 27 / commander-cache / pstack-models）
uv 冒烟：uv init/uv add/uv run=<结果>；Poetry 格式迁移=<结果>
pstack/mattpocock：bun=<版本>；pstack 包=<存在/缺失>；matt 技能 27/27=<是/否>；重命名 matt-code-review/matt-tdd/matt-teach=<存在/缺失>；commander 缓存=<存在/缺失>；pstack-models 映射=<结果>；watch-pr --help=<成功/失败>；Pi 启动冲突=<无/有>
模型调用：pi -p "Reply with the word hello." → <输出/未执行原因>
Herdr TUI：machine add=<结果>；machine ls=<connected/...>；hc run=<终端地址>；read TUI/状态栏=<是/否>；send→hello=<是/否>；hc exec=<结果>
Herdr App：machine 可见=<是/否>；space.new=<space 名>；Pi 启动=<是/否>；输出=<hello/其他>
Orca：SSH=<ok/...>；installed pi=<是/否>；models gateway=<是/否>；launch terminal=<结果>；状态栏=<可见/不可见>
清理：pi-sbx.sh cleanup=<结果>；hc machine rm=<结果>；卷=<保留/已删>；SSH 配置=<保留/已移除>；GUI 项=<完成/未完成>
未验证项（如实列出）：
```

## 6. 验证环境清理（可复现，写操作先审批）

前置条件：确认 `herdr-app ls`、`hc ls`、`sbx ls` 中哪些 space/终端/沙箱属于本次验证。

顺序与步骤：

1. **关闭 GUI 验证项（`需人工 GUI`）**：关闭 Herdr App 中为验证创建的 space（GUI 或经确认的 `herdr-app do space.close`）；在 Orca 中移除验证用 target/worktree/终端。
2. **只读预览（`Agent 可直接执行`）**：

```bash
bash scripts/sbx/pi-sbx.sh cleanup --name <name> --dry-run
# 可选参数组合（按实际使用的接入方式选择）：
#   --machine <alias>   添加 machine 时用了自定义 --name 别名
#   --volume            同时永久删除 /home/agent/.pi/agent 卷
#   --ssh-config        同时执行 sbx setup ssh remove
```

- 预期输出：打印 `+ sbx rm --force <name>`、`+ hc machine rm <name>`，以及 `--volume`/`--ssh-config` 对应的命令与警告；不调用 `sbx`/`hc`。
3. **执行清理（`需人工确认`）**：

```bash
bash scripts/sbx/pi-sbx.sh cleanup --name <name> --yes \
  [--machine <alias>] [--volume] [--ssh-config]
```

- 预期输出：依次执行 `sbx rm --force <name>`；若 `hc machine ls --json` 存在该 machine 则 `hc machine rm <machine>`，否则打印 `Herdr machine '<machine>' is not registered; skipping hc machine rm`；`--volume` 时执行 `sbx volume ls -q --sandbox <name>` 与 `sbx volume rm --force <volume>`；`--ssh-config` 时执行 `sbx setup ssh remove`；最后打印仍需人工处理项（Herdr App space、Orca SSH 目标与 worktree）。
- 作用/影响/撤销：删除沙箱及非卷文件（含沙箱内 herdr-core，Orca worktree/relay 丢失）；删除 Herdr machine 注册（不影响远端终端进程）；默认保留卷；`--volume` 永久删除会话/配置/包（不可恢复，执行前确认已备份）；`--ssh-config` 移除 `~/.ssh/config` 托管块（撤销：`sbx setup ssh`）。撤销：同名重建沙箱并重新 `hc machine add`；卷与 SSH 配置无法由脚本恢复。
- 审批门：实际执行与 `--volume`/`--ssh-config` 均为 `需人工确认`（非 TTY 需 `--yes`；`--volume` 确认提示明确"PERMANENTLY DELETE"）。
4. **可选：清构建缓存（`需人工确认`）**：确认不再复用时执行 `sbx kit builder rm`（删除 `sbx-kit-builder` 沙箱与缓存）与 `docker buildx rm sbx-builder`（删除专用 builder）。
5. **收尾核对（`Agent 可直接执行`）**：

```bash
sbx ls --json
hc machine ls --json
sbx volume ls --sandbox <name>
herdr-app ls
```

- 预期输出：沙箱不存在；`hc machine ls --json` 不含 `<machine>`；`--volume` 时卷不存在（否则保留）；Herdr App 不含验证 space。

## 7. 失败分支速查

| 阶段 | 失败 | 处理 |
|---|---|---|
| 前置 | `sbx` 不存在/未登录 | 按 `setup.md` 安装 / 请操作者 `sbx login`（审批） |
| 构建 | OCI exporter 错误 | 创建/选中 `sbx-builder`（审批） |
| 构建 | Docker Hub 超时 | 设置宿主机代理环境变量后重试 |
| 构建 | kit 参数错误 | `sbx kit validate` 查看具体错误（审批）；修正后重试 |
| 创建 | secret 缺失 | 请操作者隐藏输入设置（`需人工输入密钥`）；Agent 不接触 key |
| 创建 | install hook 失败 / herdr 安装被拒 | 读 `/var/log/sbx-kits/pi-env/install-*.log`；确认 `install.allow` 含 `releases.herdr.dev:443`；修复 kit 后重建 |
| 验证 | `pi --list-models` 无 gateway | 检查 secret 占位符/重建沙箱；见 `models.md` |
| 验证 | `pi -p` 401/403/超时 | 见 `models.md` 第 10 节与 `troubleshooting.md` |
| 验证 | `doctor` FAIL（uv/Python/herdr/持久化） | 见 `troubleshooting.md` 第 4、6 节与 `herdr.md` 第 7 节；记录未通过项，不得声称通过 |
| 验证 | `doctor` FAIL（bun / pstack / mattpocock / commander / pstack-models） | 见 `troubleshooting.md` 6.1 节与 `models.md` 6.1 节；检查 install 日志与 `settings.json`；重建沙箱 |
| 验证 | pstack 子代理 `Unknown model` / `No Pi model mapped` | 检查 `~/.pi/agent/pstack-models.md` 与项目 `.claude/pstack-models.md`；重建或修正映射 |
| Herdr | `hc machine add` 失败 / `needs_login` / 版本不匹配 | 见 `herdr.md` 第 7 节；重建沙箱或 `hc machine login`（审批） |
| Herdr App | space.new 参数错误 / machine 不存在 | `herdr-app commands` 查看参数；先 `hc machine add` 或 GUI Settings → Machines |
| Orca | 目标不存在/未连接 | 请操作者 GUI Add Target/Run on；检查 SSH |
| Orca | chat surface 不可用 | 用 `--surface terminal` |
| Orca | 重建后 remote runtime 不可用 | 请操作者重新建立 worktree/连接；会话文件在卷内 |
| 清理 | `hc` 未安装 / machine 未注册 | `cleanup` 自动跳过并提示；按提示手动处理或忽略 |
| 平台 | Linux/Windows 差异 | 按 `setup.md` 平台章节；Linux 未实机验证；以 `doctor` 为准并如实记录 |
