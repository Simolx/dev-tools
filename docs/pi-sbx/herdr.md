# Herdr 对接（Herdr TUI 与 Herdr App）

本页说明如何在宿主机用 **Herdr TUI（`hc`，herdr-core 命令行）** 与 **Herdr App（桌面窗口）** 调用运行在 Docker Sandboxes 中的 Pi Agent。两者共用同一套 `herdr-core` SSH machine 机制：宿主机 `hc machine` 注册表记录沙箱，`herdr-app` 只是它的图形客户端。

- **验证状态**：2026-12-31 在 macOS sbx 沙箱实机完成 Herdr TUI 与 Herdr App 的连接、TUI、命令与 `space.new` 验证（详见第 8 节与 `README.md`「验证状态」）；真实模型调用因宿主机 secret 被网关返回 401 未得到 `hello`；Linux 全部为文档推导未实测。
- **平台**：macOS 与 Linux 使用同一组命令；Windows 的 Herdr 流程未纳入本页支持范围。
- **版本对齐**：沙箱内 `herdr-core` 由 kit 固定为 **0.1.23**；宿主机 `hc`/Herdr App 应与之一致或兼容（同协议代）。升级任一侧时同步另一侧并重建沙箱。
- **步骤模板与审批门**：见 `README.md`「步骤模板与审批门」。

## 1. 架构与前置条件

```text
宿主机：herdr-core (hc) / Herdr App
   │  hc machine add <name>.sbx --temp   （SSH，经 ~/.ssh/config 的 sbx 托管块；机器名为 <name>）
   ▼
沙箱 <name>：~/.local/bin/herdr-core (0.1.23，kit install hook 预装) + hc 软链
   └─ hc run --on <name> ... pi
```

前置条件（按顺序）：

1. 宿主机已安装 `sbx` 并完成 `sbx login`（`setup.md`）。
2. 宿主机已执行 `sbx setup ssh`，`~/.ssh/config` 有 `<name>.sbx` 托管块；SSH 连通（见下）。
3. 沙箱已按 `setup.md`/`models.md` 创建并运行；网关 secret 已设置（Herdr 仅负责连接，模型调用仍依赖 secret）。
4. 宿主机已安装 Herdr（`hc` 与/或 Herdr App，见第 2 节）；版本与沙箱 `herdr-core` 兼容。
5. 可选：宿主机已有 `herdr-app` 窗口时，`herdr-app status` 无错误。

### 1.1 只读前置检查

- 前置：宿主机已安装 `sbx`/`hc`/`herdr-app`。
- 命令：

```bash
sbx --version
hc --version
herdr-app --version 2>/dev/null || true
ssh -o BatchMode=yes -o ConnectTimeout=15 <name>.sbx -- 'echo ok; whoami'
sbx exec <name> -- bash -lc 'herdr-core --version && command -v hc'
```

- 预期输出：
  - `hc 0.1.23`、`herdr-app <版本>`；
  - `ssh` 输出 `ok` 与 `agent`；
  - 沙箱内输出 `hc 0.1.23` 与 `/home/agent/.local/bin/hc`。
- 作用/影响/撤销：全部只读；`sbx exec` 仅可能启动已停止的沙箱。
- 审批门：`Agent 可直接执行`。

## 2. 宿主机安装 Herdr（如尚未安装）

官方安装脚本（2026-12-31 审阅）：

- 核心：`https://releases.herdr.dev/core/install.sh` — 从 `releases.herdr.dev/core/<version>/manifest.json` 下载对应平台压缩包，校验 sha256，安装到 `~/.local/bin/herdr-core` 并在无 `hc` 时创建 `~/.local/bin/hc -> herdr-core` 软链；`HC_VERSION=<x.y.z>` 固定版本，`HC_INSTALL_DIR=<dir>` 改安装目录。
- App：`https://releases.herdr.dev/app/install.sh` — macOS 安装到 `~/Applications/Herdr.app`（保留官方签名）；Linux 安装到 `~/.local/share/herdr-app`、`~/.local/bin/herdr-app` 并写入桌面启动项与图标；仅在缺少核心时安装核心。重复执行即更新。

### 2.1 仅安装核心（Herdr TUI）

- 前置：macOS（Apple Silicon）或 Linux（x86_64 / aarch64）；`curl`、`tar`。
- 命令：

```bash
curl -fsSL https://releases.herdr.dev/core/install.sh | HC_VERSION=0.1.23 sh
hc --version
```

