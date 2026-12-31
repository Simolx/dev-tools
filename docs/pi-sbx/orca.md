# Orca 对接、会话与状态栏

本页说明如何用 Orca 管理运行在 Docker Sandboxes 中的 Pi 会话，包括 SSH 目标（GUI 人工步骤）、worktree、模型/effort、启动与验证、状态栏、已知限制与排错。步骤模板与审批门标记见 `README.md`。

- 已验证（2026-12-28，kit 0.1.0）：macOS 上的 Orca 1.4.x GUI + CLI；`sbx setup ssh`；`orca host list`、`orca worktree list`、`orca agent installed/models/launch/list`、`orca terminal list/read --screen`。
- 验证状态（2026-12-31，kit 0.2.0）：macOS 回归本轮**未执行**（操作者选择跳过 Orca GUI Add Target）；保留 2026-12-28 历史已验证记录。Orca GUI Add Target 为 `需人工 GUI`；SSH 连通性已实测（`sbx setup ssh` 启用 `feature.ssh` 后 `ssh pi-verify-20261231.sbx -- 'echo ok; whoami'` 返回 `ok`/`agent`）。
- 未验证：Linux 上的 Orca（Orca 官方支持 Linux，但本仓库未实机验证）；Windows 上的 Orca；`orca agent read/send` 对 Pi 的可用性（2026-12-28 实测不可用，见第 6 节）。

## 1. 前置条件

1. 宿主机已执行 `sbx setup ssh`（见 `setup.md`；写 `~/.ssh/config` 托管块）。
2. 已按 `models.md` 设置网关 secret（否则 `orca agent models` 可能看不到 `gateway/...` 模型）。
3. 已创建并运行沙箱（`sbx run -d --name <name> ... sbx/pi:latest <workspace>`）。
4. `build-essential` 已由 kit install hook 安装（`g++ --version` 可用；Orca 远程终端/node-pty 依赖）。
5. 测试 SSH 连通性（只读）：

```bash
ssh -o BatchMode=yes -o ConnectTimeout=15 <name>.sbx -- 'echo ok; whoami'
```

- 预期输出：`ok` 和 `agent`。
- 作用/影响/撤销：只读连接测试。
- 审批门：`Agent 可直接执行`。

## 2. 人工检查点：Orca Settings → SSH 添加目标（GUI-only）

Orca 1.4.x CLI 没有添加 SSH 目标的命令（`orca host` 只有 `list` / `rm`），此步必须由人在 Orca GUI 完成：

1. 打开 Orca → **Settings → SSH → Add Target**。
2. 填写：
   - Host：`<name>.sbx`
   - Username：`_default_user_`
   - Port：默认
   - Identity：留空
3. 点击 **Test**，连接通过后 **Save**。
4. 在 Orca 中创建/打开一个 worktree，在 **“Run on”** 中选择刚添加的 `<name>.sbx` 目标；首次连接会在沙箱内安装 relay，等待完成。
5. 操作者完成后告知 Agent 继续第 3 节验证。

- 预期输出：Orca 目标页 Test 通过；worktree 的 “Run on” 选择 `<name>.sbx` 后 relay 安装完成。
- 作用/影响/撤销：见下方说明。
- 审批门：`需人工 GUI`（Agent 必须停下请操作者完成）。

> 实测：在 Orca worktree 上完成上述步骤后，`orca host list` 出现：
> `ssh target  _default_user_@<name>.sbx  ... connected` 与 `orca server _default_user_@<name>.sbx  linux  ->  --environment _default_user_@<name>.sbx`。

- 作用：让 Orca 通过 SSH 连接沙箱，并在沙箱内启动 relay/Orca server；worktree 位于沙箱内（路径 `/home/agent/orca/workspaces/<repo>/<worktree>`）。
- 影响：写入 Orca 的 SSH 目标设置；首次连接在沙箱内安装 relay 与托管扩展；在 worktree 中创建 git worktree 与 Orca 元数据。
- 撤销：在 Orca 中移除目标/删除 worktree；沙箱内 relay 与 worktree 随 `sbx rm` 清除（`sbx setup ssh remove` 只移除宿主 SSH 配置）。验证结束的清理清单见 `operations.md` 第 10 节与 `ai-agent-runbook.md` 第 6 节。

## 3. 验证 Orca CLI 与模型

