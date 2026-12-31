# 宿主机准备（macOS / Linux / Windows）

本页覆盖宿主机上安装 `sbx`、登录、SSH 配置、共享技能、buildx 前置条件与验证，以及 Herdr / Orca 宿主机前置索引。步骤统一使用 `README.md` 的模板：`前置条件 → 命令 → 预期输出 → 作用/影响/撤销 → 审批门`；审批门为 `Agent 可直接执行` / `需人工确认` / `需人工 GUI` / `需人工输入密钥`。

- 已验证（2026-12-28）：macOS、`sbx` v0.57.0 的安装/登录/SSH/skills/buildx/创建流程。
- 验证状态（2026-12-31，kit 0.2.0）：macOS 实机已完成沙箱创建、install hooks、`doctor` 全 PASS、uv 工作流、Herdr TUI/App 与 `cleanup --volume --ssh-config`；真实模型调用因宿主 secret 被网关返回 401 未通过；Orca 回归本轮跳过（操作者跳过 GUI）。（2027-01-01，kit 0.3.0）：同一路径完成沙箱创建、`doctor` 全 PASS（pstack-claude/mattpocock 27 技能/Bun 1.5.0/commander 缓存/pstack 模型表）、技能与 pstack 脚本冒烟与清理。详见 `README.md`「验证状态」。
- 未实机验证：Linux（Ubuntu 24.04+ 等）与 Windows 11 x64；按官方文档与 `sbx --help` 整理，遇到差异以 `doctor` 与 `troubleshooting.md` 为准。
- Orca Linux 支持：Orca 官方 README 标注支持 macOS / Windows / Linux；本仓库只在 macOS 实测过 Orca，Linux Orca 步骤为文档推导，未实机验证。
- Herdr 宿主机安装（`hc` / Herdr App）见 `herdr.md` 第 2 节；如需 Herdr，请在 `sbx setup ssh` 之后按该节安装并核对版本（建议 `hc 0.1.23`、`herdr-app 0.1.21`）。
- 文档中的 `<name>`、`<gateway-host>`、`<apiKeyEnv>`、`<proxy-port>` 为占位符；不要把真实密钥写入命令参数。

## 1. 通用前置条件

前置条件：Docker 引擎/Docker Desktop 可用（`docker info` 成功）；宿主机可访问网关与包仓库（或配置代理）。

1. Docker 引擎/Docker Desktop 可用（`docker info` 成功）。
2. 已安装 `sbx` v0.57.0（见各平台安装）。
3. 已登录 Docker：`sbx login`（或 `sbx ls` 不再提示登录）。
4. 若使用 source-form kit（本仓库 `sbx/pi-env`），宿主机 buildx 必须支持 OCI exporter（见第 5 节）。
5. 网关 API key 由操作者本人准备，稍后用 `sbx secret set-custom` 隐藏输入；**AI Agent 不接触明文 key**。
6. 如要使用 Herdr，宿主机安装 `hc`（与沙箱内 `herdr-core 0.1.23` 兼容）；如要使用 Orca，按 `orca.md` 安装并在 GUI 添加 SSH 目标。

## 2. macOS（Apple Silicon）

### 安装

```bash
brew trust docker/tap
brew install docker/tap/sbx
sbx --version
```

- 前置条件：macOS（Apple Silicon 或 Intel）、已安装 Homebrew。
- 预期输出：`sbx --version` 输出 `sbx version v0.57.0` 或更新版本。
- 作用：安装 `sbx` CLI 到 Homebrew 路径。
- 影响：写入 Homebrew 安装目录与 PATH 入口；不创建沙箱。
- 撤销：`brew uninstall docker/tap/sbx`。
- 审批门：`需人工确认`。

### 登录与基础配置

```bash
sbx login
sbx setup ssh
sbx skills add cloudflare/security-audit-skill --force
```

实测提示（macOS，`sbx` v0.57.0）：若 `sbx setup ssh` 报 `the sandboxd SSH endpoint is disabled or unavailable`，需先启用本地 SSH 端点：