- 预期输出：`hc 0.1.23 installed into /Users/<you>/.local/bin/herdr-core.`（Linux 为 `/home/<you>`）；`hc --version` 输出 `hc 0.1.23`。
- 作用/影响/撤销：写入 `~/.local/bin/herdr-core` 与 `~/.local/bin/hc`（若不存在）；不修改 shell 配置。撤销：`rm -f ~/.local/bin/herdr-core ~/.local/bin/hc`（已存在旧版时 installer 走 `hc update --from` 原位替换，撤销需保留旧二进制副本）。
- 审批门：`需人工确认`。

### 2.2 安装 Herdr App（含核心）

- 前置：macOS（Apple Silicon；Intel 需自行构建）或 Linux（x86_64 / aarch64）；`curl`、`tar`。
- 命令：

```bash
curl -fsSL https://releases.herdr.dev/app/install.sh | sh
herdr-app --version
```

- 预期输出：版本号输出；Herdr App 安装路径见上。
- 作用/影响/撤销：写入 `~/Applications/Herdr.app`（macOS）或 `~/.local/share/herdr-app`、`~/.local/bin/herdr-app` 与桌面启动项/图标（Linux）；首次安装若缺核心会同时安装核心到 `~/.local/bin`。撤销：删除上述路径与启动项（Linux `~/.local/share/applications` 下 herdr 条目），以及不再需要时的 `~/.local/bin/herdr-core`、`~/.local/bin/hc`、`~/.local/share/herdr-core`。
- 审批门：`需人工确认`。

> 本机（macOS）已安装 Herdr App 0.1.21（`/Applications/Herdr.app`，`herdr-app` 在 `~/.local/bin`）与 `herdr-core 0.1.23`（`~/.local/bin/hc`）。如无安装需求可跳过本节。

## 3. Herdr TUI（`hc`）调用 Pi

### 3.1 将沙箱添加为 Herdr machine

- 前置：第 1 节前置条件满足；`ssh <name>.sbx` 可用；沙箱内 `herdr-core` 为 0.1.23。
- 命令（SSH 目标为 `<name>.sbx`；`hc 0.1.23` 默认把 machine 名设为短名 `<name>`，可用 `--name` 另起别名）：

```bash
hc machine add <name>.sbx --temp
```

- 预期输出：机器添加成功（`hc machine ls --json` 的 `machines` 含 `name: "<name>"`、`target: "<name>.sbx"`、`version: "0.1.23"`；后续 `--on` 与 `hc machine rm` 使用该 `name`）。
- 作用/影响/撤销：在宿主机 Herdr 核心配置（`~/.config/herdr-core`）写入该 SSH machine 注册；不修改沙箱；`--temp` 将其标记为短生命周期沙箱机器（客户端分组显示，仍可正常使用），但 **`--temp` machine 不会出现在 Herdr App**（`herdr-app do space.new` 会报 `machines added with --temp stay out of Herdr`）；Herdr App 需见第 4.1 节方式 A 的非 `--temp` 注册。撤销：`hc machine rm <name>`（不停止沙箱）。
- 审批门：`需人工确认`。
- 说明：
  - `--install` 仅在远端没有 `hc`/版本过旧时才会拷贝/安装；本 kit 已预装 0.1.23，通常不需要。如需指定别名用 `--name <alias>`，后续 `--on` 与清理命令使用该别名。
  - 首次连接若提示需要登录（`needs_login`），执行 `hc machine login <name>`（`需人工确认`）。
  - 若提示远端核心版本不匹配，先重建沙箱（当前 kit 0.3.0）或升级宿主机 `hc`。

### 3.2 确认 machine 状态

- 命令：

```bash
hc machine ls --json
```

- 预期输出：`{"machines":[{"name":"<name>","target":"<name>.sbx",...,"state":"connected"}]}`；若刚重建沙箱，先 `hc machine rm <name>` 再重新 `hc machine add <name>.sbx`。
- 作用/影响/撤销：只读。
- 审批门：`Agent 可直接执行`。

### 3.3 在沙箱内启动 Pi（交互式）

- 前置：3.1 已添加 machine；沙箱工作目录可选择挂载的 `<workspace>`（路径与宿主一致）或 `/home/agent`。
- 命令：

```bash
hc run --on <name> --bg --name pi-check --cwd <workspace> pi
```

- 预期输出：返回终端地址（如 `<name>/t7`）；不阻塞当前命令行。
- 作用/影响/撤销：在沙箱内启动交互式 Pi 进程；写入沙箱内 Pi 会话（卷内 `/home/agent/.pi/agent/sessions/`）；不修改宿主文件。撤销：`hc kill <name>/<t>` 或 `hc kill pi-check`。
- 审批门：`需人工确认`（向沙箱发送任务会触发一次真实模型请求）。