以下命令中 `--environment _default_user_@<name>.sbx` 指向沙箱内的 Orca server；`--worktree name:<worktree>` 选择 worktree。`--environment` 的值以 `orca host list` 输出为准。

```bash
# 列出 Orca 可见主机（含 SSH target 与 environment）
orca host list

# 列出远程 Orca server 上的 worktree
orca worktree list --environment _default_user_@<name>.sbx

# 已安装 agent（期望含 pi）
orca agent installed --worktree name:<worktree> --environment _default_user_@<name>.sbx --json

# Pi 模型目录（期望含 gateway/<modelId>；默认 gateway/example/model-a）
orca agent models --agent pi --worktree name:<worktree> --environment _default_user_@<name>.sbx --json
```

- 前置条件：第 2 节 GUI 目标与 worktree 已由操作者创建。
- 预期输出：`host list` 出现 `ssh target` 与 `orca server`；`installed` 的 agents 含 `pi`；`models` 含 `gateway/<modelId>`。
- 作用/影响/撤销：只读查询。
- 审批门：`Agent 可直接执行`。

实测的 gateway 模型条目示例：

```json
[
  {"id":"gateway/example/model-a","label":"example/model-a","isDefault":true,"efforts":["off","low","medium","high"]},
  {"id":"gateway/example/model-b","label":"example/model-b","isDefault":false,"efforts":[]}
]
```

- `efforts` 来自 `thinkingLevelMap`（`minimal:null, low, medium, high`）；`--effort` 映射为 Pi 的 `--thinking`。
- 若模型列表没有 `gateway/...`：先确认 secret 存在且占位符在沙箱内非空（`sbx exec <name> -- sh -lc 'echo ${#<apiKeyEnv>}'`），必要时重建沙箱。

## 4. 启动 Pi（terminal surface）

```bash
orca agent launch --agent pi \
  --worktree name:<worktree> \
  --environment _default_user_@<name>.sbx \
  --model gateway/<modelId> \
  --effort high \
  --prompt 'Reply with the word hello.' \
  --surface terminal --json
```

- 前置条件：第 3 节模型列表正常；操作者已批准启动（产生一次模型请求）。
- 预期输出（2026-12-28 实测）：
- `outcome.kind = "terminal"`，`receipt.detail = "Started a terminal agent, as requested."`，`prompt.outcome = "handed-to-terminal"`。
- Pi 会话文件写入卷：`/home/agent/.pi/agent/sessions/--home-agent-orca-workspaces-<repo>-<worktree>--/<timestamp>_<id>.jsonl`，含 `model_change`（`gateway` / `example/model-a`）、`thinking_level_change`（`high`）、用户 prompt 与 assistant 回复 `hello`。
- `orca agent list --environment _default_user_@<name>.sbx --json` 显示该 terminal agent，`lastAssistantMessage: "hello"`，`title: "π - <worktree>"`。

- 作用：在沙箱内启动 Pi terminal 会话并把 prompt 交给终端。
- 影响：创建 Orca 终端标签；Pi 写入会话 JSONL（卷内）；可能创建/切换 worktree 分支。
- 撤销：关闭 Orca 终端/标签；会话文件按需删除（谨慎）。
- 审批门：`需人工确认`（触发模型请求与 Orca 会话写操作）。

> **Chat surface**：部分客户端对 Pi 返回 `agent_launch_surface_unavailable`（“Pi can't open as a chat here because this client can't show this agent's chats. Start it in a terminal instead.”）。请使用 `--surface terminal`（或 Orca 设置中把 Pi 设为 terminal）。

## 5. 状态栏与终端查看

Orca 在沙箱内写入托管扩展（`~/.pi/agent/extensions/`）：

```text
orca-agent-status.ts
orca-prefill.ts
orca-titlebar-spinner.ts
```

它们与 `@erichll/pi-statusline` 共存（状态栏配置在 `extensions/pi-statusline/config.json`）。`@erichll/pi-statusline` 仅在 Pi TUI（terminal surface）显示，**不会出现在 Orca chat**。

查看终端渲染：

```bash
orca terminal list --environment _default_user_@<name>.sbx --json
orca terminal read --terminal <handle> --screen --environment _default_user_@<name>.sbx --json
```

- 前置条件：第 4 节 `agent launch` 成功。
- 预期输出：终端列表含该会话；screen 含 Pi TUI 底栏与回复。
- 作用/影响/撤销：只读。
- 审批门：`Agent 可直接执行`。

实测渲染示例（节选）：