```bash
sbx settings set feature.ssh true
sbx daemon restart
sbx setup ssh
```

- 前置条件：宿主机已安装 `sbx` 并可登录；了解重启 sandboxd 会影响运行中的沙箱连接。
- 预期输出：`sbx settings get feature.ssh` 显示 enabled；`sbx setup ssh` 输出 `SSH Status: enabled`。
- 作用：开启 sandboxd SSH 端点，使 `ssh <name>.sbx`、`sbx setup ssh`、Herdr 与 Orca 可用。
- 影响：写入 `feature.ssh` 用户覆盖并重启 sandboxd（运行中沙箱终端/连接会短暂中断；当前无沙箱时无影响）。
- 撤销：`sbx settings unset feature.ssh && sbx daemon restart`。
- 审批门：`需人工确认`。

| 命令 | 作用 | 影响 | 撤销/清理 | 审批门 |
|---|---|---|---|---|
| `sbx login` | Docker 账号登录 | 在宿主机凭证存储写入登录态 | `sbx logout` | `需人工确认` |
| `sbx setup ssh` | 生成 `*.sbx` SSH 托管配置 | 写入 `~/.ssh/config` 托管块与 known_hosts 包含文件；不写私钥 | `sbx setup ssh remove` | `需人工确认` |
| `sbx skills add cloudflare/security-audit-skill --force` | 把 `security-audit` 加入共享技能库 | 写入宿主共享技能库（macOS：`~/Library/Application Support/com.docker.sandboxes/sandboxes/agent-skills`）；所有沙箱只读可见；首次需访问 GitHub | `sbx skills rm --force security-audit` | `需人工确认` |

`sbx skills add` 若提示同名 skill 已由仓库中其他 `SKILL.md` 提供（可能提示 `bench/audit-variants/lean/SKILL.md` 冲突警告），仍会加入 `security-audit`；用 `sbx skills ls` 确认。

### 验证

```bash
sbx --version
sbx ls --json
sbx skills ls
grep -n "sbx" ~/.ssh/config
```

- 预期输出：`sbx version v0.57.0`；`sbx ls --json` 返回 JSON（可为空数组）；`sbx skills ls` 含 `security-audit`；`~/.ssh/config` 含托管 `*.sbx` 块（具体块由 `sbx setup ssh` 生成）。
- 作用/影响/撤销：全部只读。
- 审批门：`Agent 可直接执行`。

## 3. Windows 11 x64

> 未在 Windows 实机验证；以下命令按官方安装文档整理，`scripts/sbx/pi-sbx.ps1` 仅静态审查。首次使用请在 PowerShell 中逐步验证。

### 系统与 Docker

1. 启用 Windows Hypervisor Platform（管理员 PowerShell，需重启）：

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -All
```

- 前置条件：Windows 11 x64、管理员 PowerShell。
- 预期输出：操作成功并提示重启。
- 作用：启用 Windows Hypervisor Platform，供 Docker Sandboxes 使用虚拟化。
- 影响：修改 Windows 可选功能，需要管理员权限并重启。
- 撤销：`Disable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform`（重启）。
- 审批门：`需人工确认`（未实机验证）。

2. 安装 Docker Desktop（含 WSL2 或 Hyper-V 后端）并确认 `docker info` 成功。

### 安装 sbx

```powershell
winget install -h Docker.sbx
sbx --version
```

- 前置条件：Windows 11 x64、已安装 App Installer（winget）。
- 预期输出：`sbx --version` 输出版本号。
- 作用：通过 WinGet 安装 `sbx` CLI（per-user MSI）。
- 影响：安装到用户目录并写入 PATH；不创建沙箱。
- 撤销：`winget uninstall Docker.sbx`（或“设置 → 应用”卸载）。
- 审批门：`需人工确认`（未实机验证）。

### 登录与配置

```powershell
sbx login
sbx setup ssh
sbx skills add cloudflare/security-audit-skill --force
```

影响/撤销同 macOS 表。Windows 上 SSH 目标为 `<name>.sbx`；Orca 需使用 `orca.exe`，并在 Orca Settings → SSH 中添加目标（GUI-only，见 `orca.md`）。

### 运行脚本

```powershell
# 需要 PowerShell 7.3+（pwsh）；Windows PowerShell 5.1 不支持本脚本的参数转义方式
.\scripts\sbx\pi-sbx.ps1 prepare -GatewayHost <gateway-host> -ApiKeyEnv <apiKeyEnv>
.\scripts\sbx\pi-sbx.ps1 create -Name <name> -Workspace C:\path\to\workspace `
  -GatewayHost <gateway-host> -GatewayUrl https://<gateway-host>/v1 `
  -ModelId <model-id> -ApiKeyEnv <apiKeyEnv> -Yes