### 3.4 读取屏幕并发送任务

- 命令：

```bash
hc read --lines 100 <name>/<t>
hc send <name>/<t> "Reply with the word hello."
hc wait <name>/<t>
hc read --lines 100 <name>/<t>
```

- 预期输出：首次 `read` 可见 Pi TUI 与状态栏底栏；发送后 `wait` 等待 Pi 本轮结束或超时；再次 `read` 可见回复 `hello`（secret 被网关拒绝时显示 `Error: 401 Consumer authentication failed.`）。
- 作用/影响/撤销：`read`/`wait` 只读；`send` 向 Pi 会话粘贴文本并回车（一次模型调用）。撤销：会话内容保留，`hc interrupt <name>/<t>` 可停止当前轮次。
- 审批门：`read`/`wait` 为 `Agent 可直接执行`；`send` 为 `需人工确认`（会产生模型请求）。
- 说明：`hc run` 直接带模板任务时以 `hc --skill` 与模板文件为准；普通程序启动后先用 `hc read` 确认就绪再 `hc send`，避免对启动中的 TUI 发送丢失输入。任务也可以直接在 Pi TUI 中键入。

### 3.5 沙箱内一次命令验证（不进入交互）

- 命令：

```bash
hc exec --on <name> pi --version
hc exec --on <name> bash -lc 'uv --version && uv python find 3.15.3'
hc exec --on <name> bash -lc 'printf "%s %s\n" "${#PI_GATEWAY_API_KEY}" "$UV_PYTHON"'
```

- 预期输出：Pi 版本（1.12.x）、`uv 0.14.0`、含 `3.15.3` 的解释器路径（`python` 命令不一定指向 uv 管理的解释器，统一用 `uv run python` 或 `uv python find`）。
- 作用/影响/撤销：在沙箱内非交互执行，只读；不创建交互终端。
- 审批门：`Agent 可直接执行`。

## 4. Herdr App 调用 Pi

Herdr App 与 `hc` 共用宿主机 Herdr 核心的 machine 注册表（`hc machine ls` 可见）。有两种方式把沙箱作为 machine 加入：

### 4.1 添加 machine（二选一）

**方式 A：CLI（推荐，可重复执行）**

```bash
hc machine add <name>.sbx          # Herdr App 需要非 --temp；机器名为 <name>
```

- 作用/影响/撤销/审批门：同 3.1（去掉 `--temp`，否则 Herdr App 不显示该 machine）。
- 说明：CLI 添加非 `--temp` machine 后 Herdr App 的机器列表/侧栏会出现该 machine（窗口按秒刷新）；若只使用 Herdr TUI，可继续用 `--temp`。

**方式 B：Herdr App GUI**

1. 打开 Herdr App → **Settings → Machines** → **Add machine**。
2. 列表来自 `~/.ssh/config` 的命名主机，选择 `<name>.sbx`。
3. 若该行提示需要登录、新主机键或安装 herdr-core，按界面给出的命令在终端执行后等待刷新。

- 前置：已 `sbx setup ssh`，且 `<name>.sbx` 出现在 `~/.ssh/config` 命名主机中。
- 预期输出：Machines 中出现 `<name>`（源自 SSH 目标 `<name>.sbx`），状态随 SSH 连通变为可用。
- 作用/影响/撤销：写入 Herdr machine 注册（与方式 A 相同）；`Settings → Machines` 可移除或重命名。撤销：`hc machine rm <name>` 或在 Settings 移除。
- 审批门：`需人工 GUI`。

### 4.2 在沙箱 machine 上创建 space 并启动 Pi

**方式 A：CLI**

```bash
herdr-app do space.new \
  --name pi-<name> \
  --machine <name> \
  --folder <workspace> \
  --argv '["pi"]' \
  --task "Reply with the word hello."
```

- 前置：Herdr App 可见的 machine `<name>` 已添加且已连接（不能用 `--temp`；先 `hc machine add <name>.sbx` 或 GUI Settings → Machines）；`<workspace>` 是沙箱内存在的目录（挂载工作区路径与宿主一致；默认可用 `/home/agent`）。
- 预期输出：Herdr 窗口出现名为 `pi-<name>` 的 space，位于该远程 machine，首个 tab 启动 Pi 并收到任务文本。
- 作用/影响/撤销：在 Herdr 中创建 space/tab 并在沙箱内启动 Pi；写入沙箱内 Pi 会话（卷内）。撤销：在 Herdr 关闭该 space（`space.close`，会结束其终端），或 `hc kill` 对应终端；不删除沙箱。
- 审批门：`需人工确认`（发送 `--task` 会触发模型请求；不加 `--task` 仅启动 Pi TUI 时风险更低）。

