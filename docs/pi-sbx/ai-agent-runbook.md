# AI Agent 复现手册（Runbook）

本手册面向需要在其他 macOS / Windows / Linux 环境复现本 Pi 沙箱环境的 AI Agent。**先读影响再执行**；宿主机写操作必须先向操作者提交确切命令、影响与撤销方式并获得批准。

## 0. 核心契约（不可违反）

1. **密钥**：真实 API key 只能由操作者在宿主机通过 `sbx secret set-custom`（隐藏输入或 stdin）设置。AI Agent **不得**读取、打印、复制、提交真实 key；不得把 key 放入仓库、kit 参数、命令行参数、`--kit-args-file`、日志或文档。Agent 只允许用 `sbx secret ls --host <host> --env-name <apiKeyEnv>` 检查存在性（不打印值），并在缺失时停下请操作者设置。
2. **宿主机写操作审批门**：以下命令必须先列出确切命令、影响、撤销方式，获得操作者明确批准后再执行：
   - `sbx login`、`sbx logout`
   - `sbx setup ssh` / `sbx setup ssh remove`
   - `sbx skills add ...` / `sbx skills rm ...`
   - `sbx secret set-custom ...`（由操作者本人执行；Agent 不接触明文）
   - `sbx run` / `sbx create` / `sbx rm` / `sbx stop`
   - `sbx policy allow network ...` / `sbx policy rm ...`
   - `sbx volume rm ...`
   - `sbx cp`（覆盖目标时）
   - `docker buildx create/use/rm ...`、`docker pull`（如需要）
   - Orca GUI 设置/worktree/launch（GUI 人工检查点由操作者完成）
   - 只读命令（`sbx --version`、`sbx ls`、`sbx inspect`、`sbx policy check network`、`sbx policy log`、`sbx secret ls`、`sbx volume ls`、`sbx kit validate --offline`（只读；v0.57.0 对 v3 source kit 可能因无 builder 报错）、`node --test`、`bash -n`、`ssh <name>.sbx -- echo ok`）可直接执行。
3. **禁止项**：不修改宿主其他 agent 配置目录；不使用 `--network "**"`；不挂载宿主 `~/.pi` 或其他 agent 配置目录；不组合 `sbx/pi-sessions` mixin；不使用 `--clone`；不执行 `git commit`/`git push`（除非操作者明确要求）；不跳过 `doctor` 或伪造验证结果。
4. **人工检查点**：Orca Settings → SSH Add Target 与首次 “Run on” 是 GUI-only；Agent 必须停下请操作者完成并等待确认。

## 1. 前置检查（只读，可直接执行）

在仓库根目录（含 `sbx/pi-env/`、`scripts/sbx/`、`docs/pi-sbx/`）执行：

```bash
# 1) sbx CLI 是否存在/版本
command -v sbx && sbx --version
# 期望：sbx version v0.57.0

# 2) Docker 是否可用
docker info --format '{{.ServerVersion}}'
# 期望：非空版本号

# 3) 是否已登录（只读）
sbx ls --json >/dev/null && echo "sbx ready"
# 期望：输出 sbx ready；失败提示登录

# 4) 当前 buildx builder 与是否支持 OCI exporter
docker buildx ls
# 若当前 builder 为 docker driver，后续创建会报 OCI exporter 错误 → 见第 2 节

# 5) 本地测试（不需要沙箱/密钥）
node --test sbx/pi-env/tests/
# 期望：tests 24 pass 0 fail（当前 24 个用例）

bash -n sbx/pi-env/hooks/install-system.sh sbx/pi-env/hooks/install-agent.sh scripts/sbx/pi-sbx.sh scripts/sbx/tests/pi-sbx.test.sh
bash scripts/sbx/tests/pi-sbx.test.sh
# 期望：bash -n 无输出；tests 输出 "all pi-sbx tests passed"
```

若 `sbx` 缺失：按 `setup.md` 平台安装命令处理；安装属于宿主机写操作，先提交审批。

## 2. 宿主机准备（写操作，先审批）

按 `setup.md` 的平台步骤执行；下面列出最小序列及审批时需要说明的影响/撤销：