.\scripts\sbx\pi-sbx.ps1 doctor -Name <name>
```

`-DryRun` 只打印命令与影响；`-FromEnv VAR` 从宿主机环境变量读取密钥并走 stdin；交互输入使用 `Read-Host -AsSecureString`。注意：脚本在 Windows 主机上未实机执行，若遇 PowerShell 转义/参数问题，可直接使用 `sbx` 原生命令（`docs/pi-sbx/ai-agent-runbook.md` 提供等价命令）。

## 4. Linux（Ubuntu 24.04+，未实机验证）

> 以下步骤按 Docker / sbx / Orca / Herdr 官方资料与 CLI 帮助整理，**未在 Linux 实机验证**；执行后以 `doctor`、`sbx ls`、`hc machine ls`、Orca GUI 结果为准。

### 系统与 Docker

1. 确认 KVM 可用：`ls -l /dev/kvm` 存在；如无，安装并启用：

```bash
sudo apt-get update
sudo apt-get install -y qemu-kvm libvirt-daemon-system
```

- 前置条件：Linux 宿主机、sudo 权限。
- 预期输出：`/dev/kvm` 存在，KVM 模块加载。
- 作用：安装 KVM 虚拟化组件。
- 影响：写入系统包与内核模块；需要 sudo；可能需要重启/加入 `kvm` 组。
- 撤销：`sudo apt-get remove --purge qemu-kvm libvirt-daemon-system`（按需）。
- 审批门：`需人工确认`。

2. 安装 Docker Engine 与 sbx（以下 Linux 命令未实机验证，按官方文档整理）：

```bash
curl -fsSL https://get.docker.com | SBX=1 sh
```

- 前置条件：Linux 宿主机、sudo/root 权限、可访问 get.docker.com。
- 预期输出：`docker info` 成功，`sbx --version` 输出版本号。
- 作用：官方便捷脚本安装 Docker Engine 并带 `sbx` 组件。
- 影响：写入系统包、systemd 服务与 `/usr/bin/sbx` 等；需要 sudo/root；会启动 Docker 服务。
- 撤销：按 Docker 官方卸载步骤移除 `docker-ce` 等包；`sbx` 包一并移除。
- 审批门：`需人工确认`。
- 若宿主机已有 Docker Engine：按官方 apt 仓库说明安装 `docker-sbx` 包（`sudo apt install docker-sbx`），不要重复运行便捷脚本。

### buildx 前置条件（Linux 同样适用）

如 `docker buildx ls` 当前 builder 为 `docker` driver，需创建 `docker-container` builder（见第 5 节；审批门：`需人工确认`）。

### Orca（Linux）

Orca 官方 README 标注支持 Linux（macOS / Windows / Linux）。按官方下载页 <https://orca.dev/download> 安装 Linux 客户端与 CLI，然后按 `orca.md` 操作（Settings → SSH Add Target 为 GUI 专用）；本仓库未在 Linux 实机验证。

### 登录与配置

```bash
sbx login
sbx setup ssh
sbx skills add cloudflare/security-audit-skill --force
```

影响/撤销同 macOS 表；若 `sbx setup ssh` 报 `sandboxd SSH endpoint is disabled or unavailable`，按 macOS 的实测提示启用 `feature.ssh`（`需人工确认`）。Linux 上 `scripts/sbx/pi-sbx.sh` 可直接使用（bash）。Herdr TUI/App 的 Linux 安装见 `herdr.md` 第 2 节（`releases.herdr.dev` 官方安装脚本同时支持 Linux x86_64/aarch64，未实机验证）。

## 5. 构建 source-form kit 的 buildx 前置条件（重要）

`sbx` v0.57.0 对本地目录/git 的 v3 source kit 会调用宿主机 `docker buildx build ... --output type=oci`。如果 Docker Desktop/Engine 当前 buildx builder 是 `docker` driver（没有启用 containerd image store），会出现：

```text
OCI exporter is not supported for the docker driver
```

可通过专用 `docker-container` builder 解决：

```bash
docker buildx create --name sbx-builder --driver docker-container
docker buildx use sbx-builder
# 需要访问 Docker Hub 时，确保 buildx 进程能走宿主机代理（见下）
# 构建/创建完成后恢复默认 builder：
docker buildx use desktop-linux   # Docker Desktop 的默认 builder 名称，按 docker buildx ls 实际值替换
```

- 前置条件：`docker buildx ls` 显示当前 builder 为 `docker` driver，且无 containerd image store。
- 预期输出：`docker buildx ls` 显示 `sbx-builder*`（docker-container）；后续 `sbx run`/`sbx kit validate` 不再报 OCI exporter 错误。
- 作用/影响/撤销：见下表。
- 审批门：`需人工确认`。

| 命令 | 作用 | 影响 | 撤销/清理 | 审批门 |
|---|---|---|---|---|
| `docker buildx create --name sbx-builder --driver docker-container` | 创建支持 OCI exporter 的 buildx builder | 在 `~/.docker/buildx/` 写入 builder 配置；首次构建会拉取 `moby/buildkit:buildx-stable-1` 并启动 BuildKit 容器 | `docker buildx rm sbx-builder` | `需人工确认` |
| `docker buildx use sbx-builder` | 临时切换当前 buildx builder | 修改当前默认 builder（仅构建期间；建议完成后切回） | `docker buildx use desktop-linux`（或 `docker buildx use <原 builder>`） | `需人工确认` |
| `docker buildx use desktop-linux` | 恢复原默认 builder | 恢复全局当前 builder | 无（可再切回 `sbx-builder`） | `需人工确认` |

### Docker Hub 访问与代理（实测）

Docker Desktop 的 daemon 可能通过内部代理拉取镜像，但 `docker buildx` 客户端解析 Docker Hub 前端镜像（`docker/sandbox-kit:3`）时会直接访问 registry；若宿主机直连 Docker Hub 超时，需要给 **执行 `sbx` 的进程**设置宿主机可用代理：

```bash
HTTPS_PROXY=http://127.0.0.1:<proxy-port> \
HTTP_PROXY=http://127.0.0.1:<proxy-port> \
https_proxy=http://127.0.0.1:<proxy-port> \
http_proxy=http://127.0.0.1:<proxy-port> \
sbx run -d --name <name> --kit ./sbx/pi-env ... sbx/pi:latest /path/to/workspace
```

- 作用：让 buildx 解析 `docker/sandbox-kit:3` 等前端镜像时走代理。
- 影响：仅对本次命令环境变量生效，不写入持久配置；代理地址由宿主机实际代理软件提供。
- 撤销：不设置该环境变量即可。
- 若不需要代理（直连 Docker Hub 正常），跳过此步。
- 另一个方案是开启 Docker Desktop 的 containerd image store（设置 → General），但会重启 Docker Desktop 且影响范围更大；本文推荐专用 `sbx-builder`。

### 校验 kit（会构建并使用缓存，执行前需审批）

```bash
sbx kit validate ./sbx/pi-env \
  --kit-arg gatewayHost=<gateway-host> \
  --kit-arg gatewayBaseUrl=https://<gateway-host>/v1 \
  --kit-arg modelId=<model-id>