**方式 B：Herdr App GUI**

1. 在 Herdr 窗口新建 space（`space.new` 快捷键或菜单），machine 选择 `<name>`（需先以非 `--temp` 添加或在 Settings → Machines 添加）。
2. 在 space 内新建 tab/pane，通过 agent 菜单选择 Pi（Herdr 会在远程 Unix 用户的登录 shell 中查找并启动 `pi`）。
3. 在 Pi TUI 中输入任务并回车。

- 预期输出：space 在侧栏归入 `<name>` 机器分组；Pi TUI 底栏显示模型/thinking/context/目录/git 等信息。
- 作用/影响/撤销：同 CLI 方式；GUI 中关闭 space/tab 结束终端。
- 审批门：`需人工 GUI`。

### 4.3 验证与读取输出

```bash
herdr-app ls
herdr-app status
hc ls --json
hc read --lines 100 <name>/<t>
```

- 预期输出：`herdr-app ls` 列出 spaces > tabs > terminals（含该远程 space，`machine` 为 `<name>`）；`herdr-app status` 的 `errors` 为空；`hc ls` 显示远程终端 `<name>/<t>`；`hc read` 显示 Pi 状态栏与任务/回复（模型凭据有效时为 `hello`；secret 被网关拒绝时显示 `401 Consumer authentication failed.`）。
- 作用/影响/撤销：只读。
- 审批门：`Agent 可直接执行`。
- 截图（可选）：`herdr-app shot /tmp/herdr-<name>.png` 保存当前窗口画面（只写指定文件）。

## 5. 沙箱内 herdr-core：kit 预装与人工等价步骤

### 5.1 kit 预装（默认）

`sbx/pi-env/hooks/install-agent.sh` 在创建沙箱时执行：

```sh
curl -fsSL --retry 3 https://releases.herdr.dev/core/install.sh | env HC_VERSION=0.1.23 HC_INSTALL_DIR="$HOME/.local/bin" sh
```

- 网络：`pi-env.yaml` 的 `install.allow` 含 `releases.herdr.dev:443`（仅 install 阶段）；`runtime.allow` 不放行该域。
- 结果：`~/.local/bin/herdr-core`（`hc 0.1.23`）与 `~/.local/bin/hc` 软链；sudo 可用时另在 `/usr/local/bin` 建 `herdr-core`/`hc` 软链，保证 `hc machine add` 的非登录 SSH 命令也能找到；`/etc/sandbox-persistent.sh` 的 PATH 已含 `~/.local/bin`。
- 路径说明：Linux 官方安装脚本把二进制安装到 `~/.local/bin/herdr-core`（`~/.local/share/herdr-core/current` 是 macOS Herdr Core.app 包的布局）；`hc` 与 `herdr-core` 软链均位于 `~/.local/bin`（需要时镜像到 `/usr/local/bin`）。
- 环境变量：install hook 还会把当前 `apiKeyEnv` 的占位符（非真实密钥）写入 `/etc/sandbox-persistent.sh`（`export $apiKeyEnv=<placeholder>`），因为通过 SSH 启动的 `herdr-core serve` 不会继承沙箱初始环境；实测若无此行，Herdr 启动的 Pi 会报 `No API key found for the selected model`。验证：`hc exec --on <name> bash -lc 'echo ${#<apiKeyEnv>}'` 应非 0。
- 验证：`sbx exec <name> -- bash -lc 'herdr-core --version && hc --version'` 期望两行均为 `hc 0.1.23`；`bash scripts/sbx/pi-sbx.sh doctor --name <name>` 含 `PASS: herdr-core (0.1.23)`。
- 审批门：`Agent 可直接执行`（只读检查）。

### 5.2 人工等价步骤（不重建沙箱时补装/升级）

沙箱运行时网络策略不放行 `releases.herdr.dev`，因此在宿主机下载 Linux 二进制再 `sbx cp` 进沙箱：

- 前置：宿主机能访问 `releases.herdr.dev`；确认沙箱架构（Apple Silicon 宿主上的 Linux 沙箱通常为 `aarch64`，x86_64 宿主为 `x86_64`；可用 `sbx exec <name> -- uname -m` 核对）。
- 命令（把 `linux-aarch64` 换成 `linux-x86_64` 以匹配）：