```text
example/model-a(high)  |  ctx: #--------- 2%  |  <worktree>  |  git: <branch> ok
run ok 1s | avg 1 tok/s | cache 40% | turns 1 | ses: <1m | tok: 20.5k |  LSP Inactive
```

- 显示模型/thinking、context bar、cwd、git 分支与状态、运行状态/速度/缓存/turns/session/tokens；`LSP Inactive` 表示 `pi-lens` 未在当前项目激活（正常）。
- 状态栏配置修改：Pi TUI 中 `/statusline` 或编辑 `/home/agent/.pi/agent/extensions/pi-statusline/config.json`（卷内）；手工编辑后 `/statusline reload`。

## 6. 已知限制（实测）

1. **`orca agent read` 不可用**：返回 `agent_no_transcript`（“Orca can't read pi transcripts, so agent ... has nothing to read here.”）。读取 Pi 对话请用 Pi 会话 JSONL（卷内 `~/.pi/agent/sessions/`）或 `orca terminal read --screen`。
2. **`orca agent send` 拒绝 terminal agent**：帮助明确 “Terminal agents are refused; message one with `orca orchestration send` to its terminal handle”。`orca agent wait` 面向 chat agent。终端发送可用 `orca orchestration send --to term_<handle> ...`（按 `orca orchestration send --help`；未实机验证发送）。
3. **`orca agent list` 的 terminal 项可能 `orcaSessionId: null`**：可能出现两个 terminal 项（一个来自启动过程、一个为实际会话），实际会话带 `orcaSessionId` 且 `lastAssistantMessage: "hello"`；以 `terminalHandle`/`title`/`lastAssistantMessage` 识别。
4. **停止沙箱后 Orca 终端消失**：`sbx stop <name>` 后 `orca agent list` 返回空；`sbx` v0.57.0 **没有 `sbx start` 子命令**，用 `sbx exec <name> -- <cmd>` 或 `sbx run --name <name>` 重新启动沙箱。重启后需要重新打开/启动 Orca 终端（`orca agent launch ...`）。
5. **`sbx rm` 后重建会丢失 Orca worktree 与 remote runtime**：
   - `/home/agent/.pi/agent` 卷保留：Pi 会话 JSONL、Orca 托管扩展、状态栏配置、Pi 包、记忆等保留；
   - Orca worktree 目录（沙箱内 `/home/agent/orca/workspaces/...`）位于沙箱根文件系统，**不在卷内，重建后不存在**；
   - 重建后 `orca worktree list --environment ...` 可能报 `Could not connect to the remote Orca runtime`；需要在 Orca GUI 中重新建立 worktree/连接（或把项目放在宿主挂载的 workspace 路径下，使代码跨重建保留；Orca worktree 元数据仍需重建/重新添加）；
   - Pi 会话文件仍可在卷内找到，但恢复依赖原 worktree 路径存在。
6. **状态栏 TUI-only**：Orca chat 不显示 Pi TUI 底栏；请用 terminal surface 查看。
7. **模型 ID 含 `[` `]`**：Orca `--model gateway/<id>` 与 Pi `--model` 可能受 glob 影响；优先使用无括号模型 ID（见 `models.md`）。
8. **Windows**：`orca.exe` 路径与 GUI 行为未验证；CLI 子命令与参数以 `orca --help` 为准。

## 7. 会话恢复与重建

- **正常停止/启动（不删除沙箱）**：`sbx stop <name>` → `sbx exec <name> -- ...` 启动；文件、卷、Pi 会话保留。Orca 终端需重新打开/launch。
- **同名重建（`sbx rm` + 同名 `sbx run`）**：卷 `/home/agent/.pi/agent` 自动挂回（`sbx` 输出 `warning: existing data is retained ... and is reattached`）；Pi 会话 JSONL 保留；但 Orca worktree 与 relay 状态丢失（见第 6 节第 5 条）。
- **Pi 原生恢复**：在 worktree 目录内可用 `pi --continue`（最近会话）、`pi --resume`（会话选择器）或 `pi --session <session-file-or-id>`；Orca terminal surface 中同样可在 Pi TUI 内使用这些参数/命令。会话文件位于 `/home/agent/.pi/agent/sessions/<escaped-cwd>/`；若原 cwd/worktree 已不存在，先恢复/重建目录再恢复会话。
- **跨沙箱迁移会话**：用 `sbx cp <name>:/home/agent/.pi/agent/sessions/... <host-path>` 备份/迁移；目标沙箱放回卷内对应路径（或使用同名重建）。详细命令见 `operations.md`。
- **建议**：需要代码跨 `sbx rm` 保留时，把项目放在宿主目录并以 `--workspace /host/path` 挂载（默认挂载为读写，路径相同）；Orca 可对该挂载路径创建 worktree/项目，或接受重建后重新 clone/worktree。