| 步骤/命令 | 作用 | 影响 | 撤销/清理 |
|---|---|---|---|
| `sbx login` | 登录 Docker | 写宿主机登录态 | `sbx logout` |
| `sbx setup ssh` | 生成 `*.sbx` SSH 配置 | 写 `~/.ssh/config` 托管块与 known_hosts | `sbx setup ssh remove` |
| `sbx skills add cloudflare/security-audit-skill --force` | 安装共享 `security-audit` 技能 | 写宿主共享技能库（macOS `~/Library/Application Support/com.docker.sandboxes/sandboxes/agent-skills`） | `sbx skills rm --force security-audit` |
| `docker buildx create --name sbx-builder --driver docker-container` | 创建支持 OCI exporter 的 builder（仅当当前 builder 为 docker driver） | 写 `~/.docker/buildx`；首次构建拉取 BuildKit 镜像并启动容器 | `docker buildx rm sbx-builder` |
| `docker buildx use sbx-builder` | 选中该 builder | 修改当前默认 builder | 完成后 `docker buildx use desktop-linux` |
| `read -rs YOUR_KEY && printf '%s' "$YOUR_KEY" | sbx secret set-custom --host <gateway-host> --env <apiKeyEnv> --value-stdin; unset YOUR_KEY` | 存网关密钥（**由操作者本人执行**；隐藏输入经 stdin） | 写宿主机 secret store；沙箱只见占位符 | `sbx secret ls --host <gateway-host> --env-name <apiKeyEnv>` 查占位符后 `sbx secret rm --placeholder <PLACEHOLDER>` |
| 非 `--offline` 的 `sbx kit validate ./sbx/pi-env ...` | 构建并校验 kit | 使用 buildx 构建缓存；首次 source-form 构建可能创建 `sbx-kit-builder` 沙箱 | `sbx kit builder rm`；`docker buildx rm sbx-builder` |

### 2.1 检查 secret（Agent 只做存在性检查）

```bash
sbx secret ls --host <gateway-host> --env-name <apiKeyEnv>
```

- 有 secret：输出表（含 `(global)` 或 `(sandbox)`、host、ENV、占位符、脱敏 secret）→ 继续。
- 无 secret：输出 `No custom secrets found`（或 `No secrets found`）→ **停止**，请操作者执行：

```bash
read -rs YOUR_KEY && printf '%s' "$YOUR_KEY" | sbx secret set-custom --host <gateway-host> --env <apiKeyEnv> --value-stdin; unset YOUR_KEY
# 或脚本隐藏输入：
bash scripts/sbx/pi-sbx.sh set-secret --gateway-host <gateway-host> --api-key-env <apiKeyEnv>
```

操作者确认“已设置”后再继续；Agent 不读取/打印密钥。

### 2.2 构建环境（如需要）

若 `docker buildx ls` 当前是 `docker` driver 且无 containerd image store：执行第 2 节审批后的 `docker buildx create/use`。若 Docker Hub 访问需代理，给后续 `sbx` 命令加宿主机代理环境变量（`HTTPS_PROXY`/`HTTP_PROXY` 及小写，例如 `http://127.0.0.1:<proxy-port>`）；构建完成后恢复 `docker buildx use desktop-linux`。

## 3. 创建沙箱（写操作，先审批）

### 3.1 预览命令（只读）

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

期望：打印 `+ sbx secret ls ...`、`+ sbx run -d --name <name> --kit <abs>/sbx/pi-env ... sbx/pi:latest <abs workspace>` 及影响/撤销说明；不执行任何写操作。

### 3.2 执行创建（需审批；操作者确认后）

```bash
# 去掉 --dry-run，加 --yes（或交互确认）
bash scripts/sbx/pi-sbx.sh create ... --yes
# 或原生命令：
sbx run -d --name <name> \
  --kit ./sbx/pi-env \
  --kit-arg pi-env.gatewayHost=<gateway-host> \
  --kit-arg pi-env.gatewayBaseUrl=https://<gateway-host>/v1 \
  --kit-arg pi-env.modelId=<model-id> \
  --kit-arg pi-env.apiKeyEnv=<apiKeyEnv> \
  sbx/pi:latest /path/to/workspace
```

期望：
- 输出 `✓ Created sandbox <name>`；`sbx ls` 显示运行中；
- install hooks 顺序：pi kit（machine-id、settings seed、npm 代理、mcp-gateway）→ pi-env（install-system → install-agent）；
- install-agent 输出 `✓`（耗时约 2–3 分钟）；startup hooks 注册 2 条（apt 缓存 + refresh model metadata）。

### 3.3 创建失败分支

| 失败信息 | 下一步 |
|---|---|
| `OCI exporter is not supported for the docker driver` | 创建/选中 `sbx-builder`（第 2.2 节）后重试 |
| `DeadlineExceeded` resolving `docker/sandbox-kit:3` | 给 `sbx` 进程设置宿主机代理后重试；或确认 Docker Hub 可访问 |
| `no secret found for host ...` | 请操作者设置 secret（第 2.1 节）后重试 |
| install hook `✗` | 读取 `/var/log/sbx-kits/pi-env/install-*.log`（`sbx exec <name> -- cat ...`），按 `troubleshooting.md` 修复；更新 kit 后重建 |
| 其他 kit 参数错误 | 经审批后用 `sbx kit validate ./sbx/pi-env --kit-arg ...` 检查（会构建并使用缓存，需 builder/代理） |