```bash
mkdir -p /tmp/herdr-core-0.1.23
curl -fsSL https://releases.herdr.dev/core/0.1.23/herdr-core-linux-aarch64.tar.gz -o /tmp/herdr-core-0.1.23/hc.tar.gz
printf '%s  %s\n' 7ea2d4a3ed1d5b8b93331f72666aabf6e219dc73c1791a84ab4ff4a6ef93483d /tmp/herdr-core-0.1.23/hc.tar.gz | shasum -a 256 -c -
tar -xzf /tmp/herdr-core-0.1.23/hc.tar.gz -C /tmp/herdr-core-0.1.23
sbx cp /tmp/herdr-core-0.1.23/herdr-core <name>:/home/agent/.local/bin/herdr-core
sbx exec <name> -- bash -lc 'chmod 755 ~/.local/bin/herdr-core && ln -sf herdr-core ~/.local/bin/hc && herdr-core --version'
```

（`linux-x86_64` 的 sha256 为 `c2779a183d8dae5183e08a3492b7fcb24e95d5da26386428365a884a9c02066d`；Linux 宿主机无 `shasum` 时改用 `sha256sum -c -`。）

- 预期输出：`shasum` 校验 `OK`；最后一行 `hc 0.1.23`。
- 作用/影响/撤销：下载临时文件到 `/tmp`；向沙箱写入 `~/.local/bin/herdr-core` 与 `hc` 软链（沙箱根文件系统，不跨 `sbx rm` 保留）。撤销：`sbx exec <name> -- rm -f ~/.local/bin/herdr-core ~/.local/bin/hc`；`rm -rf /tmp/herdr-core-0.1.23`。
- 审批门：`sbx cp` 与沙箱内 `chmod/ln` 为 `需人工确认`；下载与校验为 `Agent 可直接执行`。

## 6. 已知限制

1. **版本耦合**：宿主机 `hc`/Herdr App 与沙箱 `herdr-core` 需同代兼容；沙箱固定 0.1.23。升级时同时修改 `sbx/pi-env/hooks/install-agent.sh` 的 `HC_VERSION`、`docs/pi-sbx/README.md` 版本表并重建沙箱；宿主机 `hc update` 到对应版本。
2. **不跨 `sbx rm`**：沙箱内 `herdr-core`、终端状态、Herdr 远端记录位于沙箱根文件系统；同名重建后 install hook 重新安装 `herdr-core 0.1.23`，但核心身份变化。宿主机注册的 machine 可能需要移除后重新 `hc machine add`（Herdr App 侧栏会提供 Connect/重新配对入口）。Pi 会话与配置在卷 `/home/agent/.pi/agent` 内保留。
3. **`sbx stop` 后连接断开**：`sbx` v0.57.0 没有 `sbx start`；用 `sbx exec <name> -- true` 或 `sbx run --name <name>` 启动沙箱后再连接；远端终端需重新打开（`hc run --on ...` 或 Herdr App 重新打开 tab）。
4. **运行时网络**：沙箱运行时不放行 `releases.herdr.dev`；不要在沙箱内直接运行安装脚本（会失败），用 kit 重建或第 5.2 节宿主机下载 + `sbx cp`。
5. **`--temp` 机器**：Herdr 将其标记为短生命周期（客户端单独分组显示）；不会自动删除，仍需 `hc machine rm` 清理（或 `pi-sbx.sh cleanup`）。实测 `herdr-app 0.1.21` 不显示 `--temp` machine（`space.new` 报 `machines added with --temp stay out of Herdr`）；使用 Herdr App 时请以非 `--temp` 方式 `hc machine add <name>.sbx` 或在 Settings → Machines 添加。
6. **Linux 服务器登出保护**：Herdr 可能提示远端程序会在登出时停止并给出 `sudo loginctl enable-linger <user>`（仅 Linux 宿主机/服务器场景）；沙箱容器内由 Docker 托管，通常无需此步；未实机验证。
7. **Herdr App GUI 设置项**：Settings → Machines 的界面以实际版本为准；CLI `hc machine add` 是等价且可复现的方式。
8. **验证状态**：macOS sbx 沙箱的 Herdr TUI/App 连接与 UI 已在 2026-12-31 实机验证；模型回复因宿主 secret 被网关拒绝返回 401（非 Herdr 问题）；Linux 全部为文档推导未实测。详见第 8 节。

## 7. 排错