## 8. 排错

| 现象 | 原因/检查 | 处理 |
|---|---|---|
| Orca Settings → SSH 看不到 `<name>.sbx` 目标 | SSH 目标只能 GUI 添加；host picker 可能不列 `*.sbx` | 按第 2 节手动 Add Target；先 `sbx setup ssh` 并测试 `ssh <name>.sbx -- echo ok` |
| `orca agent installed` 不含 `pi` | 沙箱未启动/SSH 不通/Orca 未完成 relay | 启动沙箱；重试 SSH；在 Orca 中重新连接目标/worktree |
| `orca agent models` 无 `gateway/...` | secret 缺失或沙箱未注入占位符 | 设置 secret；重建沙箱；`sbx exec ... -- sh -lc 'echo ${#<apiKeyEnv>}'` |
| `agent_launch_surface_unavailable` | 客户端不支持 Pi chat surface | 使用 `--surface terminal` |
| 终端无法启动/node-pty 错误 | 缺少编译工具 | 确认 `g++ --version`（`build-essential` 由 install hook 安装）；重建沙箱 |
| `agent_no_transcript` | Orca 不支持读取 Pi 转录 | 读会话 JSONL 或 `orca terminal read --screen` |
| `orca agent send` 拒绝 | terminal agent 不支持 agent send | 用 `orca orchestration send --to term_<handle>`（按 help）或直接在终端输入 |
| 停止后连接失败 | 沙箱已停止；无 `sbx start` | `sbx exec <name> -- true` 或 `sbx run --name <name>` 启动；再重开 Orca 终端 |
| 重建后 `Could not connect to the remote Orca runtime` | relay/worktree 在沙箱根文件系统，已随 `sbx rm` 删除 | 在 Orca GUI 重新建立 worktree/连接；必要时把项目放宿主挂载路径 |
| 状态栏不显示 | 当前是 chat surface 或状态栏扩展被禁用 | 切到 terminal surface；`/statusline on`；检查 `extensions/pi-statusline/config.json` 与 `pi config` |
| 模型 `[1m]` 无法选择 | `--model` glob/参数限制 | 使用无括号模型 ID；或在 `models.json` 配置别名 |

## 9. Orca 相关宿主机写操作与影响

| 操作 | 作用 | 影响 | 撤销/清理 | 审批门 |
|---|---|---|---|---|
| `sbx setup ssh` | 写 SSH 托管配置 | `~/.ssh/config` 托管块与 known_hosts | `sbx setup ssh remove` | `需人工确认` |
| Orca GUI Add Target / Run on | 添加 SSH 目标并在沙箱安装 relay | 写 Orca 设置；沙箱内安装 relay/托管扩展；创建 worktree | Orca 中移除目标/worktree；`sbx rm` 清除沙箱内 relay/worktree | `需人工 GUI` |
| `orca agent launch ... --surface terminal` | 启动 Pi 终端会话 | 创建 Orca 终端标签；Pi 写入会话 JSONL（卷内）；可能创建/切换 worktree 分支 | 关闭 Orca 终端/标签；删除会话文件（谨慎） | `需人工确认` |
| `sbx stop <name>` | 停止沙箱 | 停止容器；Orca 终端断开；文件与卷保留 | `sbx exec <name> -- true` 或 `sbx run --name <name>` 启动 | `需人工确认` |
| `sbx rm --force <name>` | 删除沙箱 | 删除容器、worktree 与沙箱内 relay；保留 `/home/agent/.pi/agent` 卷（会话/扩展/状态栏配置） | 同名重建挂回卷；Orca worktree 需重新建立 | `需人工确认` |
| `bash scripts/sbx/pi-sbx.sh cleanup --name <name> --yes` | 清理验证环境（沙箱 + Herdr machine；可选卷/SSH） | 删除沙箱与 Herdr 注册；默认保留卷 | 同名重建；卷/SSH 配置无法由脚本恢复 | `需人工确认`（Orca target/worktree 仍需 `需人工 GUI` 移除） |