## 4. 验证（只读 + 沙箱内）

```bash
bash scripts/sbx/pi-sbx.sh doctor --name <name>
# 期望：全部 PASS，最后一行 "pi-sbx: doctor checks passed"

# 模型列表（应含 gateway/<modelId> 与额外模型）
sbx exec <name> -- bash -lc 'pi --list-models | grep gateway'

# 真实模型调用（会向网关发一次请求；操作者同意后执行）
sbx exec <name> -- bash -lc 'pi -p "Reply with the word hello."'
# 期望：输出 hello

# 关键文件检查
sbx exec <name> -- cat /home/agent/.pi/agent/settings.json
sbx exec <name> -- cat /home/agent/.pi/agent/models.json
sbx exec <name> -- cat /home/agent/.pi/agent/.pi-env.json
sbx exec <name> -- cat /home/agent/.pi/agent/AGENTS.md
```

期望核对项：
- `settings.json`：`defaultProjectTrust: "always"`、`defaultProvider`、`defaultModel`、`defaultThinkingLevel`、`compaction.modelOverrides`（`reserveTokens` = 25% contextWindow，例如 262144）、8 个 `packages`、`defaultTools` 含 `read/bash/edit/write/grep/find/ls/+codemode/+tool_search`；
- `models.json`：`apiKey: "$<apiKeyEnv>"`（占位符引用，非字面 key）、模型元数据与来源；
- `.pi-env.json`：`metadata.sources`（`arg`/`probe`/`default`）、`models`、`gatewayHost`/`gatewayPort`；
- `AGENTS.md`：含 `## Pi`（pi kit）与 `## 全局规则（Pi 环境）`、`Python 依赖管理`；
- 状态栏配置：`extensions/pi-statusline/config.json`（`icons: ascii` 等）；
- 共享技能：`/home/agent/.agents/skills/security-audit`；
- `pi list` 8 个包；`pi mcp list` 显示 `mcp-gateway: connected`；`sbx policy check network --sandbox <name> <gateway-host>:<gatewayPort>` 为 Allowed；`sbx volume ls --sandbox <name>` 含 `/home/agent/.pi/agent`。

失败分支：
- `doctor` FAIL：按行检查；secret/model 失败见 `models.md`/`troubleshooting.md`；若 secret 是刚设置的而沙箱是之前创建的，需 `sbx rm` + 同名重建以注入占位符；
- `pi -p` 401/403/超时：见 `models.md` 第 10 节；
- 探测未更新：查看 `/var/log/sbx-kit-startup.log`；显式传 `contextWindow`/`maxTokens`/`reasoning` 后重建。

## 5. Orca 对接（人工 GUI 检查点）

1. Agent 先检查 SSH 连通性（只读）：

```bash
ssh -o BatchMode=yes -o ConnectTimeout=15 <name>.sbx -- 'echo ok; whoami'
# 期望：ok / agent
```

2. **停止并请操作者在 Orca GUI 完成**：
   - Settings → SSH → Add Target：Host `<name>.sbx`、Username `_default_user_`、Port 默认、Identity 留空；Test → Save；
   - 创建/打开 worktree，在 “Run on” 选择 `<name>.sbx`，等待 relay 安装。
3. 操作者确认后，Agent 运行只读/Orca 命令验证：

```bash
orca host list
orca worktree list --environment _default_user_@<name>.sbx
orca agent installed --worktree name:<worktree> --environment _default_user_@<name>.sbx --json
# 期望：agents 含 id "pi"
orca agent models --agent pi --worktree name:<worktree> --environment _default_user_@<name>.sbx --json
# 期望：models 含 gateway/<modelId>（默认 gateway/example/model-a）
```

4. 启动（需操作者同意测试请求；属于 Orca 会话写操作）：

```bash
orca agent launch --agent pi \
  --worktree name:<worktree> --environment _default_user_@<name>.sbx \
  --model gateway/<modelId> --effort high \
  --prompt 'Reply with the word hello.' --surface terminal --json
# 期望：ok true, outcome.kind terminal
```

5. 验证终端/状态栏（只读）：

```bash
orca terminal list --environment _default_user_@<name>.sbx --json
orca terminal read --terminal <handle> --screen --environment _default_user_@<name>.sbx --json
# 期望：TUI 底栏含模型(thinking)、context、目录、git、avg tok/s、ses 等
```

已知限制（按 `orca.md` 第 6 节记录，不要当作失败强行修复）：
- Pi chat surface 不可用 → 使用 `--surface terminal`；
- `orca agent read` 返回 `agent_no_transcript`；`orca agent send` 拒绝 terminal agent；
- `sbx stop` 后 Orca 终端消失；`sbx` 无 `sbx start`，用 `sbx exec <name> -- true` 或 `sbx run --name <name>` 启动；
- `sbx rm` 后重建：卷/会话保留，但 Orca worktree/relay 在沙箱根文件系统丢失；需在 Orca GUI 重建 worktree/连接；会话文件在 `/home/agent/.pi/agent/sessions/`。