| 现象 | 检查 | 处理 |
|---|---|---|
| `hc machine add` 报 SSH 连接失败 | `ssh -o BatchMode=yes <name>.sbx -- echo ok`；`sbx ls` 沙箱是否运行；`~/.ssh/config` 是否有托管块 | 启动沙箱；`sbx setup ssh`（`需人工确认`）；重新添加 |
| 提示远端缺少 herdr-core / 版本过旧 | `sbx exec <name> -- bash -lc 'herdr-core --version'`；查看 `/var/log/sbx-kits/pi-env/install-1.log` 中 herdr-core 安装行 | 重建沙箱（当前 kit 0.3.0）；或按 5.2 节 `sbx cp` 补装 0.1.23 |
| herdr-core 安装期被网络策略拒绝 | `sbx policy log <name>`；确认 `pi-env.yaml` `install.allow` 含 `releases.herdr.dev:443` | 更新 kit 后重建；不要给运行时放行该域 |
| machine 显示 `needs_login` | 宿主机凭据/登录提示 | `hc machine login <machine>`（`需人工确认`） |
| machine 状态 `unreachable` | 沙箱已停止或 `sbx exec` 启动后远端核心尚未就绪 | 启动沙箱；稍后 `hc machine ls`；必要时 `hc machine rm` + 重新 `add` |
| `hc run --on` 提示找不到 `pi` | 远端 shell PATH | `sbx exec <name> -- bash -lc 'command -v pi'`；确认持久 env 已加载；重试 |
| 重建沙箱后 Herdr 仍显示旧机器 | 远端核心身份变化 | `hc machine rm <name>` 后重新 `hc machine add <name>.sbx --temp`（或非 temp 以在 Herdr App 可见）；Herdr App 中按提示 Connect 重新配对 |
| Herdr 中 Pi 报 `No API key found for the selected model` | 沙箱初始环境中的占位符未进入 SSH 启动的 herdr-core 会话 | kit 0.2.0 已把 `apiKeyEnv` 占位符写入 `/etc/sandbox-persistent.sh`；重建沙箱并确认 `hc exec --on <name> bash -lc 'echo ${#<apiKeyEnv>}'` 非 0 |
| `herdr-app` 报 `machines added with --temp stay out of Herdr` | Herdr App 不显示 `--temp` machine | 重新以非 `--temp` 添加（`hc machine add <name>.sbx`）或在 Herdr App Settings → Machines 添加；之后用 `--machine <name>` 调 `space.new` |
| Pi 启动后 `pi --list-models` 无 gateway | 不是 Herdr 问题，secret 缺失或沙箱创建时未注入 | 见 `models.md` 第 7、10 节；设置 secret 后重建沙箱 |
| `herdr-app do space.new` 报 unknown argument 或 machine 不存在 | 参数名以 `herdr-app commands` 为准；machine 名以 `hc machine ls` 为准 | `herdr-app commands` 查看 `space.new`；先添加 machine |
| `herdr-app ls` 看不到远程 space | machine 未连接或窗口未启动 | `herdr-app status`；`hc machine ls`；启动 Herdr App 窗口后重试 |

## 8. 验证记录

本地与容器验证（2026-12-31，非 sbx 沙箱）：
- Debian 容器（`debian:latest`，linux/aarch64）执行与 `install-agent.sh` 相同的安装步骤：`pipx install --force uv==0.14.0` → `uv 0.14.0 (aarch64-unknown-linux-gnu)`；`uv python install 3.15.3` → `uv python find 3.15.3` 返回 `/root/.local/share/uv/python/cpython-3.15.3-linux-aarch64-gnu/bin/python3.15`；herdr-core 0.1.23 官方安装脚本（sha256 校验）成功，`herdr-core --version` 与 `hc --version` 均为 `hc 0.1.23`，`readlink ~/.local/bin/hc` 为 `herdr-core`。
- 同一容器内 `uv init` / `uv add six` / `uv run python`（Python 3.15.3）成功；Poetry 格式项目 `uvx migrate-to-uv` + `uv sync` 成功。
- 本地自动化：`node --test sbx/pi-env/tests/`、`bash -n`、`bash scripts/sbx/tests/pi-sbx.test.sh` 全部通过；`cleanup --dry-run` 预览输出符合预期。kit 0.3.0 增量（pstack-claude、mattpocock 27 技能、Bun 1.5.0、commander 缓存、pstack-models.md）已于 2027-01-01 在沙箱 `pi-verify-20270101` 实机验证，见 `README.md`「验证状态」。