```

- 前置条件：buildx builder 支持 OCI exporter；执行 `sbx` 的进程可访问 Docker Hub（必要时设置代理）；已登录 `sbx`。
- 预期输出：kit 描述符/参数校验通过（`pi-env` 0.3.0）。
- 作用：构建并校验 kit 描述符/参数。
- 影响：会构建 kit 并在 `~/.docker/buildx` 留下镜像/构建缓存；首次 source-form 构建可能创建 `sbx-kit-builder` 沙箱（`sbx kit builder --help`），属于宿主机写操作，执行前需审批。
- 撤销：`sbx kit builder rm`（清 kit 构建缓存并删除 `sbx-kit-builder` 沙箱）与 `docker buildx rm sbx-builder`。
- 审批门：`需人工确认`。
- 注意：`--offline` 在 v0.57.0 对 v3 source kit 需要已配置 kit builder，builder 未创建时会报 `this load path has no kit builder configured`；直接使用上面的非 `--offline` 命令（需要 sandboxd 与 buildx builder）或通过创建流程验证。

## 6. 首次创建后的验证清单（只读）

```bash
sbx ls
sbx inspect <name>
bash scripts/sbx/pi-sbx.sh doctor --name <name>
```

- 前置条件：沙箱创建完成；网关 secret 已设置。
- 预期输出：
  - `sbx ls` 显示 `<name>` 运行中；
  - `sbx inspect <name>` 的 `Kits` 含 `docker.io/sbx/pi@...` 与 `sbx/pi-env`，`Configured host mounts` 含 workspace 与共享技能库；
  - `doctor` 全部 `PASS`（含 uv 0.14.0、`uv python find 3.15.3`、herdr-core 0.1.23、`hc 0.1.23`、`persistent-env (true 3.15.3)`）；无密钥时 secret/model 检查会失败，属于预期，先按 `models.md` 设置 secret。
- 作用/影响/撤销：全部只读（`sbx exec` 可能启动已停止沙箱）；不修改宿主或沙箱配置。
- 审批门：`Agent 可直接执行`。

## 7. 其他宿主机写操作（摘要）

| 命令 | 作用 | 影响 | 撤销/清理 | 审批门 |
|---|---|---|---|---|
| `sbx setup ssh remove` | 移除 SSH 托管配置 | 删除 `~/.ssh/config` 中 `sbx` 托管块与 known_hosts 包含项；不删除沙箱 | 需要时重新 `sbx setup ssh` | `需人工确认` |
| `sbx skills rm --force security-audit` | 移除共享技能 | 从共享技能库删除 `security-audit`，运行中沙箱链接立即失效 | 重新 `sbx skills add ...` | `需人工确认` |
| `sbx secret rm --placeholder <PLACEHOLDER>` | 删除自定义 secret | 删除宿主机 secret store 中对应占位符映射；沙箱内请求将不再注入 | 重新设置 secret（`需人工输入密钥`） | `需人工确认` |
| `sbx policy allow network --sandbox <name> <host>` | 为沙箱放行额外主机 | 写入沙箱级网络规则 | `sbx policy rm network --sandbox <name> --resource <host>` | `需人工确认` |
| `sbx rm --force <name>` | 删除沙箱 | 删除容器与非卷文件；保留 `/home/agent/.pi/agent` 卷；不可撤销 | 同名重建挂回卷；卷删除用 `sbx volume rm` | `需人工确认` |
| `sbx volume rm <volume-name>` | 删除保留卷 | 永久删除卷数据（会话、Pi 包、状态栏配置等） | 不可恢复，需提前备份 | `需人工确认` |
| `docker buildx rm sbx-builder` | 删除专用 builder | 删除 buildx 实例与关联 BuildKit 容器/缓存 | 需要时重新创建 | `需人工确认` |
| `bash scripts/sbx/pi-sbx.sh cleanup --name <name> --yes` | 清理验证环境（沙箱 + Herdr machine，默认 machine 名 `<name>`；可选 `--volume`/`--ssh-config`） | 见 `operations.md` 第 10 节；默认保留卷 | 同名重建；卷/SSH 配置无法由脚本恢复 | `需人工确认` |

更多生命周期命令见 `operations.md`。