## 6. 停止、重建与清理（写操作，先审批）

| 命令 | 作用 | 影响 | 撤销/清理 |
|---|---|---|---|
| `sbx stop <name>` | 停止沙箱 | 停止容器；文件/卷保留；Orca 终端断开 | `sbx exec <name> -- true` 或 `sbx run --name <name>` |
| `sbx rm --force <name>` | 删除沙箱 | 删除容器与非卷文件（含 Orca worktree/relay）；保留 `/home/agent/.pi/agent` 卷 | 同名重建挂回卷 |
| 同名 `sbx run ...` | 重建 | 重跑 install/startup hooks（约 2–3 分钟）；挂回卷 | 再次 `sbx rm` |
| `sbx volume ls --sandbox <name>` | 查看保留卷 | 只读 | — |
| `sbx volume rm <volume>` | 删除卷 | 永久删除会话/配置/包/记忆，不可恢复 | 需提前 `sbx cp` 备份 |
| `sbx kit builder rm` | 清 kit 构建缓存 | 删除 `sbx-kit-builder` 沙箱 | 下次构建重建 |
| `docker buildx rm sbx-builder` | 删除专用 builder | 删除 builder 与 BuildKit 容器 | 重新 `docker buildx create ...` |
| `sbx setup ssh remove` | 移除 SSH 托管配置 | 删除 `~/.ssh/config` 托管块；保留沙箱 | 重新 `sbx setup ssh` |
| `sbx skills rm --force security-audit` | 移除共享技能 | 从共享库删除；运行中沙箱链接失效 | 重新 `sbx skills add ...` |
| `sbx policy rm network --sandbox <name> --resource <host>` | 删除网络规则 | 移除对应放行/拒绝规则 | 按需重新添加 |

清理顺序建议：先 `sbx rm --force <name>`（保留卷以便恢复/检查）→ 确认无需卷后 `sbx volume rm <volume>` → 需要时 `sbx setup ssh remove`、`sbx skills rm`、`docker buildx rm sbx-builder`。

## 7. 失败分支速查

| 阶段 | 失败 | 处理 |
|---|---|---|
| 前置 | `sbx` 不存在/未登录 | 按 `setup.md` 安装/`sbx login`（审批） |
| 构建 | OCI exporter 错误 | 创建/选中 `sbx-builder`（审批） |
| 构建 | Docker Hub 超时 | 设置宿主机代理环境变量后重试 |
| 构建 | kit 参数错误 | `sbx kit validate` 查看具体参数错误；修正后重试 |
| 创建 | secret 缺失 | 请操作者用 `read -rs` + `sbx secret set-custom --value-stdin`（或脚本 set-secret）设置；Agent 不接触 key |
| 创建 | install hook 失败 | 读 `/var/log/sbx-kits/pi-env/install-*.log`；修复 kit 后重建 |
| 验证 | `pi --list-models` 无 gateway | 检查 secret 占位符/重建沙箱；见 `models.md` |
| 验证 | `pi -p` 401/403/超时 | 见 `models.md` 第 10 节与 `troubleshooting.md` |
| 验证 | `doctor` FAIL | 按行处理；记录未通过项，不得声称通过 |
| Orca | 目标不存在/未连接 | 请操作者 GUI Add Target/Run on；检查 SSH |
| Orca | chat surface 不可用 | 用 `--surface terminal` |
| Orca | 重建后 remote runtime 不可用 | 请操作者重新建立 worktree/连接；会话文件在卷内 |
| 平台 | Windows/Linux 差异 | 按 `setup.md` 平台章节；以 `doctor` 为准；未实机验证项如实记录 |

## 8. 验证记录模板（执行后填写）

```text
环境：<OS/架构>；sbx：<版本>；日期：<YYYY-MM-DD>
前置检查：sbx/docker/登录/测试 → PASS/FAIL
构建前置：buildx builder=<名称/driver>；代理=有/无
secret 检查：存在（未读取值）/缺失（已请操作者设置）
创建：<name>；install hooks：PASS/FAIL（耗时）
doctor：<PASS 数>/<总检查数>；失败项：
模型：pi --list-models 含 gateway/<modelId>：是/否
live：pi -p "Reply with the word hello." → <输出/未执行原因>
Orca：host target=<是/否>；installed pi=<是/否>；models gateway=<是/否>；launch terminal=<结果>；状态栏=<可见/不可见>
重建/持久化：卷保留=<是/否>；Orca worktree=<保留/丢失>；会话文件=<存在/不存在>
未验证项（如实列出）：Windows、Linux、PowerShell、chat surface、agent read/send 等
```