macOS sbx 沙箱实机（2026-12-31，沙箱 `pi-verify-20261231`，`sbx` v0.57.0、`hc` 0.1.23、`herdr-app` 0.1.21）：
- 前置：`sbx setup ssh` 初始因 `feature.ssh` 未启用失败（`the sandboxd SSH endpoint is disabled or unavailable`）；批准并执行 `sbx settings set feature.ssh true && sbx daemon restart` 后成功；`ssh -o BatchMode=yes pi-verify-20261231.sbx -- 'echo ok; whoami'` 输出 `ok` / `agent`。
- 沙箱内 herdr-core：`doctor` 的 `PASS: herdr-core (0.1.23)` 与 `PASS: hc (0.1.23)`；`~/.local/bin/hc -> herdr-core`。
- Herdr TUI：
  - `hc machine add pi-verify-20261231.sbx --temp` 成功；`hc 0.1.23` 默认 machine 名为短名 `pi-verify-20261231`（`target: pi-verify-20261231.sbx`），`hc machine ls --json` 显示 `state: connected`、`version: 0.1.23`。
  - `hc run --on pi-verify-20261231 --bg --name pi-check --cwd /tmp/pi-verify-20261231-ws pi` 返回 `pi-verify-20261231/t1`。
  - `hc read --lines 100 pi-verify-20261231/t1` 显示 Pi TUI、`[Extensions]` 与状态栏（网关默认模型 `<model-id>`）。
  - `hc send pi-verify-20261231/t1 "Reply with the word hello."` → `{"started":true,...}`；`hc wait` 返回 `{"ended":true,"status":"error","turn":1,...}`；`hc read` 显示 `Error: 401 Consumer authentication failed.`（网关拒绝当前 secret，非 Herdr 连接问题）。
  - `hc exec --on pi-verify-20261231 pi --version` → `1.12.0`；`hc exec --on pi-verify-20261231 bash -lc 'printf "%s %s" "${#PI_GATEWAY_API_KEY}" "$UV_PYTHON"'` → `23 3.15.3`。
  - 修复记录：首次 Herdr 启动 Pi 报 `No API key found for the selected model`（`hc exec` 中占位符长度为 0）；kit 在 `/etc/sandbox-persistent.sh` 持久化 `apiKeyEnv` 占位符后重建，占位符可见，状态栏显示网关模型。
- Herdr App：
  - `--temp` machine 不进入 Herdr App：`herdr-app do space.new --machine pi-verify-20261231 ...` 报 `Herdr has no machine called pi-verify-20261231 ... machines added with --temp stay out of Herdr`。
  - 改为非 `--temp` 的 `hc machine add pi-verify-20261231.sbx` 后，`herdr-app do space.new --name pi-verify-20261231 --machine pi-verify-20261231 --folder /tmp/pi-verify-20261231-ws --argv '["pi"]' --task "Reply with the word hello." --focus false` 返回 `space: pi-verify-20261231/sp22807d70df58da0cbd99097b0ba47788`、`terminal: pi-verify-20261231/t2`。
  - `herdr-app ls` 列出该远程 space（`machine: pi-verify-20261231`）；`herdr-app status` 的 `errors` 为空；`hc read --lines 80 pi-verify-20261231/t2` 显示 Pi 状态栏、任务与 `Error: 401 Consumer authentication failed.`。
  - `herdr-app do space.close --id pi-verify-20261231/sp22807d70df58da0cbd99097b0ba47788 --confirmed true` 返回 `{"ok":true}`，远程 space 移除（仅保留 Herdr App 的 recent 记录）。
- 真实模型调用（`pi -p "Reply with the word hello."`）：**失败**，输出 `401 Consumer authentication failed.`。网关 `/v1/models` 带占位符返回 `X-Auth-Failure: key_auth:unknown_api_key`，不带认证头返回 `missing_api_key`；`sbx secret ls` 显示宿主机存在该 host 的 `PI_GATEWAY_API_KEY`，但网关拒绝该 secret 值（疑为过期/失效）。需操作者用隐藏输入更新 secret 后复测。
- 清理：`cleanup --name pi-verify-20261231 --dry-run` 预览正确；`cleanup --name pi-verify-20261231 --volume --ssh-config --yes` 成功移除沙箱、Herdr machine、保留卷与 SSH 配置；清理后 `sbx ls --json` 为 `[]`、`hc machine ls --json` 为 `{"machines":[]}`、`sbx volume ls` 无保留卷、Herdr App 无验证 space。
- 未执行：Orca 回归（操作者跳过 Orca GUI Add Target）；Linux、Windows 实机验证。

复测模板（模型 secret 更新后填写）：

```text
环境：<OS/架构>；sbx：<版本>；hc：<版本>；herdr-app：<版本>；日期：<YYYY-MM-DD>
前置：ssh <name>.sbx=ok/agent；沙箱内 herdr-core=<版本>；hc 软链=存在/缺失
Herdr TUI：machine add=<成功/失败>；machine ls state=<connected/...>；hc run pi=<终端地址>；
           read 看到 Pi TUI/状态栏=<是/否>；send hello=<回复 hello/其他>；hc exec pi --version=<版本>
Herdr App：machine 可见=<是/否>；space.new --machine=<space 名>；Pi 启动=<是/否>；读取输出=<hello/其他>
uv 冒烟：uv --version=<0.14.0>；uv python find 3.15.3=<路径>；uv sync/uv add/uv run=<结果>
清理：pi-sbx.sh cleanup=<结果>；hc machine rm=<结果>；人工项（Herdr App space / Orca 目标）=<完成/未完成>
未验证项（如实列出）：
```

## 9. 验证环境清理

顺序与命令（清理前确认 `herdr-app ls`、`hc ls`、`sbx ls` 中哪些属于本次验证）：

1. 关闭 Herdr App 中为验证创建的 space（GUI 或 `herdr-app do space.close`，按 `herdr-app commands` 的参数），以及 Orca 中验证用 worktree/终端。`需人工 GUI`。
2. 移除沙箱、Herdr machine 注册；可选删除保留卷/SSH 配置：

```bash
bash scripts/sbx/pi-sbx.sh cleanup --name <name> --dry-run        # 预览（只读）
bash scripts/sbx/pi-sbx.sh cleanup --name <name> --yes            # 必做：sbx rm --force + hc machine rm <name>
# 可选：
#   --machine <alias>     添加 machine 时用了 --name 的自定义别名
#   --volume              永久删除 /home/agent/.pi/agent 卷（会话/配置不可恢复）
#   --ssh-config          同时执行 sbx setup ssh remove
```

- 预期输出：`sbx rm --force <name>`、`hc machine rm <name>` 执行；若 machine 未注册则打印 `not registered; skipping`；若存在 Herdr App space 仍会提示人工关闭；最后打印仍需人工处理项（Herdr App space、Orca 目标/worktree）。
- 作用/影响/撤销：删除沙箱容器与非卷文件（含沙箱内 herdr-core）；移除 Herdr machine 注册；默认保留卷；`--volume` 不可恢复；`--ssh-config` 移除 `~/.ssh/config` 托管块（不影响沙箱，可重新 `sbx setup ssh`）。撤销：同名重建沙箱并重新添加 machine；卷/SSH 配置无法由脚本恢复。
- 审批门：`--dry-run` 为 `Agent 可直接执行`；实际执行为 `需人工确认`（含 `--volume` 时确认提示会明确"永久删除"）。

| 清理对象 | 命令/位置 | 作用 | 影响 | 撤销 | 审批门 |
|---|---|---|---|---|---|
| 验证沙箱 | `sbx rm --force <name>`（`cleanup` 内置） | 删除沙箱及非卷文件 | Pi 卷保留；Orca/Herdr 沙箱内状态丢失 | 同名重建 | `需人工确认` |
| Herdr machine 注册 | `hc machine rm <machine>`（默认 `<name>`，`cleanup` 内置；未注册则跳过并提示） | 从宿主机 Herdr 核心移除 machine | 不影响沙箱与远端终端进程 | `hc machine add <name>.sbx --temp`（或非 temp） | `需人工确认` |
| 保留卷 | `cleanup --volume` → `sbx volume ls -q --sandbox <name>` + `sbx volume rm --force <volume>` | 删除 `/home/agent/.pi/agent` 数据 | 会话/配置/Pi 包永久丢失 | 不可恢复，需事先 `sbx cp` 备份 | `需人工确认` |
| SSH 托管配置 | `cleanup --ssh-config` → `sbx setup ssh remove` | 移除 `~/.ssh/config` 托管块 | 所有 `*.sbx` SSH 别名不可用 | `sbx setup ssh` | `需人工确认` |
| Herdr App space | Herdr GUI 或 `herdr-app do space.close` | 关闭验证 space 并结束其终端 | 仅验证 space | 重新创建 | `需人工 GUI` 或 `需人工确认` |
| Orca 目标/worktree | Orca GUI 移除 target/worktree | 移除验证用 Orca 配置 | 仅验证配置 | 重新 Add Target / 创建 worktree | `需人工 GUI` |
